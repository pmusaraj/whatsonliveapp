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
    private var telemetryTask: Task<Void, Never>?
    private var transitionResumeTask: Task<Void, Never>?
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
            assetOptions["AVURLAssetHTTPHeaderFieldsKey"] = ["User-Agent": userAgent]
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

        attachObservers(to: avPlayer, item: item)
        audioSessionObserver.start { [weak self] event in
            self?.handleAudioSessionEvent(event)
        }
        avPlayer.play()
        startTelemetryPolling(item: item)
    }

    func play() {
        isPausedByUser = false
        shouldResumeAfterAudioInterruption = false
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
        isStopping = true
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
        Task { [weak self] in
            guard let group = try? await item.asset.loadMediaSelectionGroup(for: .audible) else { return }
            guard let option = group.options.first(where: { Self.trackID(for: $0) == id }) else { return }
            item.select(option, in: group)
            await self?.refreshAudioTracks(item: item)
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

        guard !isPausedByUser,
              let deadline = transitionResumeDeadline,
              ContinuousClock.now <= deadline else {
            return
        }

        resumeIfSpuriouslyPaused(avPlayer)
        transitionResumeTask?.cancel()
        transitionResumeTask = Task { [weak self] in
            for delay in [Duration.milliseconds(150), Duration.milliseconds(350)] {
                try? await Task.sleep(for: delay)
                guard let self, !Task.isCancelled, !self.isStopping, !self.isPausedByUser else { return }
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
            } else if avPlayer.timeControlStatus == .paused {
                delegate?.engineDidUpdateState(.paused)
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
        }
    }

    private func attachObservers(to avPlayer: AVPlayer, item: AVPlayerItem) {
        statusObservation = item.observe(\.status, options: [.initial, .new]) { [weak self] observedItem, _ in
            Task { @MainActor [weak self] in
                guard let self, !self.isStopping else { return }
                switch observedItem.status {
                case .readyToPlay:
                    await self.refreshAudioTracks(item: observedItem)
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
                guard let self, !self.isStopping else { return }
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
                guard let self, !self.isStopping else { break }
                let error = note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error
                self.notifyFailure(
                    for: item,
                    error: error,
                    fallbackMessage: "Playback interrupted."
                )
            }
        }
    }

    private func notifyFailure(for item: AVPlayerItem, error: Error?, fallbackMessage: String) {
        guard !isStopping, !hasNotifiedFailureForCurrentLoad else { return }
        hasNotifiedFailureForCurrentLoad = true

        let statusCode = item.errorLog()?.events.last?.errorStatusCode
        let nsError = error as NSError?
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

    private func startTelemetryPolling(item: AVPlayerItem) {
        telemetryTask?.cancel()
        telemetryTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, !self.isStopping else { break }
                if let avPlayer = self.player, avPlayer.timeControlStatus == .playing {
                    self.delegate?.engineDidUpdateState(.playing)
                }
                await self.publishTelemetry(for: item)
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private func publishTelemetry(for item: AVPlayerItem) async {
        let size = item.presentationSize
        let width = Int(size.width.rounded())
        let height = Int(size.height.rounded())

        var fps = 0.0
        var videoCodec: String?

        if let videoTracks = try? await item.asset.loadTracks(withMediaType: .video),
           let primaryVideo = videoTracks.first {
            if let nominalFPS = try? await primaryVideo.load(.nominalFrameRate), nominalFPS > 0 {
                fps = Double(nominalFPS)
            }
            if let descriptions = try? await primaryVideo.load(.formatDescriptions),
               let firstDesc = descriptions.first {
                let subType = CMFormatDescriptionGetMediaSubType(firstDesc)
                videoCodec = StreamTelemetry.codecName(from: subType)
            }
        }

        let indicatedBitrate = item.accessLog()?.events.last?.indicatedBitrate ?? 0
        let bitrateKbps = indicatedBitrate > 0 ? Int((indicatedBitrate / 1000).rounded()) : nil

        let telemetry = StreamTelemetry(
            width: width,
            height: height,
            fps: fps,
            videoCodec: videoCodec,
            audioCodec: nil,
            videoBitrateKbps: bitrateKbps,
            engineName: engineType.shortName
        )
        delegate?.engineDidUpdateTelemetry(telemetry)
    }

    private func refreshAudioTracks(item: AVPlayerItem) async {
        guard let group = try? await item.asset.loadMediaSelectionGroup(for: .audible) else {
            delegate?.engineDidUpdateAudioTracks([])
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

    nonisolated func pictureInPictureControllerWillStartPictureInPicture(
        _ pictureInPictureController: AVPictureInPictureController
    ) {
        notifyPiPActive(true)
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
        notifyPiPActive(false)
    }

    nonisolated func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void
    ) {
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                delegate?.engineDidRequestRestoreFromPiP()
            }
            completionHandler(true)
        } else {
            final class CompletionBox: @unchecked Sendable {
                let handler: (Bool) -> Void
                init(_ handler: @escaping (Bool) -> Void) { self.handler = handler }
            }
            let box = CompletionBox(completionHandler)
            Task { @MainActor [weak self] in
                self?.delegate?.engineDidRequestRestoreFromPiP()
                box.handler(true)
            }
        }
    }
}
