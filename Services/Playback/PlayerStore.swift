import MediaPlayer
import Observation
import UIKit

@Observable
@MainActor
final class PlayerStore: PlaybackEngineDelegate {
    var activeChannel: MatchedChannel?
    var playbackState: PlaybackState = .idle
    var telemetry: StreamTelemetry?
    var audioTracks: [AudioTrackOption] = []
    var isMuted = false {
        didSet {
            activeEngine.isMuted = isMuted
        }
    }
    var isAspectFill = false {
        didSet {
            activeEngine.isAspectFill = isAspectFill
        }
    }
    var isDeinterlaceEnabled = true
    var isPiPActive = false
    private(set) var isStartingPiP = false
    private(set) var isDetachedAudioActive = false
    var isFullscreen = false
    private(set) var isTransitioningFullscreen = false
    private(set) var isExitingFullscreen = false
    var restoreDestination: PlaybackRestoreDestination?
    private(set) var pendingPiPRestore: PlaybackRestoreDestination?
    var errorMessage: String?
    let healthTracker = StreamHealthTracker()

    var renderView: UIView {
        activeEngine.renderView
    }

    var isPiPSupported: Bool {
        activeEngine.isPiPSupported
    }

    var activeEngineType: PlaybackEngineType {
        activeEngine.engineType
    }

    var isPlayingAudioOnly: Bool {
        guard let activeChannel else { return false }
        let snapshot = activeChannel.channel
        if snapshot.isRadio || SportsCategoryDetector.isRadioCategory(snapshot.categoryName) {
            return true
        }
        if !snapshot.directStreamURL.isEmpty,
           SportsCategoryDetector.isAudioStreamURL(snapshot.directStreamURL) {
            return true
        }
        if let requestURL = currentRequest?.url,
           SportsCategoryDetector.isAudioStreamURL(requestURL.absoluteString) {
            return true
        }
        if let telemetry,
           (playbackState == .playing || playbackState == .paused),
           consecutiveAudioOnlyTelemetryCount >= 2,
           telemetry.isAudioOnlyStream {
            return true
        }
        return false
    }

    var canContinueAudioOnScreenExit: Bool {
        currentRequest != nil
            && activeChannel != nil
            && isPlayingAudioOnly
            && playbackState.isActiveSession
            && playbackState != .paused
    }

    private var activeEngine: any PlaybackEngine
    private let engineFactory: @MainActor (PlaybackEngineType) -> any PlaybackEngine
    private let sameServerTeardownDelay: Duration
    private let reconnectDelays: [Duration]
    private let connectTimeout: Duration
    private let stallTimeout: Duration
    private let pipStartupTimeout: Duration
    private let stablePlaybackResetDelay: Duration
    private let failureClassifier: @Sendable (PlaybackRequest, String, String, String) async -> StreamFailureDiagnosis

    private var activeServer: ServerSummary?
    private var requestedEngineType: PlaybackEngineType = .vlc
    private var requestedAutoDeinterlace = true
    private var requestedAllowsPiP = true
    private var hasFallenBackToVLCForCurrentChannel = false
    private var hasStartedPlaybackForCurrentChannel = false
    private var hasDiagnosedCurrentChannelFailure = false
    private var isDiagnosingFailure = false
    private var visibleVideoSurfaceCount = 0
    private var isRestoringFromPiP = false
    private var shouldRestoreWhenPiPStarts = false
    @ObservationIgnored
    private weak var pipAnchorHost: VideoRenderHostView?

    private var currentRequest: PlaybackRequest?
    private var currentServerID: UUID?
    private var zapGeneration = 0
    private var lastRecordedWatchGeneration = -1
    private var reconnectAttempt = 0
    private var initialRetryAttempt = 0
    private var lastDiagnosedFailure: StreamFailureDiagnosis?
    private var consecutiveAudioOnlyTelemetryCount = 0
    private var lastTeardownAt: ContinuousClock.Instant?
    private var lastTeardownServerID: UUID?
    private var zapTask: Task<Void, Never>?
    private var reconnectTask: Task<Void, Never>?
    private var connectTimeoutTask: Task<Void, Never>?
    @ObservationIgnored
    private var stallTimeoutTask: Task<Void, Never>?
    @ObservationIgnored
    private var stablePlaybackTask: Task<Void, Never>?
    private var failureDiagnosisTask: Task<Void, Never>?
    @ObservationIgnored
    private var pipStartupTask: Task<Void, Never>?
    private var audioRemoteCommandsConfigured = false
    @ObservationIgnored
    private var audioRemoteCommandTargets: [(MPRemoteCommand, Any)] = []
    @ObservationIgnored
    private var audioNowPlayingArtwork: MPMediaItemArtwork?
    @ObservationIgnored
    private var audioArtworkChannelID: String?
    @ObservationIgnored
    private var audioArtworkTask: Task<Void, Never>?
    @ObservationIgnored
    var onPlaybackStarted: (@MainActor (String) -> Void)?
    @ObservationIgnored
    var onWillStartPlayback: (@MainActor () -> Void)?

    init(
        initialEngineType: PlaybackEngineType = .vlc,
        sameServerTeardownDelay: Duration = .milliseconds(300),
        reconnectDelays: [Duration] = [.seconds(1), .seconds(2)],
        connectTimeout: Duration = .seconds(10),
        stallTimeout: Duration = .seconds(12),
        pipStartupTimeout: Duration = .seconds(2.5),
        stablePlaybackResetDelay: Duration = .seconds(5),
        failureClassifier: @escaping @Sendable (PlaybackRequest, String, String, String) async -> StreamFailureDiagnosis = StreamFailureClassifier.diagnose,
        engineFactory: @escaping @MainActor (PlaybackEngineType) -> any PlaybackEngine = PlayerStore.defaultEngineFactory
    ) {
        self.engineFactory = engineFactory
        self.sameServerTeardownDelay = sameServerTeardownDelay
        self.reconnectDelays = reconnectDelays
        self.connectTimeout = connectTimeout
        self.stallTimeout = stallTimeout
        self.pipStartupTimeout = pipStartupTimeout
        self.stablePlaybackResetDelay = stablePlaybackResetDelay
        self.failureClassifier = failureClassifier
        let engine = engineFactory(initialEngineType)
        self.activeEngine = engine
        engine.delegate = self
    }

    static func defaultEngineFactory(_ type: PlaybackEngineType) -> any PlaybackEngine {
        switch type {
        case .vlc:
            VLCPlayerEngine()
        case .avPlayer:
            AVPlayerEngine()
        }
    }

    func registerVideoSurfaceVisible() {
        visibleVideoSurfaceCount += 1
    }

    func unregisterVideoSurfaceVisible() {
        visibleVideoSurfaceCount = max(0, visibleVideoSurfaceCount - 1)
    }

    func registerPiPAnchorHost(_ host: VideoRenderHostView) {
        pipAnchorHost = host
        if (isPiPActive || isStartingPiP || isDetachedAudioActive) && visibleVideoSurfaceCount == 0 && currentRequest != nil {
            attachRenderViewToPiPAnchor()
        }
    }

    func unregisterPiPAnchorHost(_ host: VideoRenderHostView) {
        if pipAnchorHost === host {
            pipAnchorHost = nil
        }
    }

    func attachRenderViewToPiPAnchor() {
        guard let pipAnchorHost,
              pipAnchorHost.window != nil,
              activeEngine.renderView.superview !== pipAnchorHost else {
            return
        }
        activeEngine.prepareForSurfaceTransition()
        pipAnchorHost.attach(activeEngine.renderView)
    }

    func rescueRenderViewToPiPAnchorIfNeeded(from departingHost: VideoRenderHostView) {
        guard currentRequest != nil,
              activeChannel != nil,
              activeEngine.renderView.superview === departingHost else {
            return
        }
        let shouldRescueForFullscreenExit = isExitingFullscreen || isTransitioningFullscreen
        let shouldRescueForDetachedAudio = isDetachedAudioActive || canContinueAudioOnScreenExit
        #if !os(tvOS)
        let shouldRescueForInlinePiP = !isFullscreen && (
            isPiPActive || isStartingPiP || (requestedAllowsPiP && playbackState.isActiveSession && playbackState != .paused)
        )
        #else
        let shouldRescueForInlinePiP = false
        #endif
        guard shouldRescueForFullscreenExit || shouldRescueForInlinePiP || shouldRescueForDetachedAudio else {
            return
        }
        attachRenderViewToPiPAnchor()
    }

    private func clearPiPAnchorIfNeeded() {
        guard let pipAnchorHost else { return }
        if activeEngine.renderView.superview === pipAnchorHost {
            activeEngine.renderView.removeFromSuperview()
        }
        pipAnchorHost.targetRenderView = nil
    }

    func hasActiveSession(forChannelID channelID: String) -> Bool {
        activeChannel?.channel.id == channelID && playbackState != .idle
    }

    func beginFullscreenEnter() {
        activeEngine.prepareForSurfaceTransition()
        isExitingFullscreen = false
        isTransitioningFullscreen = true
        isFullscreen = true
    }

    func completeFullscreenEnter() {
        guard !isExitingFullscreen else { return }
        isTransitioningFullscreen = false
    }

    func beginFullscreenExit() {
        activeEngine.prepareForSurfaceTransition()
        isExitingFullscreen = true
        isTransitioningFullscreen = true
    }

    func completeFullscreenExit() {
        let wasFullscreenOrTransitioning = isFullscreen || isTransitioningFullscreen || isExitingFullscreen
        isFullscreen = false
        isExitingFullscreen = false
        isTransitioningFullscreen = false
        if wasFullscreenOrTransitioning && currentRequest != nil {
            activeEngine.prepareForSurfaceTransition()
        }
    }

    func handleRenderSurfaceAttached() {
        activeEngine.handleRenderSurfaceAttached()
    }

    func consumePendingPiPRestore() -> PlaybackRestoreDestination? {
        let destination = pendingPiPRestore
        pendingPiPRestore = nil
        return destination
    }

    func zap(
        to channel: MatchedChannel,
        server: ServerSummary,
        engineType: PlaybackEngineType,
        autoDeinterlace: Bool,
        allowsPiP: Bool,
        restoreDestination: PlaybackRestoreDestination? = nil
    ) {
        let initialURL = server.resolvedStreamURL(for: channel.channel, engineType: engineType)
        var effectiveEngine: PlaybackEngineType =
            (engineType == .avPlayer && server.preferredFormat == .ts) ? .vlc : engineType
        if effectiveEngine == .avPlayer,
           server.sourceKind == .m3u,
           initialURL?.pathExtension.lowercased() == "ts" {
            effectiveEngine = .vlc
        }

        guard let url = server.resolvedStreamURL(for: channel.channel, engineType: effectiveEngine) else {
            zapGeneration += 1
            let failedGeneration = zapGeneration
            reconnectAttempt = 0
            initialRetryAttempt = 0
            lastDiagnosedFailure = nil
            reconnectTask?.cancel()
            reconnectTask = nil
            connectTimeoutTask?.cancel()
            connectTimeoutTask = nil
            stallTimeoutTask?.cancel()
            stallTimeoutTask = nil
            stablePlaybackTask?.cancel()
            stablePlaybackTask = nil
            failureDiagnosisTask?.cancel()
            failureDiagnosisTask = nil
            pipStartupTask?.cancel()
            pipStartupTask = nil
            isStartingPiP = false
            isDetachedAudioActive = false
            shouldRestoreWhenPiPStarts = false
            hasStartedPlaybackForCurrentChannel = false
            hasDiagnosedCurrentChannelFailure = false
            isDiagnosingFailure = false
            zapTask?.cancel()

            let previousServerID = currentServerID
            let hadPreviousRequest = currentRequest != nil
            activeChannel = channel
            activeServer = server
            if let restoreDestination {
                self.restoreDestination = restoreDestination
            }
            requestedEngineType = engineType
            requestedAutoDeinterlace = autoDeinterlace
            requestedAllowsPiP = allowsPiP
            hasFallenBackToVLCForCurrentChannel = false
            isDeinterlaceEnabled = autoDeinterlace
            currentRequest = nil
            currentServerID = nil
            telemetry = nil
            audioTracks = []
            consecutiveAudioOnlyTelemetryCount = 0
            errorMessage = "Could not build stream URL for \(channel.channel.name)."
            playbackState = .failed(errorMessage ?? "Invalid stream URL")
            clearPiPAnchorIfNeeded()
            syncAudioNowPlayingInfoIfNeeded()

            let previousTask = zapTask
            zapTask = Task { @MainActor [weak self] in
                _ = await previousTask?.result
                guard let self, self.zapGeneration == failedGeneration else { return }
                await self.activeEngine.stopAndTeardown()
                if hadPreviousRequest {
                    self.lastTeardownAt = ContinuousClock.now
                    self.lastTeardownServerID = previousServerID
                }
            }
            return
        }

        onWillStartPlayback?()

        let request = PlaybackRequest(
            url: url,
            userAgent: server.resolvedUserAgent(for: channel.channel),
            autoDeinterlace: autoDeinterlace,
            allowsPiP: allowsPiP,
            serverID: server.id,
            channelID: channel.channel.id
        )

        zapGeneration += 1
        let generation = zapGeneration
        reconnectAttempt = 0
        initialRetryAttempt = 0
        lastDiagnosedFailure = nil
        reconnectTask?.cancel()
        reconnectTask = nil
        connectTimeoutTask?.cancel()
        connectTimeoutTask = nil
        stallTimeoutTask?.cancel()
        stallTimeoutTask = nil
        stablePlaybackTask?.cancel()
        stablePlaybackTask = nil
        failureDiagnosisTask?.cancel()
        failureDiagnosisTask = nil
        pipStartupTask?.cancel()
        pipStartupTask = nil
        isStartingPiP = false
        isDetachedAudioActive = false
        shouldRestoreWhenPiPStarts = false
        hasStartedPlaybackForCurrentChannel = false
        hasDiagnosedCurrentChannelFailure = false
        isDiagnosingFailure = false
        zapTask?.cancel()

        activeChannel = channel
        activeServer = server
        if let restoreDestination {
            self.restoreDestination = restoreDestination
        }
        requestedEngineType = engineType
        requestedAutoDeinterlace = autoDeinterlace
        requestedAllowsPiP = allowsPiP
        hasFallenBackToVLCForCurrentChannel = false
        isDeinterlaceEnabled = autoDeinterlace
        errorMessage = nil
        telemetry = nil
        audioTracks = []
        consecutiveAudioOnlyTelemetryCount = 0
        playbackState = .connecting
        syncAudioNowPlayingInfoIfNeeded()

        let previousTask = zapTask
        zapTask = Task { @MainActor [weak self] in
            // Wait for any in-flight teardown/load step to conclude cleanly, then tear down before loading.
            _ = await previousTask?.result
            guard let self, !Task.isCancelled, self.zapGeneration == generation else { return }

            let previousServerID = self.currentServerID
            let hadPreviousRequest = self.currentRequest != nil
            self.currentRequest = nil

            self.clearPiPAnchorIfNeeded()
            await self.activeEngine.stopAndTeardown()
            if hadPreviousRequest {
                self.lastTeardownAt = ContinuousClock.now
                self.lastTeardownServerID = previousServerID
            }
            guard !Task.isCancelled, self.zapGeneration == generation else { return }

            if self.sameServerTeardownDelay > .zero,
               self.lastTeardownServerID == server.id,
               let lastTeardownAt = self.lastTeardownAt {
                let elapsed = ContinuousClock.now - lastTeardownAt
                if elapsed < self.sameServerTeardownDelay {
                    try? await Task.sleep(for: self.sameServerTeardownDelay - elapsed)
                    guard !Task.isCancelled, self.zapGeneration == generation else { return }
                }
            }

            if self.activeEngine.engineType != effectiveEngine {
                self.activeEngine.delegate = nil
                let nextEngine = self.engineFactory(effectiveEngine)
                nextEngine.delegate = self
                nextEngine.isMuted = self.isMuted
                nextEngine.isAspectFill = self.isAspectFill
                self.activeEngine = nextEngine
            }

            if self.isDetachedAudioActive && self.visibleVideoSurfaceCount == 0 {
                self.attachRenderViewToPiPAnchor()
            }
            self.currentRequest = request
            self.currentServerID = server.id
            await self.activeEngine.load(request)
            guard !Task.isCancelled, self.zapGeneration == generation else { return }
            self.scheduleConnectTimeout(for: request, generation: generation)
        }
    }

    func retryCurrentChannel(
        serversByID: [UUID: ServerSummary],
        engineType: PlaybackEngineType,
        autoDeinterlace: Bool,
        allowsPiP: Bool
    ) {
        guard let activeChannel,
              let server = serversByID[activeChannel.channel.serverID] else {
            return
        }
        let preserveDetachedAudio = isDetachedAudioActive && isPlayingAudioOnly
        zap(
            to: activeChannel,
            server: server,
            engineType: engineType,
            autoDeinterlace: autoDeinterlace,
            allowsPiP: allowsPiP
        )
        if preserveDetachedAudio {
            isDetachedAudioActive = true
            attachRenderViewToPiPAnchor()
            syncAudioNowPlayingInfoIfNeeded()
        }
    }

    func zapToNextHealthyChannel(
        in channels: [MatchedChannel],
        serversByID: [UUID: ServerSummary],
        engineType: PlaybackEngineType,
        autoDeinterlace: Bool,
        allowsPiP: Bool
    ) {
        guard let next = healthTracker.nextHealthyChannel(after: activeChannel?.channel.id, in: channels),
              let server = serversByID[next.channel.serverID] else {
            return
        }
        zap(
            to: next,
            server: server,
            engineType: engineType,
            autoDeinterlace: autoDeinterlace,
            allowsPiP: allowsPiP
        )
    }

    func stop(deactivateAudioSession: Bool = true) {
        zapGeneration += 1
        let generation = zapGeneration
        reconnectAttempt = 0
        initialRetryAttempt = 0
        lastDiagnosedFailure = nil
        reconnectTask?.cancel()
        reconnectTask = nil
        connectTimeoutTask?.cancel()
        connectTimeoutTask = nil
        stallTimeoutTask?.cancel()
        stallTimeoutTask = nil
        stablePlaybackTask?.cancel()
        stablePlaybackTask = nil
        failureDiagnosisTask?.cancel()
        failureDiagnosisTask = nil
        pipStartupTask?.cancel()
        pipStartupTask = nil
        zapTask?.cancel()

        let previousServerID = currentServerID
        let hadPreviousRequest = currentRequest != nil
        activeChannel = nil
        activeServer = nil
        hasFallenBackToVLCForCurrentChannel = false
        hasStartedPlaybackForCurrentChannel = false
        hasDiagnosedCurrentChannelFailure = false
        isDiagnosingFailure = false
        currentRequest = nil
        currentServerID = nil
        telemetry = nil
        audioTracks = []
        consecutiveAudioOnlyTelemetryCount = 0
        errorMessage = nil
        playbackState = .idle
        isFullscreen = false
        isTransitioningFullscreen = false
        isExitingFullscreen = false
        isPiPActive = false
        isStartingPiP = false
        isDetachedAudioActive = false
        isRestoringFromPiP = false
        shouldRestoreWhenPiPStarts = false
        restoreDestination = nil
        pendingPiPRestore = nil
        clearPiPAnchorIfNeeded()
        teardownAudioNowPlayingIfOwned()

        let previousTask = zapTask
        zapTask = Task { @MainActor [weak self] in
            _ = await previousTask?.result
            guard let self, self.zapGeneration == generation else { return }
            await self.activeEngine.stopAndTeardown()
            if hadPreviousRequest {
                self.lastTeardownAt = ContinuousClock.now
                self.lastTeardownServerID = previousServerID
                if deactivateAudioSession && self.zapGeneration == generation {
                    AudioSessionConfigurator.deactivatePlaybackSession()
                }
            }
        }
    }

    func togglePlayPause() {
        switch playbackState {
        case .playing, .buffering:
            activeEngine.pause()
        case .paused:
            activeEngine.play()
        default:
            break
        }
    }

    func toggleMute() {
        isMuted.toggle()
    }

    func toggleAspectFill() {
        isAspectFill.toggle()
    }

    func toggleDeinterlace() {
        isDeinterlaceEnabled.toggle()
        if let req = currentRequest {
            currentRequest = PlaybackRequest(
                url: req.url,
                userAgent: req.userAgent,
                autoDeinterlace: isDeinterlaceEnabled,
                allowsPiP: req.allowsPiP,
                serverID: req.serverID,
                channelID: req.channelID
            )
        }
        activeEngine.setDeinterlace(isDeinterlaceEnabled)
    }

    func selectAudioTrack(id: String) {
        activeEngine.selectAudioTrack(id: id)
    }

    func togglePiP() {
        activeEngine.togglePictureInPicture()
    }

    func handleAppDidEnterBackground() {
        #if !os(tvOS)
        guard currentRequest != nil,
              activeChannel != nil,
              playbackState.isActiveSession,
              playbackState != .paused else {
            return
        }
        if isPlayingAudioOnly {
            AudioSessionConfigurator.activatePlaybackSession()
            syncAudioNowPlayingInfoIfNeeded()
            return
        }
        guard requestedAllowsPiP, !isPiPActive else {
            return
        }
        _ = activeEngine.startPictureInPictureIfPossible()
        #endif
    }

    @discardableResult
    func transitionToPiPOnScreenExit() -> Bool {
        guard currentRequest != nil, activeChannel != nil else {
            return false
        }
        if isDetachedAudioActive {
            attachRenderViewToPiPAnchor()
            return true
        }
        if canContinueAudioOnScreenExit {
            pipStartupTask?.cancel()
            pipStartupTask = nil
            isStartingPiP = false
            shouldRestoreWhenPiPStarts = false
            isFullscreen = false
            isExitingFullscreen = false
            isTransitioningFullscreen = false
            isDetachedAudioActive = true
            attachRenderViewToPiPAnchor()
            syncAudioNowPlayingInfoIfNeeded()
            return true
        }
        #if !os(tvOS)
        if isPiPActive || isStartingPiP {
            attachRenderViewToPiPAnchor()
            return true
        }
        if requestedAllowsPiP,
           playbackState.isActiveSession,
           playbackState != .paused {
            attachRenderViewToPiPAnchor()
            if activeEngine.startPictureInPictureIfPossible() {
                isStartingPiP = true
                shouldRestoreWhenPiPStarts = false
                let generation = zapGeneration
                let timeout = pipStartupTimeout
                pipStartupTask?.cancel()
                pipStartupTask = Task { @MainActor [weak self] in
                    if timeout > .zero {
                        try? await Task.sleep(for: timeout)
                    }
                    guard let self, !Task.isCancelled, self.zapGeneration == generation else { return }
                    self.pipStartupTask = nil
                    guard self.isStartingPiP else { return }
                    self.isStartingPiP = false
                    self.shouldRestoreWhenPiPStarts = false
                    if !self.isPiPActive && self.visibleVideoSurfaceCount == 0 && !self.isFullscreen && !self.isTransitioningFullscreen && !self.isDetachedAudioActive {
                        self.stop()
                    }
                }
                return true
            }
        }
        stop()
        return false
        #else
        stop()
        return false
        #endif
    }

    func restoreFromDetachedAudio() {
        guard isDetachedAudioActive else { return }
        isDetachedAudioActive = false
        if currentRequest != nil {
            activeEngine.prepareForSurfaceTransition()
        }
    }

    func restoreFromPiPToInline() {
        #if !os(tvOS)
        guard currentRequest != nil, activeChannel != nil else { return }
        if isPiPActive {
            pipStartupTask?.cancel()
            pipStartupTask = nil
            isStartingPiP = false
            shouldRestoreWhenPiPStarts = false
            isRestoringFromPiP = true
            activeEngine.prepareForSurfaceTransition()
            activeEngine.stopPictureInPictureIfActive()
        } else if isStartingPiP {
            shouldRestoreWhenPiPStarts = true
        }
        #endif
    }

    // MARK: - PlaybackEngineDelegate

    func engineDidUpdateState(_ state: PlaybackState) {
        guard currentRequest != nil else { return }
        if case .failed = playbackState { return }
        if case .reconnecting = playbackState, state == .connecting || state == .buffering {
            return
        }
        guard playbackState != state else { return }
        playbackState = state
        if state != .playing {
            stablePlaybackTask?.cancel()
            stablePlaybackTask = nil
        }
        if state == .playing || state == .paused {
            connectTimeoutTask?.cancel()
            connectTimeoutTask = nil
            stallTimeoutTask?.cancel()
            stallTimeoutTask = nil
            failureDiagnosisTask?.cancel()
            failureDiagnosisTask = nil
            isDiagnosingFailure = false
        } else if state == .buffering,
                  !isDiagnosingFailure,
                  let request = currentRequest {
            scheduleStallTimeout(for: request, generation: zapGeneration)
        } else {
            stallTimeoutTask?.cancel()
            stallTimeoutTask = nil
        }
        if state == .playing {
            hasStartedPlaybackForCurrentChannel = true
            errorMessage = nil
            scheduleStablePlaybackResetIfNeeded()
            if let channelID = activeChannel?.channel.id {
                healthTracker.recordSuccess(channelID: channelID)
                if lastRecordedWatchGeneration != zapGeneration {
                    lastRecordedWatchGeneration = zapGeneration
                    onPlaybackStarted?(channelID)
                }
            }
        }
        syncAudioNowPlayingInfoIfNeeded()
    }

    private func scheduleStablePlaybackResetIfNeeded() {
        stablePlaybackTask?.cancel()
        stablePlaybackTask = nil

        if stablePlaybackResetDelay <= .zero {
            resetRetryTracking()
            return
        }

        let generation = zapGeneration
        let requestURL = currentRequest?.url
        let delay = stablePlaybackResetDelay
        stablePlaybackTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: delay)
            guard let self,
                  !Task.isCancelled,
                  self.zapGeneration == generation,
                  self.currentRequest?.url == requestURL,
                  self.playbackState == .playing else {
                return
            }
            self.stablePlaybackTask = nil
            self.resetRetryTracking()
        }
    }

    private func resetRetryTracking() {
        reconnectAttempt = 0
        initialRetryAttempt = 0
        hasDiagnosedCurrentChannelFailure = false
        lastDiagnosedFailure = nil
    }

    func engineDidUpdateTelemetry(_ telemetry: StreamTelemetry) {
        guard currentRequest != nil else { return }
        if (playbackState == .playing || playbackState == .paused) && telemetry.isAudioOnlyStream {
            consecutiveAudioOnlyTelemetryCount += 1
        } else {
            consecutiveAudioOnlyTelemetryCount = 0
        }
        if self.telemetry != telemetry {
            self.telemetry = telemetry
        }
        syncAudioNowPlayingInfoIfNeeded()
    }

    func engineDidUpdateAudioTracks(_ tracks: [AudioTrackOption]) {
        guard currentRequest != nil else { return }
        if audioTracks != tracks {
            audioTracks = tracks
        }
    }

    func engineDidUpdatePiPActive(_ isActive: Bool) {
        pipStartupTask?.cancel()
        pipStartupTask = nil
        let wasPiPActiveOrStarting = isPiPActive || isStartingPiP
        isStartingPiP = false
        isPiPActive = isActive
        if isActive {
            isRestoringFromPiP = false
            if shouldRestoreWhenPiPStarts {
                shouldRestoreWhenPiPStarts = false
                restoreFromPiPToInline()
            }
            return
        }
        shouldRestoreWhenPiPStarts = false
        if wasPiPActiveOrStarting && !isActive && currentRequest != nil && activeChannel != nil {
            if isRestoringFromPiP {
                isRestoringFromPiP = false
                activeEngine.handleRenderSurfaceAttached()
                return
            }
            if visibleVideoSurfaceCount == 0 && !isFullscreen && !isTransitioningFullscreen && !isDetachedAudioActive {
                stop()
            }
        }
    }

    func engineDidRequestRestoreFromPiP() {
        guard currentRequest != nil, activeChannel != nil else { return }
        isRestoringFromPiP = true
        activeEngine.prepareForSurfaceTransition()
        if visibleVideoSurfaceCount == 0, let destination = restoreDestination {
            pendingPiPRestore = destination
        }
    }

    func engineDidFail(message: String, recoverable: Bool) {
        handleEngineFailure(message: message, recoverable: recoverable, alreadyTornDown: false)
    }

    private func handleEngineFailure(
        message: String,
        recoverable: Bool,
        alreadyTornDown: Bool,
        isConnectTimeout: Bool = false
    ) {
        guard let request = currentRequest else { return }
        if case .failed = playbackState { return }
        guard !isDiagnosingFailure else { return }

        connectTimeoutTask?.cancel()
        connectTimeoutTask = nil
        stallTimeoutTask?.cancel()
        stallTimeoutTask = nil
        stablePlaybackTask?.cancel()
        stablePlaybackTask = nil

        let generation = zapGeneration
        let categoryName = activeChannel?.channel.categoryName ?? ""
        let channelName = activeChannel?.channel.name ?? ""

        if !recoverable {
            if fallbackToVLCIfPossible(for: request, requireAlternateURL: true) {
                return
            }
            let kind: PlaybackFailureKind = (
                StreamFailureClassifier.isGeoBlockedErrorText(message)
                    || StreamFailureClassifier.isGeoBlockedHint(categoryName: categoryName, channelName: channelName)
            ) ? .geoBlocked : .unavailable
            failPlayback(for: request, message: message, kind: kind, generation: generation)
            return
        }

        if !hasDiagnosedCurrentChannelFailure {
            hasDiagnosedCurrentChannelFailure = true
            isDiagnosingFailure = true
            if playbackState == .playing {
                playbackState = .buffering
            }
            failureDiagnosisTask?.cancel()
            failureDiagnosisTask = Task { @MainActor [weak self] in
                guard let self else { return }
                if !alreadyTornDown {
                    await self.activeEngine.stopAndTeardown()
                    self.lastTeardownAt = ContinuousClock.now
                    self.lastTeardownServerID = request.serverID
                    guard !Task.isCancelled,
                          self.zapGeneration == generation,
                          self.currentRequest?.url == request.url else {
                        return
                    }
                    if self.sameServerTeardownDelay > .zero {
                        try? await Task.sleep(for: self.sameServerTeardownDelay)
                        guard !Task.isCancelled,
                              self.zapGeneration == generation,
                              self.currentRequest?.url == request.url else {
                            return
                        }
                    }
                }
                let diagnosis = await self.failureClassifier(request, message, categoryName, channelName)
                guard !Task.isCancelled,
                      self.zapGeneration == generation,
                      self.currentRequest?.url == request.url else {
                    return
                }
                self.isDiagnosingFailure = false
                self.failureDiagnosisTask = nil
                self.lastDiagnosedFailure = diagnosis

                if !diagnosis.isRecoverable {
                    if self.fallbackToVLCIfPossible(for: request, requireAlternateURL: true) {
                        return
                    }
                    self.failPlayback(for: request, message: diagnosis.message, kind: diagnosis.kind, generation: generation)
                } else {
                    self.continueRecoverableFailure(
                        for: request,
                        message: diagnosis.message,
                        generation: generation,
                        isConnectTimeout: isConnectTimeout
                    )
                }
            }
            return
        }

        continueRecoverableFailure(
            for: request,
            message: message,
            generation: generation,
            isConnectTimeout: isConnectTimeout
        )
    }

    private func fallbackToVLCIfPossible(
        for request: PlaybackRequest,
        requireAlternateURL: Bool
    ) -> Bool {
        guard activeEngine.engineType == .avPlayer,
              !hasFallenBackToVLCForCurrentChannel,
              let channel = activeChannel,
              let server = activeServer,
              let vlcURL = server.resolvedStreamURL(for: channel.channel, engineType: .vlc) else {
            return false
        }
        if requireAlternateURL, vlcURL == request.url {
            return false
        }

        hasFallenBackToVLCForCurrentChannel = true
        hasStartedPlaybackForCurrentChannel = false
        if vlcURL != request.url {
            hasDiagnosedCurrentChannelFailure = false
            lastDiagnosedFailure = nil
        }
        reconnectAttempt = 0
        initialRetryAttempt = 0
        reconnectTask?.cancel()
        reconnectTask = nil
        connectTimeoutTask?.cancel()
        connectTimeoutTask = nil
        stallTimeoutTask?.cancel()
        stallTimeoutTask = nil
        stablePlaybackTask?.cancel()
        stablePlaybackTask = nil
        pipStartupTask?.cancel()
        pipStartupTask = nil
        isStartingPiP = false
        shouldRestoreWhenPiPStarts = false
        zapTask?.cancel()
        zapGeneration += 1
        let fallbackGeneration = zapGeneration
        let fallbackRequest = PlaybackRequest(
            url: vlcURL,
            userAgent: server.resolvedUserAgent(for: channel.channel),
            autoDeinterlace: isDeinterlaceEnabled,
            allowsPiP: requestedAllowsPiP,
            serverID: server.id,
            channelID: channel.channel.id
        )

        telemetry = nil
        audioTracks = []
        consecutiveAudioOnlyTelemetryCount = 0
        errorMessage = nil
        playbackState = .connecting
        clearPiPAnchorIfNeeded()

        let previousTask = zapTask
        zapTask = Task { @MainActor [weak self] in
            _ = await previousTask?.result
            guard let self, !Task.isCancelled, self.zapGeneration == fallbackGeneration else { return }

            await self.activeEngine.stopAndTeardown()
            self.activeEngine.delegate = nil
            self.lastTeardownAt = ContinuousClock.now
            self.lastTeardownServerID = request.serverID
            guard !Task.isCancelled, self.zapGeneration == fallbackGeneration else { return }

            if self.sameServerTeardownDelay > .zero {
                try? await Task.sleep(for: self.sameServerTeardownDelay)
                guard !Task.isCancelled, self.zapGeneration == fallbackGeneration else { return }
            }

            let vlcEngine = self.engineFactory(.vlc)
            vlcEngine.delegate = self
            vlcEngine.isMuted = self.isMuted
            vlcEngine.isAspectFill = self.isAspectFill
            self.activeEngine = vlcEngine
            if self.isDetachedAudioActive && self.visibleVideoSurfaceCount == 0 {
                self.attachRenderViewToPiPAnchor()
            }
            self.currentRequest = fallbackRequest
            self.currentServerID = server.id
            await vlcEngine.load(fallbackRequest)
            guard !Task.isCancelled, self.zapGeneration == fallbackGeneration else { return }
            self.scheduleConnectTimeout(for: fallbackRequest, generation: fallbackGeneration)
        }
        return true
    }

    private func continueRecoverableFailure(
        for request: PlaybackRequest,
        message: String,
        generation: Int,
        isConnectTimeout: Bool
    ) {
        if fallbackToVLCIfPossible(for: request, requireAlternateURL: false) {
            return
        }

        let retryTimeout = min(connectTimeout, .seconds(6))

        if !hasStartedPlaybackForCurrentChannel {
            if !isConnectTimeout && !reconnectDelays.isEmpty && initialRetryAttempt == 0 {
                initialRetryAttempt = 1
                playbackState = .connecting
                let delay = min(reconnectDelays[0], .milliseconds(600))

                reconnectTask?.cancel()
                reconnectTask = Task { @MainActor [weak self] in
                    if delay > .zero {
                        try? await Task.sleep(for: delay)
                    }
                    guard let self, !Task.isCancelled, self.zapGeneration == generation else { return }
                    guard let activeRequest = self.currentRequest else { return }
                    await self.activeEngine.stopAndTeardown()
                    guard !Task.isCancelled, self.zapGeneration == generation else { return }
                    await self.activeEngine.load(activeRequest)
                    guard !Task.isCancelled, self.zapGeneration == generation else { return }
                    self.scheduleConnectTimeout(for: activeRequest, generation: generation, timeout: retryTimeout)
                }
                return
            }

            let finalFailure = resolvedFinalFailure(message: message, isConnectTimeout: isConnectTimeout)
            failPlayback(for: request, message: finalFailure.message, kind: finalFailure.kind, generation: generation)
            return
        }

        guard reconnectAttempt < reconnectDelays.count else {
            let finalFailure = resolvedFinalFailure(message: message, isConnectTimeout: isConnectTimeout)
            failPlayback(for: request, message: finalFailure.message, kind: finalFailure.kind, generation: generation)
            return
        }

        let attemptIndex = reconnectAttempt
        reconnectAttempt += 1
        let delay = reconnectDelays[attemptIndex]
        playbackState = .reconnecting(attempt: reconnectAttempt, maxAttempts: reconnectDelays.count)

        reconnectTask?.cancel()
        reconnectTask = Task { @MainActor [weak self] in
            if delay > .zero {
                try? await Task.sleep(for: delay)
            }
            guard let self, !Task.isCancelled, self.zapGeneration == generation else { return }
            guard let activeRequest = self.currentRequest else { return }
            await self.activeEngine.stopAndTeardown()
            guard !Task.isCancelled, self.zapGeneration == generation else { return }
            await self.activeEngine.load(activeRequest)
            guard !Task.isCancelled, self.zapGeneration == generation else { return }
            self.scheduleConnectTimeout(for: activeRequest, generation: generation, timeout: retryTimeout)
        }
    }

    private func resolvedFinalFailure(
        message: String,
        isConnectTimeout: Bool
    ) -> (kind: PlaybackFailureKind, message: String) {
        let categoryName = activeChannel?.channel.categoryName ?? ""
        let channelName = activeChannel?.channel.name ?? ""

        if StreamFailureClassifier.isGeoBlockedHint(categoryName: categoryName, channelName: channelName) {
            return (.geoBlocked, "Geo-blocked in your region.")
        }

        if isConnectTimeout
            || message == "Stream server didn't respond in time."
            || message == "Connection timed out."
            || lastDiagnosedFailure?.kind == .timedOut {
            return (.timedOut, "Stream server didn't respond in time.")
        }

        if let diagnosed = lastDiagnosedFailure,
           diagnosed.kind != .general
               || (!diagnosed.message.isEmpty
                   && diagnosed.message != "Stream failed to load."
                   && diagnosed.message != "Stream failed to play.") {
            return (diagnosed.kind, diagnosed.message)
        }

        if !hasStartedPlaybackForCurrentChannel
            && (message == "Stream failed to load." || message == "Stream failed to play.") {
            return (.general, "Stream couldn't be played or isn't broadcasting.")
        }

        return (.general, message)
    }

    private func scheduleConnectTimeout(
        for request: PlaybackRequest,
        generation: Int,
        timeout: Duration? = nil
    ) {
        connectTimeoutTask?.cancel()
        connectTimeoutTask = nil

        let effectiveTimeout = timeout ?? connectTimeout
        guard effectiveTimeout > .zero, playbackState.isBusy, !isDiagnosingFailure else { return }

        connectTimeoutTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: effectiveTimeout)
            guard let self,
                  !Task.isCancelled,
                  self.zapGeneration == generation,
                  self.currentRequest?.url == request.url,
                  self.playbackState.isBusy else {
                return
            }
            self.connectTimeoutTask = nil
            await self.activeEngine.stopAndTeardown()
            self.lastTeardownAt = ContinuousClock.now
            self.lastTeardownServerID = request.serverID
            guard !Task.isCancelled,
                  self.zapGeneration == generation,
                  self.currentRequest?.url == request.url else {
                return
            }
            self.handleEngineFailure(
                message: "Stream server didn't respond in time.",
                recoverable: true,
                alreadyTornDown: true,
                isConnectTimeout: true
            )
        }
    }

    private func scheduleStallTimeout(for request: PlaybackRequest, generation: Int) {
        stallTimeoutTask?.cancel()
        stallTimeoutTask = nil

        let timeout = stallTimeout
        guard timeout > .zero, playbackState == .buffering, !isDiagnosingFailure else { return }

        stallTimeoutTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: timeout)
            guard let self,
                  !Task.isCancelled,
                  self.zapGeneration == generation,
                  self.currentRequest?.url == request.url,
                  self.playbackState == .buffering else {
                return
            }
            self.stallTimeoutTask = nil
            await self.activeEngine.stopAndTeardown()
            self.lastTeardownAt = ContinuousClock.now
            self.lastTeardownServerID = request.serverID
            guard !Task.isCancelled,
                  self.zapGeneration == generation,
                  self.currentRequest?.url == request.url else {
                return
            }
            self.handleEngineFailure(message: "Stream stalled while buffering.", recoverable: true, alreadyTornDown: true)
        }
    }

    private func failPlayback(
        for request: PlaybackRequest,
        message: String,
        kind: PlaybackFailureKind,
        generation: Int
    ) {
        connectTimeoutTask?.cancel()
        connectTimeoutTask = nil
        stallTimeoutTask?.cancel()
        stallTimeoutTask = nil
        stablePlaybackTask?.cancel()
        stablePlaybackTask = nil
        reconnectTask?.cancel()
        reconnectTask = nil
        failureDiagnosisTask?.cancel()
        failureDiagnosisTask = nil
        isDiagnosingFailure = false

        healthTracker.recordFailure(channelID: request.channelID, reason: message)
        errorMessage = message
        playbackState = .failed(message, kind: kind)
        syncAudioNowPlayingInfoIfNeeded()

        let previousTask = zapTask
        zapTask = Task { @MainActor [weak self] in
            _ = await previousTask?.result
            guard let self, self.zapGeneration == generation else { return }
            await self.activeEngine.stopAndTeardown()
        }
    }

    private func syncAudioNowPlayingInfoIfNeeded() {
        guard isPlayingAudioOnly,
              let active = activeChannel,
              playbackState.isActiveSession else {
            teardownAudioNowPlayingIfOwned()
            return
        }

        configureAudioRemoteCommandsIfNeeded()
        if audioArtworkChannelID != active.channel.id {
            audioArtworkChannelID = active.channel.id
            audioNowPlayingArtwork = NowPlayingArtworkBuilder.defaultRadioArtwork()
            audioArtworkTask?.cancel()
            audioArtworkTask = nil

            let trimmedIcon = active.channel.iconURL.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedIcon.isEmpty, let url = URL(string: trimmedIcon) {
                let targetChannelID = active.channel.id
                audioArtworkTask = Task { [weak self] in
                    guard let logo = await ChannelLogoCache.shared.loadImage(for: url, maxPixelSize: 600),
                          !Task.isCancelled,
                          let self,
                          self.isPlayingAudioOnly,
                          self.activeChannel?.channel.id == targetChannelID,
                          self.playbackState.isActiveSession else {
                        return
                    }
                    self.audioNowPlayingArtwork = NowPlayingArtworkBuilder.artwork(fromLogo: logo)
                    self.syncAudioNowPlayingInfoIfNeeded()
                }
            }
        }

        let artist = active.channel.categoryName.isEmpty
            ? active.serverName
            : "\(active.serverName) · \(active.channel.categoryName)"
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: active.channel.name,
            MPMediaItemPropertyArtist: artist,
            MPMediaItemPropertyAlbumTitle: active.serverName,
            MPMediaItemPropertyArtwork: audioNowPlayingArtwork ?? NowPlayingArtworkBuilder.defaultRadioArtwork(),
            MPNowPlayingInfoPropertyIsLiveStream: true,
            MPNowPlayingInfoPropertyPlaybackRate: playbackState == .playing ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: 1.0
        ]
    }

    private func configureAudioRemoteCommandsIfNeeded() {
        guard !audioRemoteCommandsConfigured else { return }
        audioRemoteCommandsConfigured = true
        let center = MPRemoteCommandCenter.shared()

        center.playCommand.isEnabled = true
        let playTarget = center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.activeEngine.play()
            }
            return .success
        }

        center.pauseCommand.isEnabled = true
        let pauseTarget = center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.activeEngine.pause()
            }
            return .success
        }

        center.togglePlayPauseCommand.isEnabled = true
        let toggleTarget = center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.togglePlayPause()
            }
            return .success
        }

        center.nextTrackCommand.isEnabled = false
        center.previousTrackCommand.isEnabled = false
        center.skipForwardCommand.isEnabled = false
        center.skipBackwardCommand.isEnabled = false
        center.seekForwardCommand.isEnabled = false
        center.seekBackwardCommand.isEnabled = false
        center.changePlaybackPositionCommand.isEnabled = false

        audioRemoteCommandTargets = [
            (center.playCommand, playTarget),
            (center.pauseCommand, pauseTarget),
            (center.togglePlayPauseCommand, toggleTarget)
        ]
    }

    private func teardownAudioNowPlayingIfOwned() {
        audioArtworkTask?.cancel()
        audioArtworkTask = nil
        audioNowPlayingArtwork = nil
        audioArtworkChannelID = nil
        guard audioRemoteCommandsConfigured else { return }
        for (command, target) in audioRemoteCommandTargets {
            command.removeTarget(target)
        }
        audioRemoteCommandTargets.removeAll()
        audioRemoteCommandsConfigured = false
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }
}
