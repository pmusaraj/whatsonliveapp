import AVFoundation
import Foundation
import MediaPlayer
import Observation

@Observable
@MainActor
final class RadioPlaybackController {
    private(set) var activeStation: MatchedRadioStation?
    private(set) var activeContextTitle: String?
    private(set) var activeCompetition: String?
    private(set) var activeQueue: [MatchedRadioStation] = []
    private(set) var playbackState: PlaybackState = .idle
    private(set) var errorMessage: String?

    @ObservationIgnored var onWillStartPlayback: (@MainActor () -> Void)?
    @ObservationIgnored var onStateChanged: (@MainActor () -> Void)?

    private var player: AVPlayer?
    private var statusObservation: NSKeyValueObservation?
    private var timeControlObservation: NSKeyValueObservation?
    private var failureObserverTask: Task<Void, Never>?
    private var artworkLoadTask: Task<Void, Never>?
    private var activeArtwork: MPMediaItemArtwork?
    private let audioSessionObserver = AudioSessionObserver()
    private var loadGeneration: UInt64 = 0
    private var isPausedByUser = false
    private var shouldResumeAfterAudioInterruption = false
    private var isStopping = false
    private var remoteCommandsConfigured = false
    private var remoteCommandTargets: [(MPRemoteCommand, Any)] = []

    func play(
        station: MatchedRadioStation,
        contextTitle: String? = nil,
        competition: String? = nil,
        queue: [MatchedRadioStation] = []
    ) {
        onWillStartPlayback?()

        guard let streamURL = station.resolvedStreamURL else {
            errorMessage = "Could not build stream URL for \(station.station.name)."
            playbackState = .failed(errorMessage ?? "Invalid stream URL")
            onStateChanged?()
            return
        }

        teardownPlayerOnly()
        loadGeneration &+= 1
        let generation = loadGeneration
        isStopping = false
        isPausedByUser = false
        shouldResumeAfterAudioInterruption = false

        activeStation = station
        activeContextTitle = contextTitle
        activeCompetition = competition
        activeQueue = queue.isEmpty ? [station] : queue
        activeArtwork = NowPlayingArtworkBuilder.defaultRadioArtwork()
        errorMessage = nil
        playbackState = .connecting

        AudioSessionConfigurator.activateRadioPlaybackSession()

        var assetOptions: [String: Any] = [:]
        let userAgent = station.server.resolvedUserAgent(for: station.channel)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !userAgent.isEmpty {
            assetOptions[AVURLAssetHTTPUserAgentKey] = userAgent
        }

        let asset = AVURLAsset(url: streamURL, options: assetOptions)
        let item = AVPlayerItem(asset: asset)
        item.preferredForwardBufferDuration = 2.0
        if !station.isAudioOnlyStream {
            item.preferredPeakBitRate = 350_000
        }

        let avPlayer = AVPlayer(playerItem: item)
        avPlayer.automaticallyWaitsToMinimizeStalling = true
        avPlayer.audiovisualBackgroundPlaybackPolicy = .continuesIfPossible
        player = avPlayer

        attachObservers(to: avPlayer, item: item, generation: generation)
        audioSessionObserver.start { [weak self] event in
            self?.handleAudioSessionEvent(event)
        }
        configureRemoteCommandsIfNeeded()
        updateRemoteTrackAvailability()
        updateNowPlayingInfo(isPlaying: false)
        loadStationArtworkIfAvailable(for: station, generation: generation)

        avPlayer.play()
        onStateChanged?()
    }

    func play() {
        guard let player else {
            if let activeStation {
                play(
                    station: activeStation,
                    contextTitle: activeContextTitle,
                    competition: activeCompetition,
                    queue: activeQueue
                )
            }
            return
        }
        isPausedByUser = false
        shouldResumeAfterAudioInterruption = false
        AudioSessionConfigurator.activateRadioPlaybackSession()
        player.play()
        updateNowPlayingInfo(isPlaying: true)
        onStateChanged?()
    }

    func pause() {
        isPausedByUser = true
        shouldResumeAfterAudioInterruption = false
        player?.pause()
        playbackState = .paused
        updateNowPlayingInfo(isPlaying: false)
        onStateChanged?()
    }

    func togglePlayPause() {
        switch playbackState {
        case .playing, .connecting, .buffering:
            pause()
        case .paused, .idle, .failed:
            play()
        case .reconnecting:
            pause()
        }
    }

    func playNextInQueue() {
        guard activeQueue.count > 1,
              let activeStation,
              let currentIndex = activeQueue.firstIndex(where: { $0.id == activeStation.id }) else {
            return
        }
        let nextIndex = (currentIndex + 1) % activeQueue.count
        play(
            station: activeQueue[nextIndex],
            contextTitle: activeContextTitle,
            competition: activeCompetition,
            queue: activeQueue
        )
    }

    func playPreviousInQueue() {
        guard activeQueue.count > 1,
              let activeStation,
              let currentIndex = activeQueue.firstIndex(where: { $0.id == activeStation.id }) else {
            return
        }
        let prevIndex = (currentIndex - 1 + activeQueue.count) % activeQueue.count
        play(
            station: activeQueue[prevIndex],
            contextTitle: activeContextTitle,
            competition: activeCompetition,
            queue: activeQueue
        )
    }

    func stop(deactivateAudioSession: Bool = true) {
        let wasActive = activeStation != nil || player != nil
        isStopping = true
        teardownPlayerOnly()
        activeStation = nil
        activeContextTitle = nil
        activeCompetition = nil
        activeQueue = []
        activeArtwork = nil
        errorMessage = nil
        playbackState = .idle
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        teardownRemoteCommands()
        if deactivateAudioSession && wasActive {
            AudioSessionConfigurator.deactivatePlaybackSession()
        }
        onStateChanged?()
    }

    static func buildNowPlayingInfo(
        station: MatchedRadioStation,
        contextTitle: String?,
        competition: String?,
        isPlaying: Bool,
        artwork: MPMediaItemArtwork? = nil
    ) -> [String: Any] {
        let trimmedContext = contextTitle?.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedContext = trimmedContext.flatMap { $0.isEmpty ? nil : $0 }
        let trimmedCompetition = competition?.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedCompetition = trimmedCompetition.flatMap { $0.isEmpty ? nil : $0 }

        let title: String
        let artist: String
        let album: String
        if let resolvedContext {
            title = resolvedContext
            artist = "\(station.station.name) · \(station.station.language.shortLabel)"
            album = resolvedCompetition ?? station.station.showName
        } else {
            title = station.station.name
            if !station.station.showName.isEmpty && station.station.showName != station.station.name {
                artist = "\(station.station.showName) · \(station.station.language.shortLabel)"
            } else {
                artist = "\(station.station.language.displayName) · \(station.station.country)"
            }
            album = resolvedCompetition ?? "Sports Radio"
        }

        return [
            MPMediaItemPropertyTitle: title,
            MPMediaItemPropertyArtist: artist,
            MPMediaItemPropertyAlbumTitle: album,
            MPMediaItemPropertyArtwork: artwork ?? NowPlayingArtworkBuilder.defaultRadioArtwork(),
            MPNowPlayingInfoPropertyIsLiveStream: true,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: 1.0
        ]
    }

    private func teardownPlayerOnly() {
        loadGeneration &+= 1
        artworkLoadTask?.cancel()
        artworkLoadTask = nil
        audioSessionObserver.stop()
        failureObserverTask?.cancel()
        failureObserverTask = nil
        statusObservation?.invalidate()
        statusObservation = nil
        timeControlObservation?.invalidate()
        timeControlObservation = nil
        player?.pause()
        player?.replaceCurrentItem(with: nil)
        player = nil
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
                    if avPlayer.timeControlStatus == .playing {
                        self.playbackState = .playing
                        self.updateNowPlayingInfo(isPlaying: true)
                        self.onStateChanged?()
                    }
                case .failed:
                    self.handlePlaybackFailure(for: observedItem, error: observedItem.error)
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
                      self.player === observedPlayer,
                      self.player?.currentItem === item else { return }
                switch observedPlayer.timeControlStatus {
                case .playing:
                    self.errorMessage = nil
                    self.playbackState = .playing
                    self.updateNowPlayingInfo(isPlaying: true)
                    self.onStateChanged?()
                case .waitingToPlayAtSpecifiedRate:
                    self.playbackState = observedPlayer.currentItem?.status == .readyToPlay ? .buffering : .connecting
                    self.onStateChanged?()
                case .paused:
                    if observedPlayer.currentItem?.status == .readyToPlay {
                        self.playbackState = .paused
                        self.updateNowPlayingInfo(isPlaying: false)
                        self.onStateChanged?()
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
                      self.player === avPlayer,
                      self.player?.currentItem === item else { break }
                let error = note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error
                self.handlePlaybackFailure(for: item, error: error)
            }
        }
    }

    private func handlePlaybackFailure(for item: AVPlayerItem, error: Error?) {
        guard !isStopping, player?.currentItem === item else { return }
        let statusCode = item.errorLog()?.events.last?.errorStatusCode
        let nsError = error as NSError?
        teardownPlayerOnly()
        if statusCode == 403 || statusCode == 451 || nsError?.code == -12660 {
            errorMessage = "This radio stream appears to be geo-blocked in your region."
        } else if statusCode == 404 || statusCode == 410 || nsError?.code == -12938 || nsError?.code == -12661 {
            errorMessage = "Radio stream is offline or unavailable."
        } else {
            errorMessage = error?.localizedDescription ?? "Radio stream failed to load."
        }
        playbackState = .failed(errorMessage ?? "Playback failed")
        updateNowPlayingInfo(isPlaying: false)
        onStateChanged?()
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
                AudioSessionConfigurator.activateRadioPlaybackSession()
                avPlayer.play()
                updateNowPlayingInfo(isPlaying: true)
            } else {
                isPausedByUser = true
                if avPlayer.timeControlStatus == .paused {
                    playbackState = .paused
                    updateNowPlayingInfo(isPlaying: false)
                    onStateChanged?()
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
                AudioSessionConfigurator.activateRadioPlaybackSession()
                avPlayer.play()
            }
        case .mediaServicesWereReset:
            guard !isStopping else { return }
            _ = AudioSessionConfigurator.activateRadioPlaybackSession(force: true)
            if !isPausedByUser, let station = activeStation {
                play(
                    station: station,
                    contextTitle: activeContextTitle,
                    competition: activeCompetition,
                    queue: activeQueue
                )
            }
        }
    }

    private func updateNowPlayingInfo(isPlaying: Bool) {
        guard let activeStation else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = Self.buildNowPlayingInfo(
            station: activeStation,
            contextTitle: activeContextTitle,
            competition: activeCompetition,
            isPlaying: isPlaying,
            artwork: activeArtwork
        )
    }

    private func loadStationArtworkIfAvailable(for station: MatchedRadioStation, generation: UInt64) {
        artworkLoadTask?.cancel()
        artworkLoadTask = nil

        let trimmed = station.channel.iconURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let url = URL(string: trimmed) else {
            return
        }

        artworkLoadTask = Task { [weak self] in
            guard let logo = await ChannelLogoCache.shared.loadImage(for: url, maxPixelSize: 600),
                  !Task.isCancelled,
                  let self,
                  self.loadGeneration == generation,
                  !self.isStopping else {
                return
            }
            self.activeArtwork = NowPlayingArtworkBuilder.artwork(fromLogo: logo)
            self.updateNowPlayingInfo(isPlaying: self.playbackState == .playing)
        }
    }

    private func configureRemoteCommandsIfNeeded() {
        guard !remoteCommandsConfigured else { return }
        remoteCommandsConfigured = true
        let center = MPRemoteCommandCenter.shared()

        center.playCommand.isEnabled = true
        let playTarget = center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.play()
            }
            return .success
        }

        center.pauseCommand.isEnabled = true
        let pauseTarget = center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.pause()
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

        let nextTarget = center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.playNextInQueue()
            }
            return .success
        }

        let prevTarget = center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.playPreviousInQueue()
            }
            return .success
        }

        center.skipForwardCommand.isEnabled = false
        center.skipBackwardCommand.isEnabled = false
        center.seekForwardCommand.isEnabled = false
        center.seekBackwardCommand.isEnabled = false
        center.changePlaybackPositionCommand.isEnabled = false

        remoteCommandTargets = [
            (center.playCommand, playTarget),
            (center.pauseCommand, pauseTarget),
            (center.togglePlayPauseCommand, toggleTarget),
            (center.nextTrackCommand, nextTarget),
            (center.previousTrackCommand, prevTarget)
        ]
    }

    private func updateRemoteTrackAvailability() {
        let center = MPRemoteCommandCenter.shared()
        let hasMultiple = activeQueue.count > 1
        center.nextTrackCommand.isEnabled = hasMultiple
        center.previousTrackCommand.isEnabled = hasMultiple
    }

    private func teardownRemoteCommands() {
        guard remoteCommandsConfigured else { return }
        for (command, target) in remoteCommandTargets {
            command.removeTarget(target)
        }
        remoteCommandTargets.removeAll()
        remoteCommandsConfigured = false
    }
}
