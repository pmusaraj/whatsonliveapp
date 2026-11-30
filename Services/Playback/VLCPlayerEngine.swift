import CoreMedia
#if os(tvOS)
@preconcurrency import VLCKitSPM
#else
@preconcurrency import MobileVLCKit
#endif
import UIKit

@MainActor
final class VLCPlayerEngine: NSObject, PlaybackEngine, VLCMediaPlayerDelegate {
    let engineType: PlaybackEngineType = .vlc

    private let containerView = LayoutObservingView()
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
        false
    }

    private var mediaPlayer: VLCMediaPlayer?
    private var telemetryTask: Task<Void, Never>?
    private var isStopping = false
    private var hasStartedPlaying = false
    private var autoDeinterlace = true
    private var lastReportedState: PlaybackState = .idle
    private var lastTimeAdvancedAt: ContinuousClock.Instant?

    override init() {
        super.init()
        containerView.backgroundColor = .black
        containerView.clipsToBounds = true
        containerView.onBoundsChange = { [weak self] _ in
            self?.applyAspectMode()
        }
    }

    func load(_ request: PlaybackRequest) async {
        await stopAndTeardown()
        isStopping = false
        hasStartedPlaying = false
        lastReportedState = .idle
        lastTimeAdvancedAt = nil
        autoDeinterlace = request.autoDeinterlace

        AudioSessionConfigurator.activatePlaybackSession()
        reportState(.connecting)

        let trimmedUA = request.userAgent.trimmingCharacters(in: .whitespacesAndNewlines)
        var playerOptions: [String] = []
        if !trimmedUA.isEmpty {
            playerOptions.append("--http-user-agent=\(trimmedUA)")
        }

        let player = playerOptions.isEmpty
            ? VLCMediaPlayer()
            : VLCMediaPlayer(options: playerOptions)

        let media = VLCMedia(url: request.url)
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

        player.delegate = self
        player.drawable = containerView
        player.media = media
        player.audio?.isMuted = isMuted
        #if !os(tvOS)
        applyDeinterlaceSetting(enabled: request.autoDeinterlace, on: player)
        #endif

        mediaPlayer = player
        applyAspectMode()
        player.play()
        startTelemetryPolling(for: player)
    }

    private func applyDeinterlaceSetting(enabled: Bool, on player: VLCMediaPlayer) {
        #if os(tvOS)
        player.setDeinterlaceFilter(enabled ? "yadif2x" : nil)
        #else
        player.setDeinterlace(enabled ? .auto : .off, withFilter: "yadif2x")
        #endif
    }

    func play() {
        mediaPlayer?.play()
    }

    func pause() {
        mediaPlayer?.pause()
    }

    func stopAndTeardown() async {
        isStopping = true
        hasStartedPlaying = false
        lastReportedState = .idle
        lastTimeAdvancedAt = nil
        telemetryTask?.cancel()
        telemetryTask = nil

        if let player = mediaPlayer {
            player.delegate = nil
            player.stop()
            player.drawable = nil
            player.media = nil
            mediaPlayer = nil
        }

        for subview in containerView.subviews {
            subview.removeFromSuperview()
        }

        delegate?.engineDidUpdateAudioTracks([])
        delegate?.engineDidUpdatePiPActive(false)
    }

    func selectAudioTrack(id: String) {
        guard let player = mediaPlayer,
              let trackIndex = Int32(id) else {
            return
        }
        player.currentAudioTrackIndex = trackIndex
        refreshAudioTracks(for: player)
    }

    func setDeinterlace(_ enabled: Bool) {
        autoDeinterlace = enabled
        if let mediaPlayer {
            applyDeinterlaceSetting(enabled: enabled, on: mediaPlayer)
        }
    }

    func togglePictureInPicture() {}

    // MARK: - VLCMediaPlayerDelegate

    nonisolated func mediaPlayerStateChanged(_ aNotification: Notification) {
        Task { @MainActor [weak self] in
            self?.handleStateChange()
        }
    }

    nonisolated func mediaPlayerTimeChanged(_ aNotification: Notification) {
        Task { @MainActor [weak self] in
            self?.handleTimeChanged()
        }
    }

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
        lastTimeAdvancedAt = ContinuousClock.now
        reportState(.playing)
        if !wasPlaying {
            publishTelemetry(for: player)
            refreshAudioTracks(for: player)
        }
    }

    private func handleTimeChanged() {
        guard !isStopping, let player = mediaPlayer, player.state != .paused else { return }
        markPlayingIfNeeded(for: player)
    }

    private func handleStateChange() {
        guard !isStopping, let player = mediaPlayer else { return }

        switch player.state {
        case .opening:
            if !hasStartedPlaying {
                reportState(.connecting)
            }
        case .buffering:
            if hasActiveVideoPlayback(player) {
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
        case .playing:
            markPlayingIfNeeded(for: player)
        case .paused:
            reportState(.paused)
        case .esAdded:
            if hasActiveVideoPlayback(player) {
                markPlayingIfNeeded(for: player)
            }
            publishTelemetry(for: player)
            refreshAudioTracks(for: player)
        case .error:
            delegate?.engineDidFail(message: "Stream failed to play.", recoverable: true)
        case .ended, .stopped:
            if hasStartedPlaying {
                delegate?.engineDidFail(message: "Stream disconnected.", recoverable: true)
            }
        @unknown default:
            break
        }
    }

    // MARK: - Aspect, Telemetry & Tracks

    private func applyAspectMode() {
        guard let player = mediaPlayer else { return }
        if isAspectFill {
            let bounds = containerView.bounds
            if bounds.width > 0, bounds.height > 0 {
                let ratio = "\(Int(bounds.width.rounded())):\(Int(bounds.height.rounded()))"
                setCropGeometry(ratio, on: player)
            } else {
                setCropGeometry("16:9", on: player)
            }
        } else {
            player.videoCropGeometry = nil
            player.scaleFactor = 0
        }
    }

    private func setCropGeometry(_ geometry: String, on player: VLCMediaPlayer) {
        guard let cString = strdup(geometry) else { return }
        defer { free(cString) }
        player.videoCropGeometry = cString
    }

    private func startTelemetryPolling(for player: VLCMediaPlayer) {
        telemetryTask?.cancel()
        telemetryTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, !self.isStopping, self.mediaPlayer === player else { break }
                if !self.hasStartedPlaying, self.hasActiveVideoPlayback(player) {
                    self.markPlayingIfNeeded(for: player)
                }
                self.publishTelemetry(for: player)
                self.refreshAudioTracks(for: player)
                if self.isAspectFill {
                    self.applyAspectMode()
                }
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

        if let tracksInfo = player.media?.tracksInformation as? [[String: Any]] {
            for track in tracksInfo {
                let type = track[VLCMediaTracksInformationType] as? String
                guard type == VLCMediaTracksInformationTypeVideo else { continue }

                if width == 0, let w = track[VLCMediaTracksInformationVideoWidth] as? NSNumber {
                    width = w.intValue
                }
                if height == 0, let h = track[VLCMediaTracksInformationVideoHeight] as? NSNumber {
                    height = h.intValue
                }
                if let num = track[VLCMediaTracksInformationFrameRate] as? NSNumber,
                   let den = track[VLCMediaTracksInformationFrameRateDenominator] as? NSNumber,
                   den.doubleValue > 0 {
                    fps = num.doubleValue / den.doubleValue
                }
                if let codecNum = track[VLCMediaTracksInformationCodec] as? NSNumber {
                    let fourCC = FourCharCode(codecNum.uint32Value)
                    let vlcCodec = VLCMedia.codecName(forFourCC: codecNum.uint32Value, trackType: VLCMediaTracksInformationTypeVideo)
                    if !vlcCodec.isEmpty {
                        videoCodec = normalizedCodecLabel(vlcCodec)
                    } else {
                        videoCodec = StreamTelemetry.codecName(from: fourCC)
                    }
                }
                if let bitrate = track[VLCMediaTracksInformationBitrate] as? NSNumber, bitrate.intValue > 0 {
                    bitrateKbps = bitrate.intValue / 1000
                }
                break
            }
        }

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
        guard let indexes = player.audioTrackIndexes as? [NSNumber],
              let names = player.audioTrackNames as? [String],
              indexes.count == names.count else {
            delegate?.engineDidUpdateAudioTracks([])
            return
        }

        let currentIndex = player.currentAudioTrackIndex
        var options: [AudioTrackOption] = []

        for (indexNum, name) in zip(indexes, names) {
            let trackID = indexNum.int32Value
            guard trackID >= 0 else { continue }
            options.append(
                AudioTrackOption(
                    id: String(trackID),
                    displayName: name,
                    languageCode: nil,
                    isSelected: trackID == currentIndex
                )
            )
        }

        delegate?.engineDidUpdateAudioTracks(options)
    }
}
