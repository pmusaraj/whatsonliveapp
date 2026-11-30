import Foundation
import Testing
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
        #expect(vlcMock.loadedRequests.first?.allowsPiP == false)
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
