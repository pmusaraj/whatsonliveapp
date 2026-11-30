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
    private var isStopping = false

    override init() {
        super.init()
        containerView.backgroundColor = .black
        containerView.playerLayer.videoGravity = .resizeAspect
    }

    func load(_ request: PlaybackRequest) async {
        await stopAndTeardown()
        isStopping = false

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

        player = avPlayer
        containerView.playerLayer.player = avPlayer
        containerView.playerLayer.videoGravity = isAspectFill ? .resizeAspectFill : .resizeAspect

        if AVPictureInPictureController.isPictureInPictureSupported(), request.allowsPiP {
            let pip = AVPictureInPictureController(playerLayer: containerView.playerLayer)
            pip?.delegate = self
            #if !os(tvOS)
            pip?.canStartPictureInPictureAutomaticallyFromInline = true
            pip?.requiresLinearPlayback = true
            #endif
            pipController = pip
        }

        attachObservers(to: avPlayer, item: item)
        avPlayer.play()
        startTelemetryPolling(item: item)
    }

    func play() {
        player?.play()
    }

    func pause() {
        player?.pause()
    }

    func stopAndTeardown() async {
        isStopping = true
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

    private func attachObservers(to avPlayer: AVPlayer, item: AVPlayerItem) {
        statusObservation = item.observe(\.status, options: [.initial, .new]) { [weak self] observedItem, _ in
            Task { @MainActor [weak self] in
                guard let self, !self.isStopping else { return }
                switch observedItem.status {
                case .readyToPlay:
                    await self.refreshAudioTracks(item: observedItem)
                    if avPlayer.timeControlStatus == .playing {
                        self.delegate?.engineDidUpdateState(.playing)
                    }
                case .failed:
                    let message = observedItem.error?.localizedDescription ?? "Stream failed to load."
                    self.delegate?.engineDidFail(message: message, recoverable: true)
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
                    self.delegate?.engineDidUpdateState(.playing)
                case .waitingToPlayAtSpecifiedRate:
                    if observedPlayer.currentItem?.status == .readyToPlay {
                        self.delegate?.engineDidUpdateState(.buffering)
                    } else {
                        self.delegate?.engineDidUpdateState(.connecting)
                    }
                case .paused:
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
                let message = error?.localizedDescription ?? "Playback interrupted."
                self.delegate?.engineDidFail(message: message, recoverable: true)
            }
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

    nonisolated func pictureInPictureControllerWillStartPictureInPicture(
        _ pictureInPictureController: AVPictureInPictureController
    ) {
        Task { @MainActor [weak self] in
            self?.delegate?.engineDidUpdatePiPActive(true)
        }
    }

    nonisolated func pictureInPictureControllerDidStartPictureInPicture(
        _ pictureInPictureController: AVPictureInPictureController
    ) {
        Task { @MainActor [weak self] in
            self?.delegate?.engineDidUpdatePiPActive(true)
        }
    }

    nonisolated func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        failedToStartPictureInPictureWithError error: Error
    ) {
        Task { @MainActor [weak self] in
            self?.delegate?.engineDidUpdatePiPActive(false)
        }
    }

    nonisolated func pictureInPictureControllerDidStopPictureInPicture(
        _ pictureInPictureController: AVPictureInPictureController
    ) {
        Task { @MainActor [weak self] in
            self?.delegate?.engineDidUpdatePiPActive(false)
        }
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
