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
    var isFullscreen = false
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

    private var activeEngine: any PlaybackEngine
    private let engineFactory: @MainActor (PlaybackEngineType) -> any PlaybackEngine
    private let sameServerTeardownDelay: Duration
    private let reconnectDelays: [Duration]

    private var activeServer: ServerSummary?
    private var requestedEngineType: PlaybackEngineType = .vlc
    private var requestedAutoDeinterlace = true
    private var requestedAllowsPiP = true
    private var hasFallenBackToVLCForCurrentChannel = false
    private var visibleVideoSurfaceCount = 0

    private var currentRequest: PlaybackRequest?
    private var currentServerID: UUID?
    private var zapGeneration = 0
    private var reconnectAttempt = 0
    private var zapTask: Task<Void, Never>?
    private var reconnectTask: Task<Void, Never>?

    init(
        initialEngineType: PlaybackEngineType = .vlc,
        sameServerTeardownDelay: Duration = .milliseconds(150),
        reconnectDelays: [Duration] = [.seconds(1), .seconds(2), .seconds(4)],
        engineFactory: @escaping @MainActor (PlaybackEngineType) -> any PlaybackEngine = PlayerStore.defaultEngineFactory
    ) {
        self.engineFactory = engineFactory
        self.sameServerTeardownDelay = sameServerTeardownDelay
        self.reconnectDelays = reconnectDelays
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

    func zap(
        to channel: MatchedChannel,
        server: ServerSummary,
        engineType: PlaybackEngineType,
        autoDeinterlace: Bool,
        allowsPiP: Bool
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
            errorMessage = "Could not build stream URL for \(channel.channel.name)."
            playbackState = .failed(errorMessage ?? "Invalid stream URL")
            return
        }

        let request = PlaybackRequest(
            url: url,
            userAgent: server.resolvedUserAgent(for: channel.channel),
            autoDeinterlace: autoDeinterlace,
            allowsPiP: effectiveEngine == .avPlayer && allowsPiP,
            serverID: server.id,
            channelID: channel.channel.id
        )

        zapGeneration += 1
        let generation = zapGeneration
        reconnectAttempt = 0
        reconnectTask?.cancel()
        reconnectTask = nil
        zapTask?.cancel()

        activeChannel = channel
        activeServer = server
        requestedEngineType = engineType
        requestedAutoDeinterlace = autoDeinterlace
        requestedAllowsPiP = allowsPiP
        hasFallenBackToVLCForCurrentChannel = false
        isDeinterlaceEnabled = autoDeinterlace
        errorMessage = nil
        telemetry = nil
        audioTracks = []
        playbackState = .connecting

        let previousTask = zapTask
        zapTask = Task { @MainActor [weak self] in
            // Wait for any in-flight teardown/load step to conclude cleanly, then tear down before loading.
            _ = await previousTask?.result
            guard let self, !Task.isCancelled, self.zapGeneration == generation else { return }

            let previousServerID = self.currentServerID
            let hadPreviousRequest = self.currentRequest != nil
            self.currentRequest = nil

            await self.activeEngine.stopAndTeardown()
            guard !Task.isCancelled, self.zapGeneration == generation else { return }

            if hadPreviousRequest && previousServerID == server.id && self.sameServerTeardownDelay > .zero {
                try? await Task.sleep(for: self.sameServerTeardownDelay)
                guard !Task.isCancelled, self.zapGeneration == generation else { return }
            }

            if self.activeEngine.engineType != effectiveEngine {
                self.activeEngine.delegate = nil
                let nextEngine = self.engineFactory(effectiveEngine)
                nextEngine.delegate = self
                nextEngine.isMuted = self.isMuted
                nextEngine.isAspectFill = self.isAspectFill
                self.activeEngine = nextEngine
            }

            self.currentRequest = request
            self.currentServerID = server.id
            await self.activeEngine.load(request)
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
        zap(
            to: activeChannel,
            server: server,
            engineType: engineType,
            autoDeinterlace: autoDeinterlace,
            allowsPiP: allowsPiP
        )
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

    func stop() {
        zapGeneration += 1
        let generation = zapGeneration
        reconnectAttempt = 0
        reconnectTask?.cancel()
        reconnectTask = nil
        zapTask?.cancel()

        activeChannel = nil
        activeServer = nil
        hasFallenBackToVLCForCurrentChannel = false
        currentRequest = nil
        currentServerID = nil
        telemetry = nil
        audioTracks = []
        errorMessage = nil
        playbackState = .idle
        isFullscreen = false
        isPiPActive = false

        let previousTask = zapTask
        zapTask = Task { @MainActor [weak self] in
            _ = await previousTask?.result
            guard let self, self.zapGeneration == generation else { return }
            await self.activeEngine.stopAndTeardown()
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
        activeEngine.setDeinterlace(isDeinterlaceEnabled)
    }

    func selectAudioTrack(id: String) {
        activeEngine.selectAudioTrack(id: id)
    }

    func togglePiP() {
        activeEngine.togglePictureInPicture()
    }

    // MARK: - PlaybackEngineDelegate

    func engineDidUpdateState(_ state: PlaybackState) {
        guard currentRequest != nil, playbackState != state else { return }
        playbackState = state
        if state == .playing {
            reconnectAttempt = 0
            errorMessage = nil
            if let channelID = activeChannel?.channel.id {
                healthTracker.recordSuccess(channelID: channelID)
            }
        }
    }

    func engineDidUpdateTelemetry(_ telemetry: StreamTelemetry) {
        guard currentRequest != nil else { return }
        self.telemetry = telemetry
    }

    func engineDidUpdateAudioTracks(_ tracks: [AudioTrackOption]) {
        guard currentRequest != nil else { return }
        audioTracks = tracks
    }

    func engineDidUpdatePiPActive(_ isActive: Bool) {
        let wasPiPActive = isPiPActive
        isPiPActive = isActive
        if wasPiPActive && !isActive && currentRequest != nil && visibleVideoSurfaceCount == 0 && activeChannel != nil {
            stop()
        }
    }

    func engineDidFail(message: String, recoverable: Bool) {
        guard let request = currentRequest else { return }

        if activeEngine.engineType == .avPlayer,
           !hasFallenBackToVLCForCurrentChannel,
           let channel = activeChannel,
           let server = activeServer,
           let vlcURL = server.resolvedStreamURL(for: channel.channel, engineType: .vlc) {
            hasFallenBackToVLCForCurrentChannel = true
            reconnectAttempt = 0
            reconnectTask?.cancel()
            reconnectTask = nil
            zapGeneration += 1
            let generation = zapGeneration
            let fallbackRequest = PlaybackRequest(
                url: vlcURL,
                userAgent: server.resolvedUserAgent(for: channel.channel),
                autoDeinterlace: requestedAutoDeinterlace,
                allowsPiP: false,
                serverID: server.id,
                channelID: channel.channel.id
            )

            telemetry = nil
            audioTracks = []
            errorMessage = nil
            playbackState = .connecting

            let previousTask = zapTask
            zapTask = Task { @MainActor [weak self] in
                _ = await previousTask?.result
                guard let self, !Task.isCancelled, self.zapGeneration == generation else { return }

                self.activeEngine.delegate = nil
                await self.activeEngine.stopAndTeardown()
                guard !Task.isCancelled, self.zapGeneration == generation else { return }

                let vlcEngine = self.engineFactory(.vlc)
                vlcEngine.delegate = self
                vlcEngine.isMuted = self.isMuted
                vlcEngine.isAspectFill = self.isAspectFill
                self.activeEngine = vlcEngine
                self.currentRequest = fallbackRequest
                self.currentServerID = server.id
                await vlcEngine.load(fallbackRequest)
            }
            return
        }

        let generation = zapGeneration

        guard recoverable, reconnectAttempt < reconnectDelays.count else {
            healthTracker.recordFailure(channelID: request.channelID, reason: message)
            errorMessage = message
            playbackState = .failed(message)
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
        }
    }
}
