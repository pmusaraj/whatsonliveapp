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
            failureClassifier: { _, message, _, _ in
                StreamFailureDiagnosis(kind: .general, message: message, isRecoverable: true)
            },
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

    @Test("Fast-fails geo-blocked stream without retrying and tears down active engine")
    func fastFailsGeoBlockedStreamWithoutRetrying() async throws {
        let mock = MockPlaybackEngine()
        mock.failRemainingCount = 1
        let store = PlayerStore(
            initialEngineType: .vlc,
            sameServerTeardownDelay: .zero,
            reconnectDelays: [.zero, .zero],
            failureClassifier: { _, _, _, _ in
                StreamFailureDiagnosis(
                    kind: .geoBlocked,
                    message: "This channel is geo-blocked in your region.",
                    isRecoverable: false
                )
            },
            engineFactory: { _ in mock }
        )

        let server = makeServer()
        let ch1 = makeMatchedChannel(serverID: server.id, streamID: 501, name: "BBC Two (UK)")

        store.zap(to: ch1, server: server, engineType: .vlc, autoDeinterlace: true, allowsPiP: true)
        await waitUntil {
            store.playbackState == .failed("This channel is geo-blocked in your region.", kind: .geoBlocked)
                && mock.events.last == "stop"
        }

        #expect(store.playbackState == .failed("This channel is geo-blocked in your region.", kind: .geoBlocked))
        #expect(mock.loadedRequests.count == 1)
        #expect(mock.events.last == "stop")
        #expect(store.healthTracker.isRecentlyFailed(ch1.channel.id))
    }

    @Test("Times out hung stream and stops active engine")
    func timesOutHungStreamAndStopsEngine() async throws {
        let mock = MockPlaybackEngine()
        mock.autoEmitPlayingOnLoad = false
        let store = PlayerStore(
            initialEngineType: .vlc,
            sameServerTeardownDelay: .zero,
            reconnectDelays: [],
            connectTimeout: .milliseconds(40),
            failureClassifier: { _, message, _, _ in
                StreamFailureDiagnosis(kind: .general, message: message, isRecoverable: true)
            },
            engineFactory: { _ in mock }
        )

        let server = makeServer()
        let ch1 = makeMatchedChannel(serverID: server.id, streamID: 601, name: "Hung Feed")

        store.zap(to: ch1, server: server, engineType: .vlc, autoDeinterlace: true, allowsPiP: true)
        await waitUntil {
            store.playbackState == .failed("Connection timed out.", kind: .timedOut)
                && mock.events.last == "stop"
        }

        #expect(store.playbackState == .failed("Connection timed out.", kind: .timedOut))
        #expect(mock.events.last == "stop")
        #expect(store.healthTracker.isRecentlyFailed(ch1.channel.id))
    }

    @Test("Classifies geo-blocked and unavailable HTTP statuses and parses HLS media URIs")
    func classifiesGeoBlockedAndUnavailableHTTPStatusesAndParsesHLS() {
        let explicitGeo403 = StreamFailureClassifier.classifyHTTPStatus(
            403,
            responseSnippet: "geofence:blocked",
            categoryName: "Regional (Geo-blocked)",
            channelName: "BBC Two (UK)",
            fallbackMessage: "Stream failed"
        )
        #expect(explicitGeo403 == StreamFailureDiagnosis(
            kind: .geoBlocked,
            message: "This channel is geo-blocked in your region.",
            isRecoverable: false
        ))

        let plain403 = StreamFailureClassifier.classifyHTTPStatus(
            403,
            fallbackMessage: "Stream failed"
        )
        #expect(plain403 == StreamFailureDiagnosis(
            kind: .geoBlocked,
            message: "Access denied (HTTP 403). This channel may be geo-blocked in your region.",
            isRecoverable: false
        ))

        let status451 = StreamFailureClassifier.classifyHTTPStatus(451, fallbackMessage: "Stream failed")
        #expect(status451.kind == .geoBlocked)
        #expect(!status451.isRecoverable)

        let status204 = StreamFailureClassifier.classifyHTTPStatus(204, fallbackMessage: "Stream failed")
        #expect(status204.kind == .geoBlocked)
        #expect(!status204.isRecoverable)

        let status404 = StreamFailureClassifier.classifyHTTPStatus(404, fallbackMessage: "Stream failed")
        #expect(status404.kind == .unavailable)
        #expect(!status404.isRecoverable)

        let status401 = StreamFailureClassifier.classifyHTTPStatus(401, fallbackMessage: "Stream failed")
        #expect(status401.kind == .unavailable)
        #expect(!status401.isRecoverable)

        let status503 = StreamFailureClassifier.classifyHTTPStatus(503, fallbackMessage: "Temp unavailable")
        #expect(status503 == StreamFailureDiagnosis(
            kind: .general,
            message: "Temp unavailable",
            isRecoverable: true
        ))

        #expect(StreamFailureClassifier.isGeoBlockedHint(categoryName: "Regional (Geo-blocked)", channelName: "BBC One"))
        #expect(StreamFailureClassifier.isGeoBlockedHint(categoryName: "News", channelName: "Channel (Geoblocked)"))
        #expect(!StreamFailureClassifier.isGeoBlockedHint(categoryName: "Sports", channelName: "Sky Sports 1"))

        let baseURL = URL(string: "https://cdn.example.com/live/master.m3u8")!
        let relativeManifest = """
        #EXTM3U
        #EXT-X-STREAM-INF:BANDWIDTH=1200000
        variant/chunklist.m3u8
        """
        #expect(
            StreamFailureClassifier.parseFirstHLSMediaURI(from: relativeManifest, baseURL: baseURL)
                == URL(string: "https://cdn.example.com/live/variant/chunklist.m3u8")!
        )

        let absoluteManifest = """
        #EXTM3U
        #EXTINF:4.0,
        https://edge.example.com/seg01.ts
        """
        #expect(
            StreamFailureClassifier.parseFirstHLSMediaURI(from: absoluteManifest, baseURL: baseURL)
                == URL(string: "https://edge.example.com/seg01.ts")!
        )

        #expect(StreamFailureClassifier.parseFirstHLSMediaURI(from: "<html>403 Forbidden</html>", baseURL: baseURL) == nil)
    }

    @Test("Triggers stall timeout on mid-stream buffering and tears down active engine before failure diagnosis probe")
    func midStreamBufferingTimesOutAndTearsDownBeforeProbe() async {
        @MainActor final class ProbeState {
            var eventsSeenDuringProbe: [String] = []
            var stoppedBeforeProbe = false
        }

        let probeState = ProbeState()
        let mock = MockPlaybackEngine(engineType: .vlc)
        let store = PlayerStore(
            initialEngineType: .vlc,
            sameServerTeardownDelay: .zero,
            reconnectDelays: [],
            connectTimeout: .seconds(5),
            stallTimeout: .milliseconds(45),
            failureClassifier: { _, message, _, _ in
                await MainActor.run {
                    probeState.eventsSeenDuringProbe = mock.events
                }
                return StreamFailureDiagnosis(kind: .general, message: message, isRecoverable: true)
            },
            engineFactory: { _ in mock }
        )

        let server = makeServer()
        let ch1 = makeMatchedChannel(serverID: server.id, streamID: 701, name: "Sky Sports 1")
        store.zap(to: ch1, server: server, engineType: .vlc, autoDeinterlace: true, allowsPiP: true)
        await waitUntil { store.playbackState == .playing }

        // Mid-stream buffering longer than stallTimeout tears down and invokes classifier with engine stopped.
        store.engineDidUpdateState(.buffering)
        #expect(store.playbackState == .buffering)

        await waitUntil {
            store.playbackState == .failed("Stream stalled.", kind: .general)
        }
        #expect(probeState.eventsSeenDuringProbe.last == "stop")
        #expect(mock.events.last == "stop")

        // Recoverable engineDidFail also stops engine before probing failureClassifier.
        let mock2 = MockPlaybackEngine(engineType: .vlc)
        let store2 = PlayerStore(
            initialEngineType: .vlc,
            sameServerTeardownDelay: .zero,
            reconnectDelays: [],
            failureClassifier: { _, message, _, _ in
                await MainActor.run {
                    probeState.stoppedBeforeProbe = mock2.events.last == "stop"
                }
                return StreamFailureDiagnosis(kind: .general, message: message, isRecoverable: true)
            },
            engineFactory: { _ in mock2 }
        )
        store2.zap(to: ch1, server: server, engineType: .vlc, autoDeinterlace: true, allowsPiP: true)
        await waitUntil { store2.playbackState == .playing }

        store2.engineDidFail(message: "Mid-stream drop", recoverable: true)
        await waitUntil {
            if case .failed = store2.playbackState {
                return true
            }
            return false
        }
        #expect(probeState.stoppedBeforeProbe)
    }

    @Test("Tears down previous playing channel when zapping to invalid URL and preserves deinterlace toggle across reconnect")
    func invalidURLStopsPriorPlaybackAndDeinterlacePersistsAcrossReconnect() async {
        let mock = MockPlaybackEngine(engineType: .vlc)
        let store = PlayerStore(
            initialEngineType: .vlc,
            sameServerTeardownDelay: .zero,
            reconnectDelays: [.zero],
            failureClassifier: { _, message, _, _ in
                StreamFailureDiagnosis(kind: .general, message: message, isRecoverable: true)
            },
            engineFactory: { _ in mock }
        )

        let server = makeServer()
        let ch1 = makeMatchedChannel(serverID: server.id, streamID: 801, name: "TNT Sports 1")
        store.zap(to: ch1, server: server, engineType: .vlc, autoDeinterlace: true, allowsPiP: true)
        await waitUntil { store.playbackState == .playing }

        store.toggleDeinterlace()
        #expect(!store.isDeinterlaceEnabled)

        mock.failRemainingCount = 1
        store.engineDidFail(message: "Transient drop", recoverable: true)
        await waitUntil { mock.loadedRequests.count == 2 && store.playbackState == .playing }
        #expect(mock.loadedRequests.last?.autoDeinterlace == false)

        // Zapping to a channel with an unresolvable stream URL stops the prior active stream cleanly.
        let badM3U = ServerSummary(
            id: UUID(),
            name: "Bad M3U",
            colorToken: .blue,
            preferredFormat: .auto,
            baseURL: "https://example.com/playlist.m3u",
            username: "",
            password: "",
            userAgent: "",
            sourceKind: .m3u
        )
        let badChannel = makeMatchedChannel(serverID: badM3U.id, streamID: 802, name: "Broken Entry")
        let stopsBefore = mock.events.filter { $0 == "stop" }.count

        store.zap(to: badChannel, server: badM3U, engineType: .vlc, autoDeinterlace: true, allowsPiP: true)
        await waitUntil { mock.events.filter { $0 == "stop" }.count > stopsBefore }

        if case .failed = store.playbackState {
            #expect(mock.events.last == "stop")
        } else {
            Issue.record("Expected failed state on invalid URL zap")
        }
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
