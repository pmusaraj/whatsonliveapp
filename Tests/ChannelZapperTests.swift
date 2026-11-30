import Foundation
import Testing
@testable import WhatsOnLive

@Suite("ChannelZapper")
@MainActor
struct ChannelZapperTests {
    private func makeServer(id: UUID = UUID()) -> ServerSummary {
        ServerSummary(
            id: id,
            name: "Main IPTV",
            colorToken: .blue,
            preferredFormat: .ts,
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
            preferredFormat: .ts,
            matchTier: .networkMatch,
            matchReason: "UK broadcast",
            score: 80
        )
    }

    @Test("Always tears down active stream before loading the next channel")
    func tearsDownBeforeLoadingNextChannel() async throws {
        let mock = MockPlaybackEngine()
        mock.teardownDelay = .milliseconds(10)
        let store = PlayerStore(
            initialEngineType: .vlc,
            sameServerTeardownDelay: .zero,
            reconnectDelays: [],
            engineFactory: { _ in mock }
        )

        let server = makeServer()
        let ch1 = makeMatchedChannel(serverID: server.id, streamID: 101, name: "Sky Sports 1")
        let ch2 = makeMatchedChannel(serverID: server.id, streamID: 102, name: "TNT Sports 1")

        store.zap(to: ch1, server: server, engineType: .vlc, autoDeinterlace: true, allowsPiP: true)
        await waitUntil { store.playbackState == .playing && store.activeChannel?.channel.streamID == 101 }

        store.zap(to: ch2, server: server, engineType: .vlc, autoDeinterlace: true, allowsPiP: true)
        await waitUntil { store.playbackState == .playing && store.activeChannel?.channel.streamID == 102 }

        #expect(mock.events == ["stop", "load(101.ts)", "stop", "load(102.ts)"])
        #expect(store.activeChannel?.channel.streamID == 102)
        #expect(store.playbackState == .playing)
    }

    @Test("Rapid zapping cancels intermediate channel and loads only final selection")
    func cancelsIntermediateRapidZaps() async throws {
        let mock = MockPlaybackEngine()
        mock.teardownDelay = .milliseconds(25)
        let store = PlayerStore(
            initialEngineType: .vlc,
            sameServerTeardownDelay: .zero,
            reconnectDelays: [],
            engineFactory: { _ in mock }
        )

        let server = makeServer()
        let ch1 = makeMatchedChannel(serverID: server.id, streamID: 201, name: "Feed 1")
        let ch2 = makeMatchedChannel(serverID: server.id, streamID: 202, name: "Feed 2")
        let ch3 = makeMatchedChannel(serverID: server.id, streamID: 203, name: "Feed 3")

        store.zap(to: ch1, server: server, engineType: .vlc, autoDeinterlace: true, allowsPiP: true)
        store.zap(to: ch2, server: server, engineType: .vlc, autoDeinterlace: true, allowsPiP: true)
        store.zap(to: ch3, server: server, engineType: .vlc, autoDeinterlace: true, allowsPiP: true)

        await waitUntil { store.playbackState == .playing && store.activeChannel?.channel.streamID == 203 }

        #expect(mock.loadedRequests.map(\.url.lastPathComponent) == ["203.ts"])
        #expect(store.activeChannel?.channel.streamID == 203)
    }

    @Test("Retries recoverable failures then marks channel failed and suggests next healthy channel")
    func retriesAndSelectsNextHealthyChannel() async throws {
        let mock = MockPlaybackEngine()
        mock.failRemainingCount = 3
        let store = PlayerStore(
            initialEngineType: .vlc,
            sameServerTeardownDelay: .zero,
            reconnectDelays: [.zero, .zero],
            engineFactory: { _ in mock }
        )

        let server = makeServer()
        let ch1 = makeMatchedChannel(serverID: server.id, streamID: 301, name: "Broken Feed")
        let ch2 = makeMatchedChannel(serverID: server.id, streamID: 302, name: "Backup Feed")

        store.zap(to: ch1, server: server, engineType: .vlc, autoDeinterlace: true, allowsPiP: true)
        await waitUntil {
            if case .failed = store.playbackState {
                return true
            }
            return false
        }

        #expect(mock.loadedRequests.count == 3)
        #expect(store.healthTracker.isRecentlyFailed(ch1.channel.id))

        store.zapToNextHealthyChannel(
            in: [ch1, ch2],
            serversByID: [server.id: server],
            engineType: .vlc,
            autoDeinterlace: true,
            allowsPiP: true
        )
        await waitUntil { store.playbackState == .playing && store.activeChannel?.channel.streamID == 302 }

        #expect(store.activeChannel?.channel.streamID == 302)
        #expect(store.playbackState == .playing)
    }

    @Test("Clears busy state on playing, deduplicates identical states, and exits fullscreen on stop")
    func clearsLoadingStateAndExitsFullscreenOnStop() async throws {
        let mock = MockPlaybackEngine()
        mock.autoEmitPlayingOnLoad = false
        let store = PlayerStore(
            initialEngineType: .vlc,
            sameServerTeardownDelay: .zero,
            reconnectDelays: [],
            engineFactory: { _ in mock }
        )

        let server = makeServer()
        let ch1 = makeMatchedChannel(serverID: server.id, streamID: 401, name: "beIN Sports 1")

        store.zap(to: ch1, server: server, engineType: .vlc, autoDeinterlace: true, allowsPiP: true)
        await waitUntil { !mock.loadedRequests.isEmpty }

        #expect(store.playbackState == .connecting)
        #expect(store.playbackState.isBusy)

        store.engineDidUpdateState(.buffering)
        #expect(store.playbackState == .buffering)
        #expect(store.playbackState.isBusy)

        store.engineDidUpdateState(.playing)
        #expect(store.playbackState == .playing)
        #expect(!store.playbackState.isBusy)

        store.engineDidUpdateState(.playing)
        #expect(store.playbackState == .playing)

        store.isFullscreen = true
        store.stop()
        #expect(!store.isFullscreen)
        #expect(store.playbackState == .idle)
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
