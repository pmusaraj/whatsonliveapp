#if !os(tvOS)
import AVKit
#endif
import CoreMedia
import UIKit
@preconcurrency import VLCKit

@MainActor
final class VLCPlayerEngine: NSObject, PlaybackEngine {
    let engineType: PlaybackEngineType = .vlc

    private static var libraryCacheByUserAgent: [String: VLCLibrary] = [:]

    private static func sharedLibrary(forUserAgent userAgent: String) -> VLCLibrary {
        if userAgent.isEmpty {
            return VLCLibrary.shared()
        }
        if let cached = libraryCacheByUserAgent[userAgent] {
            return cached
        }
        let library = VLCLibrary(options: ["--http-user-agent=\(userAgent)"])
        libraryCacheByUserAgent[userAgent] = library
        return library
    }

    private final class UncheckedMediaPlayerBox: @unchecked Sendable {
        var player: VLCMediaPlayer?
        init(_ player: VLCMediaPlayer) {
            self.player = player
        }
    }

    #if !os(tvOS)
    private let pipMediaController = VLCPiPMediaController()
    private let containerView: VLCVideoDrawableView
    private weak var pipWindowController: (any VLCPictureInPictureWindowControlling)?
    private var allowsPiP = false
    private var isPiPActive = false
    private var isStoppingPiPProgrammatically = false
    private var lastPiPPauseAt: ContinuousClock.Instant?
    #else
    private let containerView = VLCVideoDrawableView()
    #endif

    var renderView: UIView { containerView }

    weak var delegate: PlaybackEngineDelegate?

    var isMuted: Bool = false {
        didSet {
            mediaPlayer?.audio?.isMuted = isMuted
        }
    }

    var isAspectFill: Bool = false {
        didSet {
            applyAspectMode()
        }
    }

    var isPiPSupported: Bool {
        #if os(tvOS)
        false
        #else
        AVPictureInPictureController.isPictureInPictureSupported()
        #endif
    }

    private var mediaPlayer: VLCMediaPlayer?
    private var activeDelegateProxy: VLCPlayerDelegateProxy?
    private var telemetryTask: Task<Void, Never>?
    private var transitionResumeTask: Task<Void, Never>?
    private var loadGeneration: UInt64 = 0
    private var isStopping = false
    private var isPausedByUser = false
    private var shouldResumeAfterAudioInterruption = false
    private var hasStartedPlaying = false
    private var hasObservedOpening = false
    private var hasNotifiedFailureForCurrentLoad = false
    private var autoDeinterlace = true
    private var lastReportedState: PlaybackState = .idle
    private var lastObservedTimeMs: Int32?
    private var lastTimeAdvancedAt: ContinuousClock.Instant?
    private var transitionResumeDeadline: ContinuousClock.Instant?
    private let audioSessionObserver = AudioSessionObserver()

    override init() {
        #if !os(tvOS)
        self.containerView = VLCVideoDrawableView(mediaController: pipMediaController)
        #endif
        super.init()
        containerView.backgroundColor = .black
        containerView.clipsToBounds = true
        containerView.onBoundsChange = { [weak self] _ in
            self?.applyAspectMode()
        }

        #if !os(tvOS)
        pipMediaController.configure(
            onPlay: { [weak self] in
                guard let self, !self.isStopping else { return }
                self.play()
            },
            onPause: { [weak self] in
                guard let self, !self.isStopping else { return }
                self.lastPiPPauseAt = ContinuousClock.now
                self.pause()
                self.reportState(.paused)
            }
        )
        containerView.setOnPictureInPictureReady { [weak self] controller in
            self?.handlePiPWindowControllerReady(controller)
        }
        #endif
    }

    func load(_ request: PlaybackRequest) async {
        await stopAndTeardown()
        loadGeneration &+= 1
        let generation = loadGeneration
        isStopping = false
        isPausedByUser = false
        shouldResumeAfterAudioInterruption = false
        hasStartedPlaying = false
        hasObservedOpening = false
        hasNotifiedFailureForCurrentLoad = false
        lastReportedState = .idle
        lastObservedTimeMs = nil
        lastTimeAdvancedAt = nil
        transitionResumeDeadline = nil
        transitionResumeTask?.cancel()
        transitionResumeTask = nil
        autoDeinterlace = request.autoDeinterlace

        #if !os(tvOS)
        allowsPiP = request.allowsPiP
        isPiPActive = false
        isStoppingPiPProgrammatically = false
        lastPiPPauseAt = nil
        pipWindowController = nil
        pipMediaController.setPlaying(false)
        containerView.setAllowsAutomaticPiP(request.allowsPiP)
        #endif

        AudioSessionConfigurator.activatePlaybackSession()
        reportState(.connecting)

        let trimmedUA = request.userAgent.trimmingCharacters(in: .whitespacesAndNewlines)
        let library = Self.sharedLibrary(forUserAgent: trimmedUA)
        let player = VLCMediaPlayer(library: library)

        guard let media = VLCMedia(url: request.url) else {
            delegate?.engineDidFail(message: "Could not initialize stream media.", recoverable: false)
            return
        }
        media.addOption(":network-caching=1000")
        media.addOption(":http-reconnect=true")
        media.addOption(":clock-jitter=0")
        if !trimmedUA.isEmpty {
            media.addOption(":http-user-agent=\(trimmedUA)")
        }
        if request.autoDeinterlace {
            media.addOption(":deinterlace=-1")
            media.addOption(":deinterlace-mode=yadif2x")
            media.addOption(":videotoolbox-temporal-deinterlacing")
        } else {
            media.addOption(":deinterlace=0")
        }

        let proxy = VLCPlayerDelegateProxy(engine: self, generation: generation)
        activeDelegateProxy = proxy
        player.delegate = proxy
        player.drawable = containerView
        player.media = media
        player.audio?.isMuted = isMuted
        applyDeinterlaceSetting(enabled: request.autoDeinterlace, on: player)

        mediaPlayer = player
        applyAspectMode()
        audioSessionObserver.start { [weak self] event in
            self?.handleAudioSessionEvent(event)
        }
        player.play()
        startTelemetryPolling(for: player, generation: generation)
    }

    private func applyDeinterlaceSetting(enabled: Bool, on player: VLCMediaPlayer) {
        player.setDeinterlace(enabled ? .auto : .off, withFilter: "yadif2x")
    }

    func play() {
        isPausedByUser = false
        shouldResumeAfterAudioInterruption = false
        #if !os(tvOS)
        lastPiPPauseAt = nil
        #endif
        AudioSessionConfigurator.activatePlaybackSession()
        mediaPlayer?.play()
        #if !os(tvOS)
        syncPiPPlaybackState(isPlaying: true)
        #endif
    }

    func pause() {
        isPausedByUser = true
        shouldResumeAfterAudioInterruption = false
        transitionResumeDeadline = nil
        transitionResumeTask?.cancel()
        transitionResumeTask = nil
        mediaPlayer?.pause()
        #if !os(tvOS)
        syncPiPPlaybackState(isPlaying: false)
        #endif
    }

    func stopAndTeardown() async {
        loadGeneration &+= 1
        isStopping = true
        isPausedByUser = false
        shouldResumeAfterAudioInterruption = false
        audioSessionObserver.stop()
        hasStartedPlaying = false
        hasObservedOpening = false
        hasNotifiedFailureForCurrentLoad = false
        lastReportedState = .idle
        lastObservedTimeMs = nil
        lastTimeAdvancedAt = nil
        transitionResumeDeadline = nil
        transitionResumeTask?.cancel()
        transitionResumeTask = nil
        telemetryTask?.cancel()
        telemetryTask = nil

        #if !os(tvOS)
        allowsPiP = false
        containerView.setAllowsAutomaticPiP(false)
        pipMediaController.setPlaying(false)
        let activePiPController = pipWindowController
        pipWindowController = nil
        activePiPController?.stateChangeEventHandler = nil
        if isPiPActive {
            isStoppingPiPProgrammatically = true
            activePiPController?.stopPictureInPicture()
        }
        isPiPActive = false
        isStoppingPiPProgrammatically = false
        lastPiPPauseAt = nil
        #endif

        activeDelegateProxy = nil
        if let player = mediaPlayer {
            player.delegate = nil
            player.stop()
            player.drawable = nil
            player.media = nil
            mediaPlayer = nil
            let box = UncheckedMediaPlayerBox(player)
            Task.detached(priority: .utility) {
                box.player = nil
            }
        }

        for subview in containerView.subviews {
            subview.removeFromSuperview()
        }

        delegate?.engineDidUpdateAudioTracks([])
        delegate?.engineDidUpdatePiPActive(false)
    }

    func selectAudioTrack(id: String) {
        guard let player = mediaPlayer,
              let targetTrack = player.audioTracks.first(where: { $0.trackId == id }) else {
            return
        }
        targetTrack.isSelectedExclusively = true
        refreshAudioTracks(for: player)
    }

    func setDeinterlace(_ enabled: Bool) {
        autoDeinterlace = enabled
        if let mediaPlayer {
            applyDeinterlaceSetting(enabled: enabled, on: mediaPlayer)
        }
    }

    func togglePictureInPicture() {
        #if !os(tvOS)
        guard !isStopping, allowsPiP, pipWindowController != nil else { return }
        if isPiPActive {
            stopPictureInPictureIfActive()
        } else if !isPausedByUser, mediaPlayer != nil {
            _ = startPictureInPictureIfPossible()
        }
        #endif
    }

    @discardableResult
    func startPictureInPictureIfPossible() -> Bool {
        #if !os(tvOS)
        guard !isStopping, !isPausedByUser, allowsPiP, mediaPlayer != nil else { return false }
        if isPiPActive {
            return true
        }
        guard isPiPSupported, let pipWindowController else {
            return false
        }
        AudioSessionConfigurator.activatePlaybackSession()
        syncPiPPlaybackState(isPlaying: !isPausedByUser && (hasStartedPlaying || mediaPlayer?.isPlaying == true))
        pipWindowController.startPictureInPicture()
        return true
        #else
        return false
        #endif
    }

    func stopPictureInPictureIfActive() {
        #if !os(tvOS)
        guard isPiPActive, let pipWindowController else { return }
        isStoppingPiPProgrammatically = true
        pipWindowController.stopPictureInPicture()
        #endif
    }

    func prepareForSurfaceTransition() {
        guard !isStopping, !isPausedByUser, mediaPlayer != nil else { return }
        transitionResumeDeadline = ContinuousClock.now + .seconds(2)
    }

    func handleRenderSurfaceAttached() {
        guard !isStopping, let player = mediaPlayer else { return }
        containerView.setNeedsLayout()
        containerView.layoutIfNeeded()
        applyAspectMode()

        guard !isPausedByUser,
              let deadline = transitionResumeDeadline,
              ContinuousClock.now <= deadline else {
            return
        }

        let generation = loadGeneration
        resumeIfSpuriouslyPaused(player)
        transitionResumeTask?.cancel()
        transitionResumeTask = Task { [weak self] in
            for delay in [Duration.milliseconds(150), Duration.milliseconds(350)] {
                try? await Task.sleep(for: delay)
                guard let self,
                      !Task.isCancelled,
                      self.loadGeneration == generation,
                      !self.isStopping,
                      !self.isPausedByUser else { return }
                guard let currentDeadline = self.transitionResumeDeadline,
                      ContinuousClock.now <= currentDeadline,
                      self.mediaPlayer === player else {
                    return
                }
                self.containerView.setNeedsLayout()
                self.containerView.layoutIfNeeded()
                self.applyAspectMode()
                self.resumeIfSpuriouslyPaused(player)
            }
        }
    }

    #if !os(tvOS)
    private func handlePiPWindowControllerReady(_ controller: any VLCPictureInPictureWindowControlling) {
        guard !isStopping, mediaPlayer != nil else { return }
        let generation = loadGeneration
        pipWindowController = controller
        controller.stateChangeEventHandler = { [weak self] isStarted in
            if Thread.isMainThread {
                MainActor.assumeIsolated {
                    self?.handlePiPStateChanged(isStarted: isStarted, generation: generation)
                }
            } else {
                Task { @MainActor [weak self] in
                    self?.handlePiPStateChanged(isStarted: isStarted, generation: generation)
                }
            }
        }
        syncPiPPlaybackState(isPlaying: !isPausedByUser && (hasStartedPlaying || mediaPlayer?.isPlaying == true))
    }

    private func handlePiPStateChanged(isStarted: Bool, generation: UInt64) {
        guard loadGeneration == generation else { return }
        let wasActive = isPiPActive
        isPiPActive = isStarted
        if isStarted {
            isStoppingPiPProgrammatically = false
            lastPiPPauseAt = nil
            delegate?.engineDidUpdatePiPActive(true)
            return
        }

        let stoppedProgrammatically = isStoppingPiPProgrammatically
        isStoppingPiPProgrammatically = false
        let closedViaPiPXButton = lastPiPPauseAt.map { ContinuousClock.now - $0 < .milliseconds(500) } ?? false
        lastPiPPauseAt = nil

        if wasActive && !isStopping && !stoppedProgrammatically && !closedViaPiPXButton && mediaPlayer != nil {
            delegate?.engineDidRequestRestoreFromPiP()
        }
        delegate?.engineDidUpdatePiPActive(false)
    }

    private func syncPiPPlaybackState(isPlaying: Bool) {
        pipMediaController.setPlaying(isPlaying)
        pipWindowController?.invalidatePlaybackState()
    }
    #endif

    private func resumeIfSpuriouslyPaused(_ player: VLCMediaPlayer) {
        if player.state == .paused || (hasStartedPlaying && !player.isPlaying) {
            AudioSessionConfigurator.activatePlaybackSession()
            player.play()
        }
    }

    private func handleAudioSessionEvent(_ event: AudioSessionEvent) {
        switch event {
        case .interruptionBegan:
            guard !isStopping, let player = mediaPlayer else { return }
            shouldResumeAfterAudioInterruption = !isPausedByUser
            if player.isPlaying {
                player.pause()
            }
        case .interruptionEnded(let shouldResume):
            let shouldResumePlayback = shouldResume && shouldResumeAfterAudioInterruption
            shouldResumeAfterAudioInterruption = false
            guard !isStopping, !isPausedByUser, let player = mediaPlayer else { return }
            if shouldResumePlayback {
                AudioSessionConfigurator.activatePlaybackSession()
                player.play()
            } else {
                isPausedByUser = true
                if player.state == .paused {
                    reportState(.paused)
                }
            }
        case .oldDeviceUnavailable:
            guard !isStopping, mediaPlayer != nil else { return }
            shouldResumeAfterAudioInterruption = false
            pause()
            reportState(.paused)
        case .routeChanged:
            guard !isStopping, !isPausedByUser, !shouldResumeAfterAudioInterruption,
                  let player = mediaPlayer else {
                return
            }
            if player.state == .paused || (hasStartedPlaying && !player.isPlaying) {
                AudioSessionConfigurator.activatePlaybackSession()
                player.play()
            }
        case .mediaServicesWereReset:
            guard !isStopping else { return }
            _ = AudioSessionConfigurator.activatePlaybackSession(force: true)
            if !isPausedByUser, mediaPlayer != nil {
                notifyFailure(message: "Media services were reset.", recoverable: true)
            }
        }
    }

    // MARK: - Playback Handlers

    private func reportState(_ state: PlaybackState) {
        guard lastReportedState != state else { return }
        lastReportedState = state
        delegate?.engineDidUpdateState(state)
    }

    private func hasActiveVideoPlayback(_ player: VLCMediaPlayer) -> Bool {
        player.isPlaying && (player.hasVideoOut || player.videoSize.width > 0 || player.time.intValue > 0)
    }

    private func markPlayingIfNeeded(for player: VLCMediaPlayer) {
        let wasPlaying = hasStartedPlaying
        hasStartedPlaying = true
        hasObservedOpening = true
        hasNotifiedFailureForCurrentLoad = false
        lastTimeAdvancedAt = ContinuousClock.now
        reportState(.playing)
        #if !os(tvOS)
        if !wasPlaying || !pipMediaController.isMediaPlaying() {
            syncPiPPlaybackState(isPlaying: true)
        }
        #endif
        if !wasPlaying {
            publishTelemetry(for: player)
            refreshAudioTracks(for: player)
        }
    }

    fileprivate func handleTimeChanged(generation: UInt64) {
        guard loadGeneration == generation, !isStopping, let player = mediaPlayer, player.state != .paused else { return }
        lastObservedTimeMs = player.time.intValue
        markPlayingIfNeeded(for: player)
    }

    fileprivate func handleBufferingChanged(_ progress: Float, generation: UInt64) {
        guard loadGeneration == generation, !isStopping, let player = mediaPlayer else { return }
        hasObservedOpening = true

        if progress >= 1.0 {
            if hasActiveVideoPlayback(player) {
                markPlayingIfNeeded(for: player)
            }
        } else if hasActiveVideoPlayback(player) {
            if !hasStartedPlaying {
                markPlayingIfNeeded(for: player)
            } else if let last = lastTimeAdvancedAt, ContinuousClock.now - last > .seconds(3) {
                reportState(.buffering)
            } else {
                reportState(.playing)
            }
        } else if !hasStartedPlaying {
            reportState(.buffering)
        }
    }

    fileprivate func handleTracksChanged(generation: UInt64) {
        guard loadGeneration == generation, !isStopping, let player = mediaPlayer else { return }
        if hasActiveVideoPlayback(player) {
            markPlayingIfNeeded(for: player)
        }
        publishTelemetry(for: player)
        refreshAudioTracks(for: player)
    }

    fileprivate func handleStateChange(_ newState: VLCMediaPlayerState, generation: UInt64) {
        guard loadGeneration == generation, !isStopping, let player = mediaPlayer else { return }

        switch newState {
        case .nothingSpecial, .stopping:
            break
        case .opening:
            hasObservedOpening = true
            if !hasStartedPlaying {
                reportState(.connecting)
            }
        case .playing:
            hasObservedOpening = true
            if hasActiveVideoPlayback(player) {
                markPlayingIfNeeded(for: player)
            }
        case .paused:
            hasObservedOpening = true
            if !isPausedByUser,
               let deadline = transitionResumeDeadline,
               ContinuousClock.now <= deadline {
                AudioSessionConfigurator.activatePlaybackSession()
                player.play()
                return
            }
            #if !os(tvOS)
            syncPiPPlaybackState(isPlaying: false)
            #endif
            reportState(.paused)
        case .error:
            notifyFailure(message: "Stream failed to play.", recoverable: true)
        case .stopped:
            guard !isPausedByUser, (hasObservedOpening || hasStartedPlaying) else { return }
            let message = hasStartedPlaying ? "Stream disconnected." : "Stream failed to load."
            notifyFailure(message: message, recoverable: true)
        @unknown default:
            break
        }
    }

    private func notifyFailure(message: String, recoverable: Bool) {
        guard !isStopping, !hasNotifiedFailureForCurrentLoad else { return }
        hasNotifiedFailureForCurrentLoad = true
        #if !os(tvOS)
        syncPiPPlaybackState(isPlaying: false)
        #endif
        delegate?.engineDidFail(message: message, recoverable: recoverable)
    }

    // MARK: - Aspect, Telemetry & Tracks

    private func applyAspectMode() {
        guard let player = mediaPlayer else { return }
        player.videoFitMode = isAspectFill ? .larger : .smaller
    }

    private func startTelemetryPolling(for player: VLCMediaPlayer, generation: UInt64) {
        telemetryTask?.cancel()
        telemetryTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self,
                      self.loadGeneration == generation,
                      !self.isStopping,
                      self.mediaPlayer === player else { break }
                if player.state == .opening {
                    self.hasObservedOpening = true
                }
                if !self.hasStartedPlaying, self.hasActiveVideoPlayback(player) {
                    self.markPlayingIfNeeded(for: player)
                }
                if !self.isPausedByUser && (player.state == .error || (player.state == .stopped && (self.hasObservedOpening || self.hasStartedPlaying))) {
                    let message = self.hasStartedPlaying ? "Stream disconnected." : "Stream failed to load."
                    self.notifyFailure(message: message, recoverable: true)
                    break
                }
                if self.hasStartedPlaying && !self.isPausedByUser && player.state != .paused {
                    let currentMs = player.time.intValue
                    if currentMs > 0 && currentMs != self.lastObservedTimeMs {
                        self.lastObservedTimeMs = currentMs
                        self.lastTimeAdvancedAt = ContinuousClock.now
                    }
                    if let lastAdvanced = self.lastTimeAdvancedAt {
                        let stalledDuration = ContinuousClock.now - lastAdvanced
                        if stalledDuration > .seconds(12) {
                            self.notifyFailure(message: "Stream stalled while buffering.", recoverable: true)
                            break
                        } else if stalledDuration > .seconds(4) {
                            self.reportState(.buffering)
                        }
                    }
                }
                self.publishTelemetry(for: player)
                self.refreshAudioTracks(for: player)
                let interval: Duration = self.hasStartedPlaying ? .seconds(2) : .milliseconds(300)
                try? await Task.sleep(for: interval)
            }
        }
    }

    private func publishTelemetry(for player: VLCMediaPlayer) {
        let videoSize = player.videoSize
        var width = Int(videoSize.width.rounded())
        var height = Int(videoSize.height.rounded())
        var fps = 0.0
        var videoCodec: String?
        var bitrateKbps: Int?

        let selectedVideoTrack: VLCMedia.Track? =
            player.videoTracks.first(where: \.isSelected)
            ?? player.videoTracks.first
            ?? player.media?.videoTracks.first

        if let track = selectedVideoTrack {
            if let videoInfo = track.video {
                if width == 0 {
                    width = Int(videoInfo.width)
                }
                if height == 0 {
                    height = Int(videoInfo.height)
                }
                if videoInfo.frameRate > 0, videoInfo.frameRateDenominator > 0 {
                    fps = Double(videoInfo.frameRate) / Double(videoInfo.frameRateDenominator)
                }
            }

            let vlcCodec = track.codecName()
            if !vlcCodec.isEmpty {
                videoCodec = normalizedCodecLabel(vlcCodec)
            } else {
                let rawFourCC = track.fourcc != 0 ? track.fourcc : track.codec
                if rawFourCC != 0 {
                    videoCodec = StreamTelemetry.codecName(from: FourCharCode(rawFourCC))
                }
            }

            if track.bitrate > 0 {
                bitrateKbps = Int(track.bitrate / 1000)
            }
        }

        let selectedAudioTrack: VLCMedia.Track? =
            player.audioTracks.first(where: \.isSelected)
            ?? player.audioTracks.first
            ?? player.media?.audioTracks.first
        let rawAudioCodec = selectedAudioTrack?.codecName()
        let audioCodec = (rawAudioCodec?.isEmpty == false) ? rawAudioCodec : nil

        let hasVideoTrack = selectedVideoTrack != nil || width > 0 || height > 0 || videoCodec != nil

        let telemetry = StreamTelemetry(
            width: width,
            height: height,
            fps: fps,
            videoCodec: videoCodec,
            audioCodec: audioCodec,
            videoBitrateKbps: bitrateKbps,
            engineName: engineType.shortName,
            hasVideoTrack: hasVideoTrack
        )
        delegate?.engineDidUpdateTelemetry(telemetry)
    }

    private func normalizedCodecLabel(_ raw: String) -> String {
        let lower = raw.lowercased()
        if lower.contains("h265") || lower.contains("hevc") {
            return "HEVC"
        }
        if lower.contains("h264") || lower.contains("avc") || lower.contains("mpeg-4 avc") {
            return "H.264"
        }
        if lower.contains("mpeg-2") || lower.contains("mpgv") {
            return "MPEG-2"
        }
        if lower.contains("av1") {
            return "AV1"
        }
        return raw
    }

    private func refreshAudioTracks(for player: VLCMediaPlayer) {
        let options = player.audioTracks.map { track in
            let trimmedName = track.trackName.trimmingCharacters(in: .whitespacesAndNewlines)
            let displayName = trimmedName.isEmpty
                ? (track.language ?? "Track \(track.trackId)")
                : trimmedName
            return AudioTrackOption(
                id: track.trackId,
                displayName: displayName,
                languageCode: track.language,
                isSelected: track.isSelected
            )
        }
        delegate?.engineDidUpdateAudioTracks(options)
    }
}

private final class VLCPlayerDelegateProxy: NSObject, VLCMediaPlayerDelegate, @unchecked Sendable {
    private weak var engine: VLCPlayerEngine?
    private let generation: UInt64

    init(engine: VLCPlayerEngine, generation: UInt64) {
        self.engine = engine
        self.generation = generation
    }

    func mediaPlayerStateChanged(_ newState: VLCMediaPlayerState) {
        let engine = self.engine
        let generation = self.generation
        Task { @MainActor in
            engine?.handleStateChange(newState, generation: generation)
        }
    }

    func mediaPlayerBufferingChanged(_ progress: Float) {
        let engine = self.engine
        let generation = self.generation
        Task { @MainActor in
            engine?.handleBufferingChanged(progress, generation: generation)
        }
    }

    func mediaPlayerTrackAdded(_ trackId: String, with trackType: VLCMedia.TrackType) {
        _ = (trackId, trackType)
        let engine = self.engine
        let generation = self.generation
        Task { @MainActor in
            engine?.handleTracksChanged(generation: generation)
        }
    }

    func mediaPlayerTrackUpdated(_ trackId: String, with trackType: VLCMedia.TrackType) {
        _ = (trackId, trackType)
        let engine = self.engine
        let generation = self.generation
        Task { @MainActor in
            engine?.handleTracksChanged(generation: generation)
        }
    }

    func mediaPlayerTrackSelected(
        _ trackType: VLCMedia.TrackType,
        selectedId: String,
        unselectedId: String
    ) {
        _ = (trackType, selectedId, unselectedId)
        let engine = self.engine
        let generation = self.generation
        Task { @MainActor in
            engine?.handleTracksChanged(generation: generation)
        }
    }

    func mediaPlayerTimeChanged(_ aNotification: Notification) {
        _ = aNotification
        let engine = self.engine
        let generation = self.generation
        Task { @MainActor in
            engine?.handleTimeChanged(generation: generation)
        }
    }
}
