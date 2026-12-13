import AVFoundation
import Foundation
import Testing
import UIKit
@testable import WhatsOnLive

@Suite("AutoPiPAndFallback")
@MainActor
struct AutoPiPFallbackTests {
    private func makeServer(id: UUID = UUID(), format: StreamOutputFormat = .auto) -> ServerSummary {
        ServerSummary(
            id: id,
            name: "Main IPTV",
            colorToken: .blue,
            preferredFormat: format,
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
            preferredFormat: .auto,
            matchTier: .networkMatch,
            matchReason: "UK broadcast",
            score: 80
        )
    }

    @Test("Auto format selects m3u8 for AVPlayer and ts for VLC")
    func autoFormatExtensionMatchesEngine() {
        #expect(StreamOutputFormat.auto.fileExtension(for: .avPlayer) == "m3u8")
        #expect(StreamOutputFormat.auto.fileExtension(for: .vlc) == "ts")
        #expect(StreamOutputFormat.ts.fileExtension(for: .avPlayer) == "ts")
        #expect(StreamOutputFormat.m3u8.fileExtension(for: .vlc) == "m3u8")
    }

    @Test("AVPlayer failure automatically falls back to VLC with MPEG-TS URL")
    func avPlayerFailureFallsBackToVLC() async {
        let avMock = MockPlaybackEngine(engineType: .avPlayer)
        avMock.failRemainingCount = 1
        let vlcMock = MockPlaybackEngine(engineType: .vlc)

        let store = PlayerStore(
            initialEngineType: .avPlayer,
            sameServerTeardownDelay: .zero,
            reconnectDelays: [],
            failureClassifier: { _, message, _, _ in
                StreamFailureDiagnosis(kind: .general, message: message, isRecoverable: true)
            },
            engineFactory: { type in
                type == .avPlayer ? avMock : vlcMock
            }
        )

        let server = makeServer(format: .auto)
        let channel = makeMatchedChannel(serverID: server.id, streamID: 555, name: "Sky Sports Main")

        store.zap(to: channel, server: server, engineType: .avPlayer, autoDeinterlace: true, allowsPiP: true)
        await waitUntil { store.playbackState == .playing && store.activeEngineType == .vlc }

        #expect(avMock.loadedRequests.map(\.url.lastPathComponent) == ["555.m3u8"])
        #expect(avMock.loadedRequests.first?.allowsPiP == true)
        #expect(vlcMock.loadedRequests.map(\.url.lastPathComponent) == ["555.ts"])
        #expect(vlcMock.loadedRequests.first?.allowsPiP == true)
        #expect(store.playbackState == .playing)
    }

    @Test("Dismissing PiP stops playback only when no player surface remains mounted")
    func closingPiPStopsPlaybackWhenDetached() async {
        let avMock = MockPlaybackEngine(engineType: .avPlayer)
        let store = PlayerStore(
            initialEngineType: .avPlayer,
            sameServerTeardownDelay: .zero,
            reconnectDelays: [],
            engineFactory: { _ in avMock }
        )

        let server = makeServer(format: .m3u8)
        let channel = makeMatchedChannel(serverID: server.id, streamID: 777, name: "TNT Sports 1")

        store.registerVideoSurfaceVisible()
        store.zap(to: channel, server: server, engineType: .avPlayer, autoDeinterlace: true, allowsPiP: true)
        await waitUntil { store.playbackState == .playing }

        // Minimize into PiP, then navigate away from player surface while PiP stays active.
        store.engineDidUpdatePiPActive(true)
        store.unregisterVideoSurfaceVisible()
        #expect(store.isPiPActive)
        #expect(store.activeChannel != nil)

        // Closing PiP via X should stop playback when detached.
        store.engineDidUpdatePiPActive(false)
        #expect(!store.isPiPActive)
        #expect(store.activeChannel == nil)
        #expect(store.playbackState == .idle)
    }

    @Test("VLC zap and channel switch stay active when teardown reports PiP inactive")
    func vlcZapWithUnregisteredSurfaceStaysPlaying() async {
        let vlcMock = MockPlaybackEngine(engineType: .vlc)
        let store = PlayerStore(
            initialEngineType: .vlc,
            sameServerTeardownDelay: .zero,
            reconnectDelays: [],
            engineFactory: { _ in vlcMock }
        )

        let server = makeServer(format: .auto)
        let channel1 = makeMatchedChannel(serverID: server.id, streamID: 101, name: "PT-Dazn Sports 2")
        let channel2 = makeMatchedChannel(serverID: server.id, streamID: 102, name: "UK-Premier Sport")

        // Deliberately leave visibleVideoSurfaceCount == 0 (e.g. tvOS pre-registration or transition).
        store.zap(to: channel1, server: server, engineType: .vlc, autoDeinterlace: true, allowsPiP: false)
        await waitUntil { store.playbackState == .playing }
        #expect(store.activeChannel?.channel.streamID == 101)
        #expect(vlcMock.loadedRequests.map(\.url.lastPathComponent) == ["101.ts"])

        // Switching to a second channel triggers stopAndTeardown() which emits engineDidUpdatePiPActive(false).
        store.zap(to: channel2, server: server, engineType: .vlc, autoDeinterlace: true, allowsPiP: false)
        await waitUntil { store.activeChannel?.channel.streamID == 102 && store.playbackState == .playing }
        #expect(vlcMock.loadedRequests.map(\.url.lastPathComponent) == ["101.ts", "102.ts"])
    }

    @Test("AudioSessionConfigurator configures playback category and moviePlayback mode without error")
    func configuresPlaybackAudioSessionWithoutInvalidAirPlayOption() {
        let activated = AudioSessionConfigurator.activatePlaybackSession()
        let session = AVAudioSession.sharedInstance()

        #expect(activated)
        #expect(session.category == .playback)
        #expect(session.mode == .moviePlayback)
    }

    @Test("Auto Picture in Picture is always enabled on iOS regardless of legacy UserDefaults value")
    func backgroundPiPIsAlwaysEnabledOnIOS() {
        let key = "whatsonlive.backgroundPiPEnabled"
        UserDefaults.standard.set(false, forKey: key)
        defer { UserDefaults.standard.removeObject(forKey: key) }

        let store = AppStore()
        #expect(store.backgroundPiPEnabled)
    }

    @Test("Background transition starts PiP only when actively playing, allowed, and not already in PiP")
    func handleAppDidEnterBackgroundStartsPiPOnlyWhenEligible() async {
        let avMock = MockPlaybackEngine(engineType: .avPlayer)
        let store = PlayerStore(
            initialEngineType: .avPlayer,
            sameServerTeardownDelay: .zero,
            reconnectDelays: [],
            engineFactory: { _ in avMock }
        )

        let server = makeServer(format: .m3u8)
        let channel = makeMatchedChannel(serverID: server.id, streamID: 888, name: "Sky Sports Main")

        // Idle state: should not attempt PiP.
        store.handleAppDidEnterBackground()
        #expect(!avMock.events.contains("startPiP"))

        // Actively playing with allowsPiP: true -> should start PiP on background.
        store.registerVideoSurfaceVisible()
        store.zap(to: channel, server: server, engineType: .avPlayer, autoDeinterlace: true, allowsPiP: true)
        await waitUntil { store.playbackState == .playing }

        store.handleAppDidEnterBackground()
        #expect(avMock.events.filter { $0 == "startPiP" }.count == 1)

        // Already in PiP -> should not re-trigger startPiP.
        store.engineDidUpdatePiPActive(true)
        store.handleAppDidEnterBackground()
        #expect(avMock.events.filter { $0 == "startPiP" }.count == 1)

        // Restored then paused -> should not start PiP while paused.
        store.engineDidRequestRestoreFromPiP()
        store.engineDidUpdatePiPActive(false)
        store.togglePlayPause()
        await waitUntil { store.playbackState == .paused }
        store.handleAppDidEnterBackground()
        #expect(avMock.events.filter { $0 == "startPiP" }.count == 1)
    }

    @Test("Leaving Favorites triggers PiP handoff when possible, stops when unavailable, and restores inline on return")
    func screenExitPiPHandoffAndFavoritesRestore() async {
        let avMock = MockPlaybackEngine(engineType: .avPlayer)
        let store = PlayerStore(
            initialEngineType: .avPlayer,
            sameServerTeardownDelay: .zero,
            reconnectDelays: [],
            engineFactory: { _ in avMock }
        )

        let server = makeServer(format: .m3u8)
        let channel = makeMatchedChannel(serverID: server.id, streamID: 901, name: "RAI 1")

        // 1. Active AVPlayer with allowsPiP: true and canStartPiP = true -> starts PiP and keeps playback alive.
        store.registerVideoSurfaceVisible()
        store.zap(
            to: channel,
            server: server,
            engineType: .avPlayer,
            autoDeinterlace: true,
            allowsPiP: true,
            restoreDestination: .favorites(channelID: channel.channel.id)
        )
        await waitUntil { store.playbackState == .playing }

        #expect(store.transitionToPiPOnScreenExit())
        #expect(avMock.events.filter { $0 == "startPiP" }.count == 1)
        #expect(store.playbackState == .playing)

        // 2. Already in PiP -> transitionToPiPOnScreenExit returns true without starting PiP twice.
        store.engineDidUpdatePiPActive(true)
        #expect(store.transitionToPiPOnScreenExit())
        #expect(avMock.events.filter { $0 == "startPiP" }.count == 1)

        // 3. Restoring inline calls stopPictureInPictureIfActive and reattaches surface cleanly.
        let beforeAttach = avMock.surfaceAttachedCount
        store.restoreFromPiPToInline()
        #expect(avMock.events.contains("stopPiP"))
        store.engineDidUpdatePiPActive(false)
        #expect(avMock.surfaceAttachedCount == beforeAttach + 1)
        #expect(store.playbackState == .playing)

        // 4. Detached PiP restore with .favorites destination queues pendingPiPRestore once.
        store.engineDidUpdatePiPActive(true)
        store.unregisterVideoSurfaceVisible()
        store.engineDidRequestRestoreFromPiP()
        #expect(store.pendingPiPRestore == .favorites(channelID: channel.channel.id))
        #expect(store.consumePendingPiPRestore() == .favorites(channelID: channel.channel.id))
        #expect(store.pendingPiPRestore == nil)

        // Reset back to inline active state for failure check.
        store.registerVideoSurfaceVisible()
        store.engineDidUpdatePiPActive(false)

        // 5. When PiP cannot start, transitionToPiPOnScreenExit stops playback cleanly.
        avMock.canStartPiP = false
        #expect(!store.transitionToPiPOnScreenExit())
        #expect(store.playbackState == .idle)
        #expect(store.activeChannel == nil)
    }

    @Test("Direct VLC playback supports Picture in Picture on background and screen exit")
    func vlcDirectPlaybackSupportsPiP() async {
        let vlcMock = MockPlaybackEngine(engineType: .vlc)
        let store = PlayerStore(
            initialEngineType: .vlc,
            sameServerTeardownDelay: .zero,
            reconnectDelays: [],
            engineFactory: { _ in vlcMock }
        )

        let server = makeServer(format: .auto)
        let channel = makeMatchedChannel(serverID: server.id, streamID: 902, name: "beIN Sports 1")

        store.registerVideoSurfaceVisible()
        store.zap(
            to: channel,
            server: server,
            engineType: .vlc,
            autoDeinterlace: true,
            allowsPiP: true,
            restoreDestination: .favorites(channelID: channel.channel.id)
        )
        await waitUntil { store.playbackState == .playing }

        #expect(vlcMock.loadedRequests.map(\.url.lastPathComponent) == ["902.ts"])
        #expect(vlcMock.loadedRequests.first?.allowsPiP == true)

        store.handleAppDidEnterBackground()
        #expect(vlcMock.events.filter { $0 == "startPiP" }.count == 1)

        #expect(store.transitionToPiPOnScreenExit())
        #expect(vlcMock.events.filter { $0 == "startPiP" }.count == 2)
        #expect(store.playbackState == .playing)
    }

    @Test("AppStore defaults preferredEngine to VLC when unset")
    func appStoreDefaultsPreferredEngineToVLC() {
        let key = "whatsonlive.preferredEngine"
        let previous = UserDefaults.standard.object(forKey: key)
        UserDefaults.standard.removeObject(forKey: key)
        defer {
            if let previous {
                UserDefaults.standard.set(previous, forKey: key)
            } else {
                UserDefaults.standard.removeObject(forKey: key)
            }
        }

        let appStore = AppStore()
        #expect(appStore.preferredEngine == .vlc)
    }

    @Test("Screen exit keeps renderView anchored, waits past startup grace period, supports mid-start restore, and cleans up timeout")
    func screenExitAnchorGracePeriodAndTimeoutCleanup() async throws {
        let scene = try #require(
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        )
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 390, height: 844)

        let anchorHost = VideoRenderHostView(frame: CGRect(x: 0, y: 0, width: 320, height: 180))
        let inlineHost = VideoRenderHostView(frame: CGRect(x: 0, y: 0, width: 390, height: 220))
        window.addSubview(anchorHost)
        window.addSubview(inlineHost)
        defer {
            inlineHost.removeFromSuperview()
            anchorHost.removeFromSuperview()
        }

        // 1. Slow PiP startup stays alive past 450ms and completes once active, even with mid-start restore.
        let vlcMock = MockPlaybackEngine(engineType: .vlc)
        let store = PlayerStore(
            initialEngineType: .vlc,
            sameServerTeardownDelay: .zero,
            reconnectDelays: [],
            pipStartupTimeout: .milliseconds(250),
            engineFactory: { _ in vlcMock }
        )
        store.registerPiPAnchorHost(anchorHost)

        let server = makeServer(format: .auto)
        let channel = makeMatchedChannel(serverID: server.id, streamID: 950, name: "Sky Sports F1")

        store.registerVideoSurfaceVisible()
        store.zap(
            to: channel,
            server: server,
            engineType: .vlc,
            autoDeinterlace: true,
            allowsPiP: true,
            restoreDestination: .event(
                SportsEvent(
                    id: "evt-f1",
                    title: "Qualifying",
                    subtitle: nil,
                    description: nil,
                    sportType: "Motorsport",
                    competition: "F1",
                    startAt: .now,
                    endAt: .now.addingTimeInterval(3600),
                    broadcasts: []
                )
            )
        )
        await waitUntil { store.playbackState == .playing }

        inlineHost.attach(vlcMock.renderView)
        #expect(vlcMock.renderView.superview === inlineHost)

        #expect(store.transitionToPiPOnScreenExit())
        store.unregisterVideoSurfaceVisible()
        inlineHost.removeFromSuperview()

        #expect(vlcMock.renderView.superview === anchorHost)
        #expect(vlcMock.renderView.window === window)
        #expect(store.isStartingPiP)

        // Calling restoreFromPiPToInline while still starting sets up immediate restore once PiP starts.
        store.restoreFromPiPToInline()
        try? await Task.sleep(for: .milliseconds(60))
        #expect(store.playbackState == .playing)

        store.engineDidUpdatePiPActive(true)
        #expect(!store.isStartingPiP)
        #expect(store.isPiPActive)
        #expect(vlcMock.events.contains("stopPiP"))

        // 2. If PiP never activates within pipStartupTimeout while detached, playback cleans up cleanly.
        let timeoutMock = MockPlaybackEngine(engineType: .vlc)
        let timeoutStore = PlayerStore(
            initialEngineType: .vlc,
            sameServerTeardownDelay: .zero,
            reconnectDelays: [],
            pipStartupTimeout: .milliseconds(60),
            engineFactory: { _ in timeoutMock }
        )
        timeoutStore.registerPiPAnchorHost(anchorHost)
        timeoutStore.registerVideoSurfaceVisible()
        timeoutStore.zap(to: channel, server: server, engineType: .vlc, autoDeinterlace: true, allowsPiP: true)
        await waitUntil { timeoutStore.playbackState == .playing }

        #expect(timeoutStore.transitionToPiPOnScreenExit())
        timeoutStore.unregisterVideoSurfaceVisible()
        await waitUntil { timeoutStore.playbackState == .idle && !timeoutStore.isStartingPiP }
        #expect(timeoutStore.activeChannel == nil)
    }

    @Test("Departing VideoRenderHostView rescues renderView into PiP anchor on window detach")
    func departingHostRescuesRenderViewToPiPAnchor() async throws {
        let scene = try #require(
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        )
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 390, height: 844)

        let anchorHost = VideoRenderHostView(frame: CGRect(x: 0, y: 0, width: 320, height: 180))
        let inlineHost = VideoRenderHostView(frame: CGRect(x: 0, y: 0, width: 390, height: 220))
        window.addSubview(anchorHost)
        window.addSubview(inlineHost)
        defer {
            anchorHost.removeFromSuperview()
        }

        let vlcMock = MockPlaybackEngine(engineType: .vlc)
        let store = PlayerStore(
            initialEngineType: .vlc,
            sameServerTeardownDelay: .zero,
            reconnectDelays: [],
            engineFactory: { _ in vlcMock }
        )
        store.registerPiPAnchorHost(anchorHost)

        inlineHost.onWillDetachFromWindow = { [weak store] host in
            store?.rescueRenderViewToPiPAnchorIfNeeded(from: host)
        }

        let server = makeServer(format: .auto)
        let channel = makeMatchedChannel(serverID: server.id, streamID: 951, name: "ESPN 2")
        store.zap(to: channel, server: server, engineType: .vlc, autoDeinterlace: true, allowsPiP: true)
        await waitUntil { store.playbackState == .playing }

        inlineHost.attach(vlcMock.renderView)
        #expect(vlcMock.renderView.superview === inlineHost)

        inlineHost.removeFromSuperview()
        #expect(vlcMock.renderView.superview === anchorHost)
        #expect(vlcMock.renderView.window === window)
    }

    @Test("Channels inline destination supports PiP handoff, detached restore queueing, and inline restore")
    func channelsInlineDestinationSupportsPiPHandoffAndRestore() async {
        let vlcMock = MockPlaybackEngine(engineType: .vlc)
        let store = PlayerStore(
            initialEngineType: .vlc,
            sameServerTeardownDelay: .zero,
            reconnectDelays: [],
            pipStartupTimeout: .seconds(5),
            engineFactory: { _ in vlcMock }
        )

        let server = makeServer(format: .auto)
        let channel = makeMatchedChannel(serverID: server.id, streamID: 952, name: "UK-Sky Sports News")

        store.registerVideoSurfaceVisible()
        store.zap(
            to: channel,
            server: server,
            engineType: .vlc,
            autoDeinterlace: true,
            allowsPiP: true,
            restoreDestination: .channels(channelID: channel.channel.id)
        )
        await waitUntil { store.playbackState == .playing }

        #expect(store.transitionToPiPOnScreenExit())
        #expect(store.isStartingPiP)
        #expect(vlcMock.events.filter { $0 == "startPiP" }.count == 1)

        store.engineDidUpdatePiPActive(true)
        store.unregisterVideoSurfaceVisible()
        #expect(store.isPiPActive)

        store.engineDidRequestRestoreFromPiP()
        #expect(store.pendingPiPRestore == .channels(channelID: channel.channel.id))
        #expect(store.consumePendingPiPRestore() == .channels(channelID: channel.channel.id))
        #expect(store.pendingPiPRestore == nil)

        store.registerVideoSurfaceVisible()
        store.restoreFromPiPToInline()
        #expect(vlcMock.events.contains("stopPiP"))
        store.engineDidUpdatePiPActive(false)
        #expect(store.playbackState == .playing)
    }

    @Test("Stops playback cleanly when PiP fails to start while detached")
    func pipStartupFailureStopsDetachedPlayback() async {
        let avMock = MockPlaybackEngine(engineType: .avPlayer)
        let store = PlayerStore(
            initialEngineType: .avPlayer,
            sameServerTeardownDelay: .zero,
            reconnectDelays: [],
            pipStartupTimeout: .seconds(5),
            engineFactory: { _ in avMock }
        )

        let server = makeServer(format: .m3u8)
        let channel = makeMatchedChannel(serverID: server.id, streamID: 953, name: "BBC One")

        store.registerVideoSurfaceVisible()
        store.zap(to: channel, server: server, engineType: .avPlayer, autoDeinterlace: true, allowsPiP: true)
        await waitUntil { store.playbackState == .playing }

        #expect(store.transitionToPiPOnScreenExit())
        store.unregisterVideoSurfaceVisible()
        #expect(store.isStartingPiP)
        #expect(!store.isPiPActive)

        // Simulate AVPictureInPictureController failing to start PiP.
        store.engineDidUpdatePiPActive(false)
        #expect(!store.isStartingPiP)
        #expect(!store.isPiPActive)
        #expect(store.activeChannel == nil)
        #expect(store.playbackState == .idle)
    }

    @Test("VLC fallback tears down AVPlayer before clearing delegate and honors same-server teardown delay")
    func vlcFallbackTearsDownBeforeClearingDelegateAndWaits() async {
        @MainActor final class TimingState {
            var vlcLoadTime: ContinuousClock.Instant?
            var stopTime: ContinuousClock.Instant?
        }

        let timing = TimingState()
        let avMock = MockPlaybackEngine(engineType: .avPlayer)
        avMock.failRemainingCount = 1
        avMock.teardownDelay = .milliseconds(15)
        let vlcMock = MockPlaybackEngine(engineType: .vlc)

        let clock = ContinuousClock()

        let store = PlayerStore(
            initialEngineType: .avPlayer,
            sameServerTeardownDelay: .milliseconds(35),
            reconnectDelays: [],
            failureClassifier: { _, message, _, _ in
                await MainActor.run {
                    timing.stopTime = clock.now
                }
                return StreamFailureDiagnosis(kind: .general, message: message, isRecoverable: true)
            },
            engineFactory: { type in
                if type == .vlc {
                    timing.vlcLoadTime = clock.now
                    return vlcMock
                }
                return avMock
            }
        )

        let server = makeServer(format: .auto)
        let channel = makeMatchedChannel(serverID: server.id, streamID: 954, name: "Sky Sports Main")

        store.zap(to: channel, server: server, engineType: .avPlayer, autoDeinterlace: true, allowsPiP: true)
        await waitUntil { store.playbackState == .playing && store.activeEngineType == .vlc }

        #expect(avMock.events.last == "stop")
        #expect(!store.isPiPActive)
        if let stopTime = timing.stopTime, let vlcLoadTime = timing.vlcLoadTime {
            #expect(vlcLoadTime - stopTime >= .milliseconds(30))
        }
    }

    @Test("Radio audio-only playback stays active in detached audio mode on screen exit and restores cleanly")
    func radioDetachedAudioPreservesPlaybackAndAnchorsRenderView() async throws {
        let scene = try #require(
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        )
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 390, height: 844)

        let anchorHost = VideoRenderHostView(frame: CGRect(x: 0, y: 0, width: 1, height: 1))
        let inlineHost = VideoRenderHostView(frame: CGRect(x: 0, y: 0, width: 390, height: 80))
        window.addSubview(anchorHost)
        window.addSubview(inlineHost)
        defer {
            inlineHost.removeFromSuperview()
            anchorHost.removeFromSuperview()
        }

        let avMock = MockPlaybackEngine(engineType: .avPlayer)
        avMock.canStartPiP = false
        let store = PlayerStore(
            initialEngineType: .avPlayer,
            sameServerTeardownDelay: .zero,
            reconnectDelays: [],
            engineFactory: { _ in avMock }
        )
        store.registerPiPAnchorHost(anchorHost)

        let server = makeServer(format: .m3u8)
        let radio = makeRadioChannel(serverID: server.id, streamID: 960, name: "talkSPORT")

        store.registerVideoSurfaceVisible()
        store.zap(
            to: radio,
            server: server,
            engineType: .avPlayer,
            autoDeinterlace: true,
            allowsPiP: false,
            restoreDestination: .channels(channelID: radio.channel.id)
        )
        await waitUntil { store.playbackState == .playing }

        inlineHost.attach(avMock.renderView)
        #expect(store.isPlayingAudioOnly)
        #expect(store.canContinueAudioOnScreenExit)
        #expect(store.transitionToPiPOnScreenExit())

        store.unregisterVideoSurfaceVisible()
        inlineHost.removeFromSuperview()

        #expect(store.isDetachedAudioActive)
        #expect(!store.isPiPActive)
        #expect(!store.isStartingPiP)
        #expect(!avMock.events.contains("startPiP"))
        #expect(store.playbackState == .playing)
        #expect(avMock.renderView.superview === anchorHost)

        let beforeSurfacePrep = avMock.prepareTransitionCount
        store.restoreFromDetachedAudio()
        inlineHost.attach(avMock.renderView)
        store.registerVideoSurfaceVisible()

        #expect(!store.isDetachedAudioActive)
        #expect(store.playbackState == .playing)
        #expect(avMock.prepareTransitionCount == beforeSurfacePrep + 1)
    }

    @Test("Detached radio handles pause, retry, TV zap reset, and explicit stop accurately")
    func radioPauseStopRetryAndTVZapLifecycle() async {
        let vlcMock = MockPlaybackEngine(engineType: .vlc)
        vlcMock.canStartPiP = false
        let store = PlayerStore(
            initialEngineType: .vlc,
            sameServerTeardownDelay: .zero,
            reconnectDelays: [],
            engineFactory: { _ in vlcMock }
        )

        let server = makeServer(format: .auto)
        let radio = makeRadioChannel(serverID: server.id, streamID: 961, name: "BBC Radio 5 Live")
        let tv = makeMatchedChannel(serverID: server.id, streamID: 962, name: "Sky Sports Main")

        // 1. Paused on originating screen -> stops cleanly on screen exit.
        store.zap(
            to: radio,
            server: server,
            engineType: .vlc,
            autoDeinterlace: true,
            allowsPiP: true,
            restoreDestination: .favorites(channelID: radio.channel.id)
        )
        await waitUntil { store.playbackState == .playing }
        store.togglePlayPause()
        await waitUntil { store.playbackState == .paused }
        #expect(!store.canContinueAudioOnScreenExit)
        #expect(!store.transitionToPiPOnScreenExit())
        #expect(!store.isDetachedAudioActive)
        #expect(store.playbackState == .idle)

        // 2. Playing -> detaches on screen exit; pausing afterward stays detached across transitions.
        store.zap(
            to: radio,
            server: server,
            engineType: .vlc,
            autoDeinterlace: true,
            allowsPiP: true,
            restoreDestination: .favorites(channelID: radio.channel.id)
        )
        await waitUntil { store.playbackState == .playing }
        #expect(store.transitionToPiPOnScreenExit())
        #expect(store.isDetachedAudioActive)

        store.togglePlayPause()
        await waitUntil { store.playbackState == .paused }
        #expect(store.isDetachedAudioActive)
        #expect(store.transitionToPiPOnScreenExit())
        #expect(store.isDetachedAudioActive)

        // 3. Retry while detached preserves isDetachedAudioActive.
        store.retryCurrentChannel(
            serversByID: [server.id: server],
            engineType: .vlc,
            autoDeinterlace: true,
            allowsPiP: true
        )
        #expect(store.isDetachedAudioActive)
        await waitUntil { store.playbackState == .playing }
        #expect(store.isDetachedAudioActive)

        // 4. Zapping to a standard TV channel clears detached radio state.
        store.zap(
            to: tv,
            server: server,
            engineType: .vlc,
            autoDeinterlace: true,
            allowsPiP: true,
            restoreDestination: .channels(channelID: tv.channel.id)
        )
        #expect(!store.isDetachedAudioActive)
        await waitUntil { store.playbackState == .playing }

        // 5. Explicit stop clears detached state on radio as well.
        store.zap(to: radio, server: server, engineType: .vlc, autoDeinterlace: true, allowsPiP: true)
        await waitUntil { store.playbackState == .playing }
        #expect(store.transitionToPiPOnScreenExit())
        #expect(store.isDetachedAudioActive)
        store.stop()
        #expect(!store.isDetachedAudioActive)
        #expect(store.playbackState == .idle)
    }

    @Test("Background transition does not start video PiP for playing radio streams")
    func radioBackgroundDoesNotTriggerPiP() async {
        let avMock = MockPlaybackEngine(engineType: .avPlayer)
        let store = PlayerStore(
            initialEngineType: .avPlayer,
            sameServerTeardownDelay: .zero,
            reconnectDelays: [],
            engineFactory: { _ in avMock }
        )

        let server = makeServer(format: .m3u8)
        let radio = makeRadioChannel(serverID: server.id, streamID: 963, name: "RMC Sport")
        store.zap(to: radio, server: server, engineType: .avPlayer, autoDeinterlace: true, allowsPiP: true)
        await waitUntil { store.playbackState == .playing }

        store.handleAppDidEnterBackground()
        #expect(!avMock.events.contains("startPiP"))
        #expect(store.playbackState == .playing)
    }

    private func makeRadioChannel(serverID: UUID, streamID: Int, name: String) -> MatchedChannel {
        let snapshot = LiveChannelSnapshot(
            id: "\(serverID.uuidString):\(streamID)",
            serverID: serverID,
            streamID: streamID,
            name: name,
            normalizedName: name,
            canonicalNetworkID: nil,
            region: .uk,
            resolutionTier: .unknown,
            fpsHint: nil,
            isRaw: false,
            isBackup: false,
            isEventChannel: false,
            categoryID: "9",
            categoryName: "Radio",
            epgChannelID: "",
            iconURL: "",
            isFavorite: false,
            isRadio: true
        )
        return MatchedChannel(
            id: "radio:\(streamID)",
            channel: snapshot,
            serverName: "Main IPTV",
            serverColorToken: .blue,
            preferredFormat: .m3u8,
            matchTier: .networkMatch,
            matchReason: "Sports Radio",
            score: 100
        )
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
