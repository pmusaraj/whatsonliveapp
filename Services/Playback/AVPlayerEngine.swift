import AVFoundation
import AVKit
import CoreMedia
import UIKit

@MainActor
final class AVPlayerEngine: NSObject, PlaybackEngine, AVPictureInPictureControllerDelegate {
    let engineType: PlaybackEngineType = .avPlayer

    private let containerView = PlayerLayerContainerView()
    var renderView: UIView { containerView }

    weak var delegate: PlaybackEngineDelegate?

    var isMuted: Bool = false {
        didSet {
            player?.isMuted = isMuted
        }
    }

    var isAspectFill: Bool = false {
        didSet {
            containerView.playerLayer.videoGravity = isAspectFill ? .resizeAspectFill : .resizeAspect
        }
    }

    var isPiPSupported: Bool {
        AVPictureInPictureController.isPictureInPictureSupported()
    }

    private var player: AVPlayer?
    private var pipController: AVPictureInPictureController?
    private var statusObservation: NSKeyValueObservation?
    private var timeControlObservation: NSKeyValueObservation?
    private var failureObserverTask: Task<Void, Never>?
    private var stallObserverTask: Task<Void, Never>?
    private var endObserverTask: Task<Void, Never>?
    private var telemetryTask: Task<Void, Never>?
    private var transitionResumeTask: Task<Void, Never>?
    private var pendingPiPRestoreTimeoutTask: Task<Void, Never>?
    private var pendingPiPRestoreCompletion: ((Bool) -> Void)?
    private var loadGeneration: UInt64 = 0
    private var isStopping = false
    private var isPausedByUser = false
    private var allowsPiP = false
    private var shouldResumeAfterAudioInterruption = false
    private var hasNotifiedFailureForCurrentLoad = false
    private var transitionResumeDeadline: ContinuousClock.Instant?
    private let audioSessionObserver = AudioSessionObserver()

    override init() {
        super.init()
        containerView.backgroundColor = .black
        containerView.playerLayer.videoGravity = .resizeAspect
    }

    func load(_ request: PlaybackRequest) async {
        await stopAndTeardown()
        loadGeneration &+= 1
        let generation = loadGeneration
        isStopping = false
        isPausedByUser = false
        allowsPiP = request.allowsPiP
        shouldResumeAfterAudioInterruption = false
        hasNotifiedFailureForCurrentLoad = false
        transitionResumeDeadline = nil
        transitionResumeTask?.cancel()
        transitionResumeTask = nil

        AudioSessionConfigurator.activatePlaybackSession()
        delegate?.engineDidUpdateState(.connecting)

        var assetOptions: [String: Any] = [:]
        let userAgent = request.userAgent.trimmingCharacters(in: .whitespacesAndNewlines)
        if !userAgent.isEmpty {
            assetOptions[AVURLAssetHTTPUserAgentKey] = userAgent
        }

        let asset = AVURLAsset(url: request.url, options: assetOptions)
        let item = AVPlayerItem(asset: asset)
        item.preferredForwardBufferDuration = 2.0

        let avPlayer = AVPlayer(playerItem: item)
        avPlayer.isMuted = isMuted
        #if !os(tvOS)
        avPlayer.allowsExternalPlayback = true
        avPlayer.usesExternalPlaybackWhileExternalScreenIsActive = true
        #endif
        avPlayer.automaticallyWaitsToMinimizeStalling = true
        avPlayer.audiovisualBackgroundPlaybackPolicy = .continuesIfPossible

        player = avPlayer
        containerView.playerLayer.player = avPlayer
        containerView.playerLayer.videoGravity = isAspectFill ? .resizeAspectFill : .resizeAspect

        configurePiPControllerIfNeeded()

        attachObservers(to: avPlayer, item: item, generation: generation)
        audioSessionObserver.start { [weak self] event in
            self?.handleAudioSessionEvent(event)
        }
        avPlayer.play()
        startTelemetryPolling(item: item, generation: generation)
    }

    func play() {
        isPausedByUser = false
        shouldResumeAfterAudioInterruption = false
        AudioSessionConfigurator.activatePlaybackSession()
        if let item = player?.currentItem,
           let lastRange = item.seekableTimeRanges.last?.timeRangeValue {
            let liveEdge = CMTimeAdd(lastRange.start, lastRange.duration)
            let current = item.currentTime()
            if liveEdge.isValid, liveEdge.isNumeric, current.isValid, current.isNumeric {
                let behindSeconds = CMTimeGetSeconds(CMTimeSubtract(liveEdge, current))
                if behindSeconds.isFinite && behindSeconds > 15 {
                    item.seek(to: liveEdge, toleranceBefore: .positiveInfinity, toleranceAfter: .zero, completionHandler: nil)
                }
            }
        }
        player?.play()
    }

    func pause() {
        isPausedByUser = true
        shouldResumeAfterAudioInterruption = false
        transitionResumeDeadline = nil
        transitionResumeTask?.cancel()
        transitionResumeTask = nil
        player?.pause()
    }

    func stopAndTeardown() async {
        loadGeneration &+= 1
        isStopping = true
        completePendingPiPRestore(false)
        isPausedByUser = false
        allowsPiP = false
        shouldResumeAfterAudioInterruption = false
        hasNotifiedFailureForCurrentLoad = false
        audioSessionObserver.stop()
        transitionResumeDeadline = nil
        transitionResumeTask?.cancel()
        transitionResumeTask = nil
        telemetryTask?.cancel()
        telemetryTask = nil
        failureObserverTask?.cancel()
        failureObserverTask = nil
        stallObserverTask?.cancel()
        stallObserverTask = nil
        endObserverTask?.cancel()
        endObserverTask = nil
        statusObservation?.invalidate()
        statusObservation = nil
        timeControlObservation?.invalidate()
        timeControlObservation = nil

        if let pipController, pipController.isPictureInPictureActive {
            pipController.stopPictureInPicture()
        }
        pipController?.delegate = nil
        pipController = nil

        player?.pause()
        player?.replaceCurrentItem(with: nil)
        containerView.playerLayer.player = nil
        player = nil
        delegate?.engineDidUpdateAudioTracks([])
        delegate?.engineDidUpdatePiPActive(false)
    }

    func selectAudioTrack(id: String) {
        guard let item = player?.currentItem else { return }
        let generation = loadGeneration
        Task { [weak self] in
            guard let group = try? await item.asset.loadMediaSelectionGroup(for: .audible) else { return }
            guard let self,
                  !Task.isCancelled,
                  self.loadGeneration == generation,
                  !self.isStopping,
                  self.player?.currentItem === item else {
                return
            }
            guard let option = group.options.first(where: { Self.trackID(for: $0) == id }) else { return }
            item.select(option, in: group)
            await self.refreshAudioTracks(item: item, generation: generation)
        }
    }

    func setDeinterlace(_ enabled: Bool) {
        // AVPlayer handles deinterlacing internally when supported by hardware decode.
        _ = enabled
    }

    func togglePictureInPicture() {
        guard let pipController else { return }
        if pipController.isPictureInPictureActive {
            pipController.stopPictureInPicture()
        } else if pipController.isPictureInPicturePossible {
            pipController.startPictureInPicture()
        }
    }

    @discardableResult
    func startPictureInPictureIfPossible() -> Bool {
        #if !os(tvOS)
        guard !isStopping, !isPausedByUser, allowsPiP else { return false }
        configurePiPControllerIfNeeded()
        guard let pipController else { return false }
        if pipController.isPictureInPictureActive {
            return true
        }
        guard pipController.isPictureInPicturePossible else {
            return false
        }
        AudioSessionConfigurator.activatePlaybackSession()
        pipController.startPictureInPicture()
        return true
        #else
        return false
        #endif
    }

    func stopPictureInPictureIfActive() {
        #if !os(tvOS)
        guard let pipController, pipController.isPictureInPictureActive else { return }
        pipController.stopPictureInPicture()
        #endif
    }

    private func configurePiPControllerIfNeeded() {
        guard AVPictureInPictureController.isPictureInPictureSupported(), allowsPiP else { return }
        if pipController == nil {
            let pip = AVPictureInPictureController(playerLayer: containerView.playerLayer)
            pip?.delegate = self
            pipController = pip
        }
        #if !os(tvOS)
        pipController?.canStartPictureInPictureAutomaticallyFromInline = true
        pipController?.requiresLinearPlayback = true
        #endif
    }

    func prepareForSurfaceTransition() {
        guard !isStopping, !isPausedByUser, player != nil else { return }
        transitionResumeDeadline = ContinuousClock.now + .seconds(2)
    }

    func handleRenderSurfaceAttached() {
        guard !isStopping, let avPlayer = player, avPlayer.currentItem != nil else { return }
        if containerView.playerLayer.player !== avPlayer {
            containerView.playerLayer.player = avPlayer
        }
        containerView.playerLayer.videoGravity = isAspectFill ? .resizeAspectFill : .resizeAspect
        configurePiPControllerIfNeeded()
        if containerView.window != nil {
            completePendingPiPRestore(true)
        }

        guard !isPausedByUser,
              let deadline = transitionResumeDeadline,
              ContinuousClock.now <= deadline else {
            return
        }

        let generation = loadGeneration
        resumeIfSpuriouslyPaused(avPlayer)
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
                      self.player === avPlayer else {
                    return
                }
                self.resumeIfSpuriouslyPaused(avPlayer)
            }
        }
    }

    private func resumeIfSpuriouslyPaused(_ avPlayer: AVPlayer) {
        if avPlayer.timeControlStatus == .paused || avPlayer.rate == 0 {
            AudioSessionConfigurator.activatePlaybackSession()
            avPlayer.play()
        }
    }

    private func handleAudioSessionEvent(_ event: AudioSessionEvent) {
        switch event {
        case .interruptionBegan:
            shouldResumeAfterAudioInterruption = !isStopping && !isPausedByUser && player?.currentItem != nil
        case .interruptionEnded(let shouldResume):
            let shouldResumePlayback = shouldResume && shouldResumeAfterAudioInterruption
            shouldResumeAfterAudioInterruption = false
            guard !isStopping, !isPausedByUser, let avPlayer = player, avPlayer.currentItem != nil else { return }
            if shouldResumePlayback {
                AudioSessionConfigurator.activatePlaybackSession()
                avPlayer.play()
            } else {
                isPausedByUser = true
                if avPlayer.timeControlStatus == .paused {
                    delegate?.engineDidUpdateState(.paused)
                }
            }
        case .oldDeviceUnavailable:
            guard !isStopping, player != nil else { return }
            shouldResumeAfterAudioInterruption = false
            pause()
        case .routeChanged:
            guard !isStopping, !isPausedByUser, !shouldResumeAfterAudioInterruption,
                  let avPlayer = player, avPlayer.currentItem != nil else {
                return
            }
            if avPlayer.timeControlStatus == .paused || avPlayer.rate == 0 {
                AudioSessionConfigurator.activatePlaybackSession()
                avPlayer.play()
            }
        case .mediaServicesWereReset:
            guard !isStopping else { return }
            _ = AudioSessionConfigurator.activatePlaybackSession(force: true)
            if !isPausedByUser, let item = player?.currentItem {
                notifyFailure(
                    for: item,
                    error: nil,
                    fallbackMessage: "Media services were reset. Reconnecting..."
                )
            }
        }
    }

    private func attachObservers(to avPlayer: AVPlayer, item: AVPlayerItem, generation: UInt64) {
        statusObservation = item.observe(\.status, options: [.initial, .new]) { [weak self] observedItem, _ in
            Task { @MainActor [weak self] in
                guard let self,
                      self.loadGeneration == generation,
                      !self.isStopping,
                      self.player === avPlayer,
                      self.player?.currentItem === observedItem else { return }
                switch observedItem.status {
                case .readyToPlay:
                    await self.refreshAudioTracks(item: observedItem, generation: generation)
                    guard self.loadGeneration == generation,
                          !self.isStopping,
                          self.player === avPlayer,
                          self.player?.currentItem === observedItem else { return }
                    if avPlayer.timeControlStatus == .playing {
                        self.hasNotifiedFailureForCurrentLoad = false
                        self.delegate?.engineDidUpdateState(.playing)
                    }
                case .failed:
                    self.notifyFailure(
                        for: observedItem,
                        error: observedItem.error,
                        fallbackMessage: "Stream failed to load."
                    )
                case .unknown:
                    break
                @unknown default:
                    break
                }
            }
        }

        timeControlObservation = avPlayer.observe(\.timeControlStatus, options: [.initial, .new]) { [weak self] observedPlayer, _ in
            Task { @MainActor [weak self] in
                guard let self,
                      self.loadGeneration == generation,
                      !self.isStopping,
                      self.player === observedPlayer else { return }
                switch observedPlayer.timeControlStatus {
                case .playing:
                    self.hasNotifiedFailureForCurrentLoad = false
                    self.delegate?.engineDidUpdateState(.playing)
                case .waitingToPlayAtSpecifiedRate:
                    if observedPlayer.currentItem?.status == .readyToPlay {
                        self.delegate?.engineDidUpdateState(.buffering)
                    } else {
                        self.delegate?.engineDidUpdateState(.connecting)
                    }
                case .paused:
                    if !self.isPausedByUser,
                       let deadline = self.transitionResumeDeadline,
                       ContinuousClock.now <= deadline,
                       observedPlayer.currentItem?.status == .readyToPlay {
                        AudioSessionConfigurator.activatePlaybackSession()
                        observedPlayer.play()
                        return
                    }
                    #if !os(tvOS)
                    if self.pipController?.isPictureInPictureActive == true,
                       !self.shouldResumeAfterAudioInterruption {
                        self.isPausedByUser = true
                    }
                    #endif
                    if observedPlayer.currentItem?.status == .readyToPlay {
                        self.delegate?.engineDidUpdateState(.paused)
                    }
                @unknown default:
                    break
                }
            }
        }

        failureObserverTask = Task { [weak self] in
            let notifications = NotificationCenter.default.notifications(
                named: .AVPlayerItemFailedToPlayToEndTime,
                object: item
            )
            for await note in notifications {
                guard let self,
                      self.loadGeneration == generation,
                      !self.isStopping,
                      self.player?.currentItem === item else { break }
                let error = note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error
                self.notifyFailure(
                    for: item,
                    error: error,
                    fallbackMessage: "Playback interrupted."
                )
            }
        }

        stallObserverTask = Task { [weak self] in
            let notifications = NotificationCenter.default.notifications(
                named: .AVPlayerItemPlaybackStalled,
                object: item
            )
            for await _ in notifications {
                guard let self,
                      self.loadGeneration == generation,
                      !self.isStopping,
                      self.player?.currentItem === item else { break }
                self.delegate?.engineDidUpdateState(.buffering)
            }
        }

        endObserverTask = Task { [weak self] in
            let notifications = NotificationCenter.default.notifications(
                named: .AVPlayerItemDidPlayToEndTime,
                object: item
            )
            for await _ in notifications {
                guard let self,
                      self.loadGeneration == generation,
                      !self.isStopping,
                      self.player?.currentItem === item else { break }
                self.notifyFailure(
                    for: item,
                    error: nil,
                    fallbackMessage: "Stream ended unexpectedly."
                )
            }
        }
    }

    private func notifyFailure(for item: AVPlayerItem, error: Error?, fallbackMessage: String) {
        guard !isStopping, !hasNotifiedFailureForCurrentLoad, player?.currentItem === item else { return }
        hasNotifiedFailureForCurrentLoad = true

        let nsError = error as NSError?
        let recentErrorEvent: AVPlayerItemErrorLogEvent? = {
            guard nsError?.domain != NSURLErrorDomain,
                  let event = item.errorLog()?.events.last else {
                return nil
            }
            if let date = event.date, Date.now.timeIntervalSince(date) > 15 {
                return nil
            }
            return event
        }()
        let statusCode = recentErrorEvent?.errorStatusCode
        if statusCode == 403 || statusCode == 451 || nsError?.code == -12660 {
            delegate?.engineDidFail(
                message: "This channel appears to be geo-blocked in your region.",
                recoverable: false
            )
        } else if statusCode == 404 || statusCode == 410 || nsError?.code == -12938 || nsError?.code == -12661 {
            delegate?.engineDidFail(
                message: "Stream is offline or unavailable.",
                recoverable: false
            )
        } else if statusCode == 401 {
            delegate?.engineDidFail(
                message: "Stream authorization failed (HTTP 401).",
                recoverable: false
            )
        } else {
            delegate?.engineDidFail(
                message: error?.localizedDescription ?? fallbackMessage,
                recoverable: true
            )
        }
    }

    private func startTelemetryPolling(item: AVPlayerItem, generation: UInt64) {
        telemetryTask?.cancel()
        telemetryTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self,
                      self.loadGeneration == generation,
                      !self.isStopping,
                      self.player?.currentItem === item else { break }
                if let avPlayer = self.player, avPlayer.timeControlStatus == .playing {
                    self.delegate?.engineDidUpdateState(.playing)
                }
                await self.publishTelemetry(for: item, generation: generation)
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private func publishTelemetry(for item: AVPlayerItem, generation: UInt64) async {
        guard item.status == .readyToPlay,
              loadGeneration == generation,
              !isStopping,
              player?.currentItem === item else { return }

        let size = item.presentationSize
        let width = Int(size.width.rounded())
        let height = Int(size.height.rounded())

        var fps = 0.0
        var videoCodec: String?
        var audioCodec: String?

        let assetVideoTrack = (try? await item.asset.loadTracks(withMediaType: .video))?.first
        let itemVideoTrack = item.tracks.compactMap(\.assetTrack).first(where: { $0.mediaType == .video })
        let primaryVideo = assetVideoTrack ?? itemVideoTrack
        if let primaryVideo {
            if let nominalFPS = try? await primaryVideo.load(.nominalFrameRate), nominalFPS > 0 {
                fps = Double(nominalFPS)
            }
            if let descriptions = try? await primaryVideo.load(.formatDescriptions),
               let firstDesc = descriptions.first {
                let subType = CMFormatDescriptionGetMediaSubType(firstDesc)
                videoCodec = StreamTelemetry.codecName(from: subType)
            }
        }

        if let audioTracks = try? await item.asset.loadTracks(withMediaType: .audio),
           let primaryAudio = audioTracks.first,
           let descriptions = try? await primaryAudio.load(.formatDescriptions),
           let firstDesc = descriptions.first {
            let subType = CMFormatDescriptionGetMediaSubType(firstDesc)
            audioCodec = StreamTelemetry.audioCodecName(from: subType)
        } else if let itemAudioTrack = item.tracks.compactMap(\.assetTrack).first(where: { $0.mediaType == .audio }),
                  let descriptions = try? await itemAudioTrack.load(.formatDescriptions),
                  let firstDesc = descriptions.first {
            let subType = CMFormatDescriptionGetMediaSubType(firstDesc)
            audioCodec = StreamTelemetry.audioCodecName(from: subType)
        }

        guard !Task.isCancelled,
              loadGeneration == generation,
              !isStopping,
              player?.currentItem === item else {
            return
        }

        let indicatedBitrate = item.accessLog()?.events.last?.indicatedBitrate ?? 0
        let bitrateKbps = indicatedBitrate > 0 ? Int((indicatedBitrate / 1000).rounded()) : nil
        let hasVideoTrack = primaryVideo != nil || width > 0 || height > 0 || videoCodec != nil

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

    private func refreshAudioTracks(item: AVPlayerItem, generation: UInt64) async {
        guard let group = try? await item.asset.loadMediaSelectionGroup(for: .audible) else {
            if !Task.isCancelled, loadGeneration == generation, !isStopping, player?.currentItem === item {
                delegate?.engineDidUpdateAudioTracks([])
            }
            return
        }
        guard !Task.isCancelled, loadGeneration == generation, !isStopping, player?.currentItem === item else {
            return
        }
        let selected = item.currentMediaSelection.selectedMediaOption(in: group)
        let options = group.options.map { option in
            AudioTrackOption(
                id: Self.trackID(for: option),
                displayName: option.displayName,
                languageCode: option.locale?.language.languageCode?.identifier,
                isSelected: option == selected
            )
        }
        delegate?.engineDidUpdateAudioTracks(options)
    }

    private static func trackID(for option: AVMediaSelectionOption) -> String {
        let lang = option.locale?.identifier ?? ""
        return "\(option.displayName)|\(lang)"
    }

    nonisolated private func notifyPiPActive(_ isActive: Bool) {
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                delegate?.engineDidUpdatePiPActive(isActive)
            }
        } else {
            Task { @MainActor [weak self] in
                self?.delegate?.engineDidUpdatePiPActive(isActive)
            }
        }
    }

    private func completePendingPiPRestore(_ restored: Bool) {
        pendingPiPRestoreTimeoutTask?.cancel()
        pendingPiPRestoreTimeoutTask = nil
        guard let completion = pendingPiPRestoreCompletion else { return }
        pendingPiPRestoreCompletion = nil
        completion(restored)
    }

    nonisolated func pictureInPictureControllerWillStartPictureInPicture(
        _ pictureInPictureController: AVPictureInPictureController
    ) {
    }

    nonisolated func pictureInPictureControllerDidStartPictureInPicture(
        _ pictureInPictureController: AVPictureInPictureController
    ) {
        notifyPiPActive(true)
    }

    nonisolated func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        failedToStartPictureInPictureWithError error: Error
    ) {
        notifyPiPActive(false)
    }

    nonisolated func pictureInPictureControllerDidStopPictureInPicture(
        _ pictureInPictureController: AVPictureInPictureController
    ) {
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                completePendingPiPRestore(true)
            }
        } else {
            Task { @MainActor [weak self] in
                self?.completePendingPiPRestore(true)
            }
        }
        notifyPiPActive(false)
    }

    nonisolated func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void
    ) {
        final class CompletionBox: @unchecked Sendable {
            let handler: (Bool) -> Void
            init(_ handler: @escaping (Bool) -> Void) { self.handler = handler }
        }
        let box = CompletionBox(completionHandler)
        let enqueueRestore: @MainActor () -> Void = { [weak self] in
            guard let self else {
                box.handler(false)
                return
            }
            self.completePendingPiPRestore(false)
            self.pendingPiPRestoreCompletion = box.handler
            let generation = self.loadGeneration
            self.pendingPiPRestoreTimeoutTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(1))
                guard let self, !Task.isCancelled, self.loadGeneration == generation else { return }
                self.completePendingPiPRestore(true)
            }
            self.delegate?.engineDidRequestRestoreFromPiP()
        }
        if Thread.isMainThread {
            MainActor.assumeIsolated { enqueueRestore() }
        } else {
            Task { @MainActor in enqueueRestore() }
        }
    }
}
