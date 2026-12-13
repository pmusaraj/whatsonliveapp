import AVFoundation
import Foundation
import Testing
import UIKit
@testable import WhatsOnLive

@Suite("FullscreenTransitions")
@MainActor
struct FullscreenTransitionTests {
    private func makeServer(id: UUID = UUID()) -> ServerSummary {
        ServerSummary(
            id: id,
            name: "Main IPTV",
            colorToken: .blue,
            preferredFormat: .m3u8,
            baseURL: "http://panel.example.com:8080",
            username: "u1",
            password: "p1",
            userAgent: ""
        )
    }

    private func makeMatchedChannel(serverID: UUID, streamID: Int, name: String) -> MatchedChannel {
        let snapshot = LiveChannelSnapshot(
            id: "\(serverID.uuidString):\(streamID)",
            serverID: serverID,
            streamID: streamID,
            name: name,
            normalizedName: name,
            canonicalNetworkID: nil,
            region: .uk,
            resolutionTier: .fhd,
            fpsHint: 50,
            isRaw: false,
            isBackup: false,
            isEventChannel: false,
            categoryID: "1",
            categoryName: "Sports",
            epgChannelID: "",
            iconURL: "",
            isFavorite: false
        )
        return MatchedChannel(
            id: "match:\(streamID)",
            channel: snapshot,
            serverName: "Main IPTV",
            serverColorToken: .blue,
            preferredFormat: .m3u8,
            matchTier: .networkMatch,
            matchReason: "UK broadcast",
            score: 80
        )
    }

    @Test("Fullscreen enter and exit preserves active playback session and notifies surface transition")
    func fullscreenEnterAndExitPreservesPlaybackSession() async {
        let mock = MockPlaybackEngine(engineType: .avPlayer)
        let store = PlayerStore(
            initialEngineType: .avPlayer,
            sameServerTeardownDelay: .zero,
            reconnectDelays: [],
            engineFactory: { _ in mock }
        )

        let server = makeServer()
        let channel = makeMatchedChannel(serverID: server.id, streamID: 101, name: "Sky Sports Main")

        store.registerVideoSurfaceVisible()
        store.zap(to: channel, server: server, engineType: .avPlayer, autoDeinterlace: true, allowsPiP: true)
        await waitUntil { store.playbackState == .playing }

        #expect(store.hasActiveSession(forChannelID: channel.channel.id))

        store.beginFullscreenEnter()
        #expect(store.isFullscreen)
        #expect(store.isTransitioningFullscreen)
        #expect(!store.isExitingFullscreen)
        #expect(mock.prepareTransitionCount == 1)

        store.completeFullscreenEnter()
        #expect(store.isFullscreen)
        #expect(!store.isTransitioningFullscreen)

        store.beginFullscreenExit()
        #expect(store.isFullscreen)
        #expect(store.isTransitioningFullscreen)
        #expect(store.isExitingFullscreen)
        #expect(mock.prepareTransitionCount == 2)

        store.completeFullscreenExit()
        #expect(!store.isFullscreen)
        #expect(!store.isTransitioningFullscreen)
        #expect(!store.isExitingFullscreen)
        #expect(mock.prepareTransitionCount == 3)

        store.handleRenderSurfaceAttached()
        #expect(mock.surfaceAttachedCount == 1)
        #expect(store.playbackState == .playing)
        #expect(store.hasActiveSession(forChannelID: channel.channel.id))
        #expect(mock.loadedRequests.count == 1)
    }

    @Test("hasActiveSession checks channel ID and stop clears all fullscreen transition flags")
    func activeSessionAndStopResetTransitionState() async {
        let mock = MockPlaybackEngine(engineType: .vlc)
        let store = PlayerStore(
            initialEngineType: .vlc,
            sameServerTeardownDelay: .zero,
            reconnectDelays: [],
            engineFactory: { _ in mock }
        )

        let server = makeServer()
        let channel = makeMatchedChannel(serverID: server.id, streamID: 202, name: "TNT Sports 1")

        #expect(!store.hasActiveSession(forChannelID: channel.channel.id))

        store.zap(to: channel, server: server, engineType: .vlc, autoDeinterlace: true, allowsPiP: false)
        await waitUntil { store.playbackState == .playing }

        #expect(store.hasActiveSession(forChannelID: channel.channel.id))
        #expect(!store.hasActiveSession(forChannelID: "other-channel"))

        store.beginFullscreenEnter()
        store.beginFullscreenExit()
        #expect(store.isFullscreen)
        #expect(store.isTransitioningFullscreen)
        #expect(store.isExitingFullscreen)

        store.stop()
        #expect(!store.isFullscreen)
        #expect(!store.isTransitioningFullscreen)
        #expect(!store.isExitingFullscreen)
        #expect(!store.hasActiveSession(forChannelID: channel.channel.id))
        #expect(store.playbackState == .idle)
    }

    @Test("PiP deactivation during fullscreen exit does not stop playback even when surface count hits zero")
    func pipStopDuringFullscreenTransitionDoesNotStopPlayback() async {
        let mock = MockPlaybackEngine(engineType: .avPlayer)
        let store = PlayerStore(
            initialEngineType: .avPlayer,
            sameServerTeardownDelay: .zero,
            reconnectDelays: [],
            engineFactory: { _ in mock }
        )

        let server = makeServer()
        let channel = makeMatchedChannel(serverID: server.id, streamID: 303, name: "beIN Sports 1")

        store.registerVideoSurfaceVisible()
        store.zap(to: channel, server: server, engineType: .avPlayer, autoDeinterlace: true, allowsPiP: true)
        await waitUntil { store.playbackState == .playing }

        store.beginFullscreenEnter()
        store.engineDidUpdatePiPActive(true)
        store.beginFullscreenExit()
        store.unregisterVideoSurfaceVisible()

        store.engineDidUpdatePiPActive(false)
        #expect(!store.isPiPActive)
        #expect(store.activeChannel?.channel.id == channel.channel.id)
        #expect(store.playbackState == .playing)

        store.completeFullscreenExit()
        store.engineDidUpdatePiPActive(true)
        store.engineDidUpdatePiPActive(false)
        #expect(store.activeChannel == nil)
        #expect(store.playbackState == .idle)
    }

    @Test("PiP restore keeps playback alive when surface count is zero and reattaches surface")
    func pipRestoreKeepsPlaybackAliveAndReattachesSurface() async {
        let mock = MockPlaybackEngine(engineType: .avPlayer)
        let store = PlayerStore(
            initialEngineType: .avPlayer,
            sameServerTeardownDelay: .zero,
            reconnectDelays: [],
            engineFactory: { _ in mock }
        )

        let server = makeServer()
        let channel = makeMatchedChannel(serverID: server.id, streamID: 404, name: "Canal+ Foot")

        store.zap(to: channel, server: server, engineType: .avPlayer, autoDeinterlace: true, allowsPiP: true)
        await waitUntil { store.playbackState == .playing }

        store.engineDidUpdatePiPActive(true)
        store.engineDidRequestRestoreFromPiP()
        #expect(mock.prepareTransitionCount == 1)

        store.engineDidUpdatePiPActive(false)
        #expect(store.activeChannel?.channel.id == channel.channel.id)
        #expect(store.playbackState == .playing)
        #expect(mock.surfaceAttachedCount == 1)
    }

    @Test("VideoRenderHostView hands off renderView cleanly and reclaims it on window attach")
    func videoRenderHostViewHandoffAndWindowReclaim() throws {
        let renderView = UIView()
        let fullscreenHost = VideoRenderHostView(frame: CGRect(x: 0, y: 0, width: 844, height: 390))
        let inlineHost = VideoRenderHostView(frame: CGRect(x: 0, y: 0, width: 390, height: 220))
        let otherHost = VideoRenderHostView(frame: CGRect(x: 0, y: 0, width: 390, height: 220))

        var inlineAttachCount = 0
        inlineHost.onAttachedToWindow = {
            inlineAttachCount += 1
        }

        fullscreenHost.attach(renderView)
        #expect(renderView.superview === fullscreenHost)

        inlineHost.attach(renderView)
        #expect(renderView.superview === inlineHost)

        // Dismantling the old fullscreen host must not remove renderView from inlineHost.
        fullscreenHost.detachHost()
        #expect(renderView.superview === inlineHost)
        #expect(fullscreenHost.targetRenderView == nil)

        // Simulate renderView momentarily pulled into another host while inlineHost is off-window.
        otherHost.attach(renderView)
        #expect(renderView.superview === otherHost)
        #expect(inlineAttachCount == 0)

        // Moving inlineHost into a live UIWindow reclaims renderView and notifies onAttachedToWindow.
        let scene = try #require(
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        )
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        window.addSubview(inlineHost)
        #expect(renderView.superview === inlineHost)
        #expect(inlineAttachCount == 1)

        inlineHost.removeFromSuperview()
    }

    @Test("FullscreenPresentationController tracks enter, exit, fast-cancel, and PiP disappear guards")
    func fullscreenPresentationControllerLifecycle() async {
        let mock = MockPlaybackEngine(engineType: .avPlayer)
        let store = PlayerStore(
            initialEngineType: .avPlayer,
            sameServerTeardownDelay: .zero,
            reconnectDelays: [],
            engineFactory: { _ in mock }
        )

        let server = makeServer()
        let channel = makeMatchedChannel(serverID: server.id, streamID: 505, name: "ESPN 1")
        store.zap(to: channel, server: server, engineType: .avPlayer, autoDeinterlace: true, allowsPiP: true)
        await waitUntil { store.playbackState == .playing }

        let controller = FullscreenPresentationController()
        #expect(controller.shouldStopPlaybackOnDisappear(playerStore: store))

        controller.enterFullscreen(playerStore: store, isManual: true)
        #expect(controller.isFullscreenPresented)
        #expect(store.isFullscreen)
        #expect(store.isTransitioningFullscreen)
        #expect(!controller.shouldStopPlaybackOnDisappear(playerStore: store))

        controller.handleFullscreenPresented(playerStore: store)
        #expect(controller.isFullscreenCoverActive)
        #expect(!store.isTransitioningFullscreen)
        #expect(!controller.shouldStopPlaybackOnDisappear(playerStore: store))

        controller.exitFullscreen(playerStore: store, isManual: true)
        #expect(!controller.isFullscreenPresented)
        #expect(store.isFullscreen)
        #expect(store.isTransitioningFullscreen)
        #expect(store.isExitingFullscreen)
        #expect(!controller.shouldStopPlaybackOnDisappear(playerStore: store))

        controller.handleFullscreenDismiss(playerStore: store)
        #expect(!controller.isFullscreenCoverActive)
        #expect(!controller.isFullscreenPresented)
        #expect(!store.isFullscreen)
        #expect(!store.isTransitioningFullscreen)
        #expect(!store.isExitingFullscreen)
        #expect(controller.shouldStopPlaybackOnDisappear(playerStore: store))

        // Fast cancel before cover presentation should clean up state immediately.
        controller.enterFullscreen(playerStore: store, isManual: true)
        #expect(!controller.isFullscreenCoverActive)
        controller.exitFullscreen(playerStore: store, isManual: true)
        #expect(!controller.isFullscreenPresented)
        #expect(!store.isFullscreen)
        #expect(!store.isTransitioningFullscreen)

        // Active PiP keeps playback alive on disappear.
        store.engineDidUpdatePiPActive(true)
        #expect(!controller.shouldStopPlaybackOnDisappear(playerStore: store))
    }

    @Test("Navigating away from owning watch screen transitions playback to PiP while non-owning disappear preserves existing PiP")
    func handleHostDisappearTransitionsOwningToPiPAndIgnoresNonOwning() async {
        let mock = MockPlaybackEngine(engineType: .vlc)
        let store = PlayerStore(
            initialEngineType: .vlc,
            sameServerTeardownDelay: .zero,
            reconnectDelays: [],
            pipStartupTimeout: .seconds(5),
            engineFactory: { _ in mock }
        )

        let server = makeServer()
        let channel = makeMatchedChannel(serverID: server.id, streamID: 506, name: "DAZN 1")
        let owningEvent = SportsEvent(
            id: "evt-owning",
            title: "Team A vs Team B",
            subtitle: nil,
            description: nil,
            sportType: "Football",
            competition: "LaLiga",
            startAt: .now,
            endAt: .now.addingTimeInterval(3600),
            broadcasts: []
        )

        store.zap(
            to: channel,
            server: server,
            engineType: .vlc,
            autoDeinterlace: true,
            allowsPiP: true,
            restoreDestination: .event(owningEvent)
        )
        await waitUntil { store.playbackState == .playing }

        let owningController = FullscreenPresentationController()
        owningController.handleHostDisappear(playerStore: store, ownsActivePlayback: true)

        #expect(mock.events.filter { $0 == "startPiP" }.count == 1)
        #expect(store.isStartingPiP)
        #expect(store.playbackState == .playing)
        #expect(!owningController.shouldStopPlaybackOnDisappear(playerStore: store))

        // Non-owning screen disappearing must not disturb or re-trigger PiP.
        let secondaryController = FullscreenPresentationController()
        secondaryController.handleHostDisappear(playerStore: store, ownsActivePlayback: false)
        #expect(mock.events.filter { $0 == "startPiP" }.count == 1)
        #expect(store.playbackState == .playing)
    }

    @Test("PiP restore sets pending destination only when detached and preserves destination on retry")
    func pipRestoreSetsAndConsumesDestination() async {
        let mock = MockPlaybackEngine(engineType: .avPlayer)
        let store = PlayerStore(
            initialEngineType: .avPlayer,
            sameServerTeardownDelay: .zero,
            reconnectDelays: [],
            engineFactory: { _ in mock }
        )

        let server = makeServer()
        let channel = makeMatchedChannel(serverID: server.id, streamID: 606, name: "NBC Sports")
        let event = SportsEvent(
            id: "evt-606",
            title: "Arsenal vs Chelsea",
            subtitle: nil,
            description: nil,
            sportType: "Football",
            competition: "Premier League",
            startAt: Date.now,
            endAt: Date.now.addingTimeInterval(3600),
            broadcasts: []
        )

        // When a video surface is visible, restoring PiP does not queue navigation.
        store.registerVideoSurfaceVisible()
        store.zap(
            to: channel,
            server: server,
            engineType: .avPlayer,
            autoDeinterlace: true,
            allowsPiP: true,
            restoreDestination: .event(event)
        )
        await waitUntil { store.playbackState == .playing }
        store.engineDidUpdatePiPActive(true)
        store.engineDidRequestRestoreFromPiP()
        #expect(store.pendingPiPRestore == nil)

        // When detached (visibleVideoSurfaceCount == 0), restoring PiP queues the destination once.
        store.unregisterVideoSurfaceVisible()
        store.engineDidRequestRestoreFromPiP()
        #expect(store.pendingPiPRestore == .event(event))
        #expect(store.consumePendingPiPRestore() == .event(event))
        #expect(store.pendingPiPRestore == nil)

        // Channel destination survives retry and is cleared on stop().
        store.zap(
            to: channel,
            server: server,
            engineType: .avPlayer,
            autoDeinterlace: true,
            allowsPiP: true,
            restoreDestination: .channel(channelID: channel.channel.id)
        )
        await waitUntil { store.playbackState == .playing }
        store.retryCurrentChannel(
            serversByID: [server.id: server],
            engineType: .avPlayer,
            autoDeinterlace: true,
            allowsPiP: true
        )
        await waitUntil { mock.loadedRequests.count == 2 }
        #expect(store.restoreDestination == .channel(channelID: channel.channel.id))

        store.engineDidUpdatePiPActive(true)
        store.engineDidRequestRestoreFromPiP()
        #expect(store.pendingPiPRestore == .channel(channelID: channel.channel.id))

        store.stop()
        #expect(store.restoreDestination == nil)
        #expect(store.pendingPiPRestore == nil)
    }

    @Test("AudioSessionEvent parses interruptions/route changes and AudioSessionObserver delivers until stopped")
    func audioSessionEventAndObserverDelivery() async {
        let began = AudioSessionEvent.fromInterruption(userInfo: [
            AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.began.rawValue
        ])
        #expect(began == .interruptionBegan)

        let endedResume = AudioSessionEvent.fromInterruption(userInfo: [
            AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.ended.rawValue,
            AVAudioSessionInterruptionOptionKey: AVAudioSession.InterruptionOptions.shouldResume.rawValue
        ])
        #expect(endedResume == .interruptionEnded(shouldResume: true))

        let endedNoResume = AudioSessionEvent.fromInterruption(userInfo: [
            AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.ended.rawValue
        ])
        #expect(endedNoResume == .interruptionEnded(shouldResume: false))

        let unavailable = AudioSessionEvent.fromRouteChange(userInfo: [
            AVAudioSessionRouteChangeReasonKey: AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue
        ])
        #expect(unavailable == .oldDeviceUnavailable)

        let newDevice = AudioSessionEvent.fromRouteChange(userInfo: [
            AVAudioSessionRouteChangeReasonKey: AVAudioSession.RouteChangeReason.newDeviceAvailable.rawValue
        ])
        #expect(newDevice == .routeChanged)

        let center = NotificationCenter()
        let observer = AudioSessionObserver(notificationCenter: center)
        var received: [AudioSessionEvent] = []
        observer.start { event in
            received.append(event)
        }

        center.post(
            name: AVAudioSession.interruptionNotification,
            object: nil,
            userInfo: [AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.began.rawValue]
        )
        center.post(
            name: AVAudioSession.interruptionNotification,
            object: nil,
            userInfo: [
                AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.ended.rawValue,
                AVAudioSessionInterruptionOptionKey: AVAudioSession.InterruptionOptions.shouldResume.rawValue
            ]
        )
        center.post(
            name: AVAudioSession.routeChangeNotification,
            object: nil,
            userInfo: [AVAudioSessionRouteChangeReasonKey: AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue]
        )
        center.post(
            name: AVAudioSession.routeChangeNotification,
            object: nil,
            userInfo: [AVAudioSessionRouteChangeReasonKey: AVAudioSession.RouteChangeReason.routeConfigurationChange.rawValue]
        )

        await waitUntil { received.count == 4 }
        #expect(received == [
            .interruptionBegan,
            .interruptionEnded(shouldResume: true),
            .oldDeviceUnavailable,
            .routeChanged
        ])

        observer.stop()
        center.post(
            name: AVAudioSession.interruptionNotification,
            object: nil,
            userInfo: [AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.began.rawValue]
        )
        try? await Task.sleep(for: .milliseconds(20))
        #expect(received.count == 4)
    }

    @Test("SportsGridStore hides synthetic PPV events and PPV filter pills")
    func sportsGridStoreHidesPPVFeature() async {
        let server = makeServer()
        let norm = ChannelNormalizer.normalize(
            name: "US | PPV 01: UFC 315 - Adesanya vs Pereira FHD",
            categoryName: "PPV Events"
        )
        let ppvChannel = LiveChannelSnapshot(
            id: "\(server.id.uuidString):901",
            serverID: server.id,
            streamID: 901,
            name: "US | PPV 01: UFC 315 - Adesanya vs Pereira FHD",
            normalizedName: norm.cleanedName,
            canonicalNetworkID: norm.canonicalNetworkID,
            region: norm.region,
            resolutionTier: norm.resolutionTier,
            fpsHint: norm.fpsHint,
            isRaw: norm.isRaw,
            isBackup: norm.isBackup,
            isEventChannel: true,
            categoryID: "ppv",
            categoryName: "PPV Events",
            epgChannelID: "",
            iconURL: "",
            isFavorite: false
        )

        let gridStore = SportsGridStore()
        await gridStore.rematchChannels(
            channels: [ppvChannel],
            serversByID: [server.id: server],
            preferredRegions: [.us]
        )
        #expect(gridStore.events.isEmpty)

        let now = Date.now
        gridStore.events = [
            SportsEvent(
                id: "boxing-1",
                title: "Main Event Boxing",
                subtitle: nil,
                description: nil,
                sportType: "Boxing",
                competition: "WBC",
                startAt: now.addingTimeInterval(-300),
                endAt: now.addingTimeInterval(3600),
                broadcasts: [],
                isPPV: true
            ),
            SportsEvent(
                id: "ppv-only",
                title: "Unnamed PPV",
                subtitle: nil,
                description: nil,
                sportType: "PPV",
                competition: "PPV",
                startAt: now.addingTimeInterval(-300),
                endAt: now.addingTimeInterval(3600),
                broadcasts: [],
                isPPV: true
            )
        ]

        let counts = gridStore.sportFilterCounts(at: now, watchableOnly: false)
        #expect(counts.map(\.sport) == ["Boxing"])
        #expect(!counts.contains(where: { $0.sport == "PPV" }))
    }

    @Test("PlayerStore detects audio-only playback across radio, URL, and telemetry signals and blocks fullscreen")
    func audioOnlyDetectionAndFullscreenBlock() async {
        let mock = MockPlaybackEngine(engineType: .avPlayer)
        let store = PlayerStore(
            initialEngineType: .avPlayer,
            sameServerTeardownDelay: .zero,
            reconnectDelays: [],
            engineFactory: { _ in mock }
        )
        let server = makeServer()
        let controller = FullscreenPresentationController()

        // 1. Standard video channel is not audio-only and allows fullscreen.
        let tvChannel = makeMatchedChannel(serverID: server.id, streamID: 701, name: "Sky Sports Main Event")
        store.zap(to: tvChannel, server: server, engineType: .avPlayer, autoDeinterlace: true, allowsPiP: true)
        await waitUntil { store.playbackState == .playing }
        #expect(!store.isPlayingAudioOnly)

        // 2. Explicit radio channel is audio-only and blocks fullscreen.
        var radioSnapshot = tvChannel.channel
        radioSnapshot.isRadio = true
        let radioChannel = MatchedChannel(
            id: "match:702",
            channel: radioSnapshot,
            serverName: tvChannel.serverName,
            serverColorToken: tvChannel.serverColorToken,
            preferredFormat: tvChannel.preferredFormat,
            matchTier: tvChannel.matchTier,
            matchReason: tvChannel.matchReason,
            score: tvChannel.score
        )
        store.zap(to: radioChannel, server: server, engineType: .avPlayer, autoDeinterlace: true, allowsPiP: true)
        await waitUntil { store.playbackState == .playing }
        #expect(store.isPlayingAudioOnly)

        controller.enterFullscreen(playerStore: store, isManual: true)
        #expect(!controller.isFullscreenPresented)
        #expect(!store.isFullscreen)

        // 3. Audio file extension marks playback as audio-only even without isRadio flag.
        let mp3Snapshot = LiveChannelSnapshot(
            id: "\(server.id.uuidString):703",
            serverID: server.id,
            streamID: 703,
            name: "talkSPORT",
            normalizedName: "talksport",
            canonicalNetworkID: nil,
            region: .uk,
            resolutionTier: .unknown,
            fpsHint: nil,
            isRaw: false,
            isBackup: false,
            isEventChannel: false,
            categoryID: "99",
            categoryName: "News",
            epgChannelID: "",
            iconURL: "",
            isFavorite: false,
            directStreamURL: "https://radio.example.com/live/stream.mp3"
        )
        let mp3Channel = MatchedChannel(
            id: "match:703",
            channel: mp3Snapshot,
            serverName: "Radio",
            serverColorToken: .blue,
            preferredFormat: .m3u8,
            matchTier: tvChannel.matchTier,
            matchReason: "Audio stream",
            score: 100
        )
        store.zap(to: mp3Channel, server: server, engineType: .avPlayer, autoDeinterlace: true, allowsPiP: true)
        await waitUntil { store.playbackState == .playing }
        #expect(store.isPlayingAudioOnly)

        // 4. Audio-only telemetry requires two consecutive audio-only samples while playing/paused.
        let hlsTV = makeMatchedChannel(serverID: server.id, streamID: 704, name: "BBC Live Audio")
        store.zap(to: hlsTV, server: server, engineType: .avPlayer, autoDeinterlace: true, allowsPiP: true)
        await waitUntil { store.playbackState == .playing }
        #expect(!store.isPlayingAudioOnly)
        let audioOnlySample = StreamTelemetry(
            width: 0,
            height: 0,
            fps: 0,
            videoCodec: nil,
            audioCodec: "AAC",
            videoBitrateKbps: nil,
            engineName: "AVPlayer"
        )
        store.engineDidUpdateTelemetry(audioOnlySample)
        #expect(!store.isPlayingAudioOnly)
        store.engineDidUpdateTelemetry(audioOnlySample)
        #expect(store.isPlayingAudioOnly)

        // 5. Video stream stays video (does NOT collapse) while connecting/buffering or when hasVideoTrack is true.
        let loadingMock = MockPlaybackEngine(engineType: .avPlayer)
        loadingMock.autoEmitPlayingOnLoad = false
        let loadingStore = PlayerStore(
            initialEngineType: .avPlayer,
            sameServerTeardownDelay: .zero,
            reconnectDelays: [],
            engineFactory: { _ in loadingMock }
        )
        let daznTV = makeMatchedChannel(serverID: server.id, streamID: 705, name: "DE- DAZN 2")
        loadingStore.zap(to: daznTV, server: server, engineType: .avPlayer, autoDeinterlace: true, allowsPiP: true)
        await waitUntil { loadingStore.playbackState == .connecting }

        loadingStore.engineDidUpdateTelemetry(
            StreamTelemetry(
                width: 0,
                height: 0,
                fps: 0,
                videoCodec: nil,
                audioCodec: "AC-3",
                videoBitrateKbps: nil,
                engineName: "AVPlayer",
                hasVideoTrack: false
            )
        )
        #expect(!loadingStore.isPlayingAudioOnly)

        loadingStore.engineDidUpdateState(.buffering)
        #expect(!loadingStore.isPlayingAudioOnly)

        loadingStore.engineDidUpdateState(.playing)
        loadingStore.engineDidUpdateTelemetry(
            StreamTelemetry(
                width: 0,
                height: 0,
                fps: 0,
                videoCodec: nil,
                audioCodec: "AC-3",
                videoBitrateKbps: nil,
                engineName: "AVPlayer",
                hasVideoTrack: true
            )
        )
        #expect(!loadingStore.isPlayingAudioOnly)

        // Explicit radio channel still renders compact audio while connecting.
        loadingStore.zap(to: radioChannel, server: server, engineType: .avPlayer, autoDeinterlace: true, allowsPiP: true)
        await waitUntil { loadingStore.playbackState == .connecting }
        #expect(loadingStore.isPlayingAudioOnly)
    }

    @Test("FullscreenPresentationController watchdog rolls back declined cover presentation")
    func watchdogRollsBackDeclinedCoverPresentation() async {
        let mock = MockPlaybackEngine(engineType: .avPlayer)
        let store = PlayerStore(
            initialEngineType: .avPlayer,
            sameServerTeardownDelay: .zero,
            reconnectDelays: [],
            engineFactory: { _ in mock }
        )

        let server = makeServer()
        let channel = makeMatchedChannel(serverID: server.id, streamID: 706, name: "Sky Sports Football")
        store.zap(to: channel, server: server, engineType: .avPlayer, autoDeinterlace: true, allowsPiP: true)
        await waitUntil { store.playbackState == .playing }

        let controller = FullscreenPresentationController(presentationTimeout: .milliseconds(50))
        controller.enterFullscreen(playerStore: store, isManual: true)
        #expect(controller.isFullscreenPresented)
        #expect(store.isFullscreen)
        #expect(store.isTransitioningFullscreen)

        await waitUntil { !controller.isFullscreenPresented }
        #expect(!controller.isFullscreenCoverActive)
        #expect(!store.isFullscreen)
        #expect(!store.isTransitioningFullscreen)
    }

    @Test("VideoRenderHostView.detachHost rescues renderView during fullscreen exit")
    func detachHostRescuesRenderViewDuringFullscreenExit() async throws {
        let scene = try #require(
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        )
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 390, height: 844)

        let anchorHost = VideoRenderHostView(frame: CGRect(x: 0, y: 0, width: 320, height: 180))
        let fullscreenHost = VideoRenderHostView(frame: CGRect(x: 0, y: 0, width: 844, height: 390))
        window.addSubview(anchorHost)
        window.addSubview(fullscreenHost)
        defer {
            anchorHost.removeFromSuperview()
            fullscreenHost.removeFromSuperview()
        }

        let mock = MockPlaybackEngine(engineType: .vlc)
        let store = PlayerStore(
            initialEngineType: .vlc,
            sameServerTeardownDelay: .zero,
            reconnectDelays: [],
            engineFactory: { _ in mock }
        )
        store.registerPiPAnchorHost(anchorHost)

        var detachCallCount = 0
        fullscreenHost.onWillDetachFromWindow = { [weak store] host in
            detachCallCount += 1
            store?.rescueRenderViewToPiPAnchorIfNeeded(from: host)
        }

        let server = makeServer()
        let channel = makeMatchedChannel(serverID: server.id, streamID: 707, name: "ESPN UK")
        store.zap(to: channel, server: server, engineType: .vlc, autoDeinterlace: true, allowsPiP: true)
        await waitUntil { store.playbackState == .playing }

        store.beginFullscreenEnter()
        fullscreenHost.attach(mock.renderView)
        store.completeFullscreenEnter()
        #expect(mock.renderView.superview === fullscreenHost)

        store.beginFullscreenExit()
        fullscreenHost.detachHost()
        #expect(detachCallCount == 1)
        #expect(mock.renderView.superview === anchorHost)

        // Removing the view afterward must not re-fire the cleared callback.
        fullscreenHost.removeFromSuperview()
        #expect(detachCallCount == 1)
    }

    @Test("Navigating away from radio WatchChannel screen keeps detached audio playing without video PiP")
    func handleHostDisappearKeepsRadioDetachedAudioAlive() async {
        let mock = MockPlaybackEngine(engineType: .avPlayer)
        mock.canStartPiP = false
        let store = PlayerStore(
            initialEngineType: .avPlayer,
            sameServerTeardownDelay: .zero,
            reconnectDelays: [],
            engineFactory: { _ in mock }
        )

        let server = makeServer()
        let tvBase = makeMatchedChannel(serverID: server.id, streamID: 708, name: "talkSPORT")
        var radioSnapshot = tvBase.channel
        radioSnapshot.isRadio = true
        radioSnapshot = LiveChannelSnapshot(
            id: radioSnapshot.id,
            serverID: radioSnapshot.serverID,
            streamID: radioSnapshot.streamID,
            name: radioSnapshot.name,
            normalizedName: radioSnapshot.normalizedName,
            canonicalNetworkID: radioSnapshot.canonicalNetworkID,
            region: radioSnapshot.region,
            resolutionTier: radioSnapshot.resolutionTier,
            fpsHint: radioSnapshot.fpsHint,
            isRaw: radioSnapshot.isRaw,
            isBackup: radioSnapshot.isBackup,
            isEventChannel: radioSnapshot.isEventChannel,
            categoryID: "9",
            categoryName: "Radio",
            epgChannelID: "",
            iconURL: "",
            isFavorite: false,
            isRadio: true
        )
        let radioChannel = MatchedChannel(
            id: "radio:708",
            channel: radioSnapshot,
            serverName: tvBase.serverName,
            serverColorToken: tvBase.serverColorToken,
            preferredFormat: tvBase.preferredFormat,
            matchTier: tvBase.matchTier,
            matchReason: "Sports Radio",
            score: tvBase.score
        )

        store.zap(
            to: radioChannel,
            server: server,
            engineType: .avPlayer,
            autoDeinterlace: true,
            allowsPiP: true,
            restoreDestination: .channel(channelID: radioChannel.channel.id)
        )
        await waitUntil { store.playbackState == .playing }

        let owningController = FullscreenPresentationController()
        owningController.handleHostDisappear(playerStore: store, ownsActivePlayback: true)

        #expect(store.isDetachedAudioActive)
        #expect(store.playbackState == .playing)
        #expect(!mock.events.contains("startPiP"))
        #expect(!owningController.shouldStopPlaybackOnDisappear(playerStore: store))

        let secondaryController = FullscreenPresentationController()
        secondaryController.handleHostDisappear(playerStore: store, ownsActivePlayback: false)
        #expect(store.isDetachedAudioActive)
        #expect(store.playbackState == .playing)
    }

    private func waitUntil(
        timeout: Duration = .seconds(2),
        condition: @MainActor () -> Bool
    ) async {
        let clock = ContinuousClock()
        let deadline = clock.now + timeout
        while !condition(), clock.now < deadline {
            try? await Task.sleep(for: .milliseconds(5))
        }
    }
}
