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

    @Test("Silently retries recoverable initial connect once without reconnecting banner then fails and suggests next healthy channel")
    func retriesAndSelectsNextHealthyChannel() async throws {
        let mock = MockPlaybackEngine()
        mock.autoEmitPlayingOnLoad = false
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
        await waitUntil { mock.loadedRequests.count == 1 }

        // First initial connect failure triggers one silent retry while staying in .connecting.
        store.engineDidFail(message: "Simulated stream error", recoverable: true)
        await waitUntil { mock.loadedRequests.count == 2 }
        #expect(store.playbackState == .connecting)

        // Second initial failure finishes without escalating to .reconnecting.
        store.engineDidFail(message: "Simulated stream error", recoverable: true)
        await waitUntil {
            if case .failed = store.playbackState {
                return true
            }
            return false
        }

        #expect(mock.loadedRequests.count == 2)
        #expect(store.playbackState == .failed("Simulated stream error", kind: .general))
        #expect(store.healthTracker.isRecentlyFailed(ch1.channel.id))

        mock.autoEmitPlayingOnLoad = true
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

    @Test("Times out hung stream without retrying on initial connect and stops active engine")
    func timesOutHungStreamAndStopsEngine() async throws {
        let mock = MockPlaybackEngine()
        mock.autoEmitPlayingOnLoad = false
        let store = PlayerStore(
            initialEngineType: .vlc,
            sameServerTeardownDelay: .zero,
            reconnectDelays: [.zero, .zero],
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
            store.playbackState == .failed("Stream server didn't respond in time.", kind: .timedOut)
                && mock.events.last == "stop"
        }

        #expect(store.playbackState == .failed("Stream server didn't respond in time.", kind: .timedOut))
        #expect(mock.loadedRequests.count == 1)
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
            message: "Geo-blocked in your region.",
            isRecoverable: false
        ))

        let plain403 = StreamFailureClassifier.classifyHTTPStatus(
            403,
            fallbackMessage: "Stream failed"
        )
        #expect(plain403 == StreamFailureDiagnosis(
            kind: .geoBlocked,
            message: "Access denied (HTTP 403). Likely geo-blocked or expired.",
            isRecoverable: false
        ))

        let status451 = StreamFailureClassifier.classifyHTTPStatus(451, fallbackMessage: "Stream failed")
        #expect(status451 == StreamFailureDiagnosis(
            kind: .geoBlocked,
            message: "Geo-blocked in your region.",
            isRecoverable: false
        ))

        let status204 = StreamFailureClassifier.classifyHTTPStatus(204, fallbackMessage: "Stream failed")
        #expect(status204 == StreamFailureDiagnosis(
            kind: .geoBlocked,
            message: "Blacked out or restricted in your region.",
            isRecoverable: false
        ))

        let status404 = StreamFailureClassifier.classifyHTTPStatus(404, fallbackMessage: "Stream failed")
        #expect(status404 == StreamFailureDiagnosis(
            kind: .unavailable,
            message: "Channel is offline or removed (HTTP 404).",
            isRecoverable: false
        ))

        let status401 = StreamFailureClassifier.classifyHTTPStatus(401, fallbackMessage: "Stream failed")
        #expect(status401 == StreamFailureDiagnosis(
            kind: .unavailable,
            message: "Server rejected login credentials (HTTP 401).",
            isRecoverable: false
        ))

        let status402 = StreamFailureClassifier.classifyHTTPStatus(402, fallbackMessage: "Stream failed")
        #expect(status402 == StreamFailureDiagnosis(
            kind: .unavailable,
            message: "Provider account inactive or limit reached (HTTP 402).",
            isRecoverable: false
        ))

        let status429 = StreamFailureClassifier.classifyHTTPStatus(429, fallbackMessage: "Stream failed")
        #expect(status429 == StreamFailureDiagnosis(
            kind: .unavailable,
            message: "Too many connections or requests (HTTP 429).",
            isRecoverable: false
        ))

        let status500 = StreamFailureClassifier.classifyHTTPStatus(500, fallbackMessage: "Stream failed")
        #expect(status500 == StreamFailureDiagnosis(
            kind: .unavailable,
            message: "Server error (HTTP 500).",
            isRecoverable: false
        ))

        let status502 = StreamFailureClassifier.classifyHTTPStatus(502, fallbackMessage: "Stream failed")
        #expect(status502 == StreamFailureDiagnosis(
            kind: .unavailable,
            message: "Upstream source unreachable (HTTP 502).",
            isRecoverable: false
        ))

        let status503 = StreamFailureClassifier.classifyHTTPStatus(503, fallbackMessage: "Temp unavailable")
        #expect(status503 == StreamFailureDiagnosis(
            kind: .unavailable,
            message: "Server temporarily overloaded (HTTP 503).",
            isRecoverable: false
        ))

        let status504 = StreamFailureClassifier.classifyHTTPStatus(504, fallbackMessage: "Stream failed")
        #expect(status504 == StreamFailureDiagnosis(
            kind: .unavailable,
            message: "Upstream source unreachable (HTTP 504).",
            isRecoverable: false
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
            store.playbackState == .failed("Stream stalled while buffering.", kind: .general)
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

        mock.failRemainingCount = 0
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

    @Test("Mid-stream reconnect advances past brief playing blips instead of looping at 1/2")
    func midStreamReconnectAdvancesAndDoesNotLoopOnBriefPlayingBlip() async {
        let mock = MockPlaybackEngine()
        mock.autoEmitPlayingOnLoad = false
        let store = PlayerStore(
            initialEngineType: .vlc,
            sameServerTeardownDelay: .zero,
            reconnectDelays: [.zero, .zero],
            stablePlaybackResetDelay: .seconds(5),
            failureClassifier: { _, message, _, _ in
                StreamFailureDiagnosis(kind: .general, message: message, isRecoverable: true)
            },
            engineFactory: { _ in mock }
        )

        let server = makeServer()
        let ch1 = makeMatchedChannel(serverID: server.id, streamID: 850, name: "Flaky Stream")

        store.zap(to: ch1, server: server, engineType: .vlc, autoDeinterlace: true, allowsPiP: true)
        await waitUntil { mock.loadedRequests.count == 1 }
        store.engineDidUpdateState(.playing)
        #expect(store.playbackState == .playing)

        // First drop enters 1/2.
        store.engineDidFail(message: "Mid-stream drop", recoverable: true)
        await waitUntil {
            store.playbackState == .reconnecting(attempt: 1, maxAttempts: 2)
                && mock.loadedRequests.count == 2
        }
        #expect(store.playbackState == .reconnecting(attempt: 1, maxAttempts: 2))

        // Brief playing blip and buffering must not reset reconnectAttempt immediately.
        store.engineDidUpdateState(.playing)
        #expect(store.playbackState == .playing)
        store.engineDidUpdateState(.buffering)
        #expect(store.playbackState == .buffering)

        // Second drop advances to 2/2 instead of sticking at 1/2.
        store.engineDidFail(message: "Dropped again", recoverable: true)
        await waitUntil {
            store.playbackState == .reconnecting(attempt: 2, maxAttempts: 2)
                && mock.loadedRequests.count == 3
        }
        #expect(store.playbackState == .reconnecting(attempt: 2, maxAttempts: 2))

        // Another brief playing blip before third drop reaches terminal .failed state.
        store.engineDidUpdateState(.playing)
        store.engineDidFail(message: "Dropped third time", recoverable: true)
        await waitUntil {
            if case .failed = store.playbackState {
                return true
            }
            return false
        }

        if case .failed(_, let kind) = store.playbackState {
            #expect(kind == .general)
        } else {
            Issue.record("Expected terminal failure after exhausting reconnect attempts")
        }
        #expect(mock.loadedRequests.count == 3)
    }

    @Test("Sustained playback longer than stable delay resets reconnect counter")
    func sustainedPlaybackResetsReconnectCounter() async {
        let mock = MockPlaybackEngine()
        mock.autoEmitPlayingOnLoad = false
        let store = PlayerStore(
            initialEngineType: .vlc,
            sameServerTeardownDelay: .zero,
            reconnectDelays: [.zero],
            stablePlaybackResetDelay: .milliseconds(30),
            failureClassifier: { _, message, _, _ in
                StreamFailureDiagnosis(kind: .general, message: message, isRecoverable: true)
            },
            engineFactory: { _ in mock }
        )

        let server = makeServer()
        let ch1 = makeMatchedChannel(serverID: server.id, streamID: 851, name: "Recovering Stream")

        store.zap(to: ch1, server: server, engineType: .vlc, autoDeinterlace: true, allowsPiP: true)
        await waitUntil { mock.loadedRequests.count == 1 }
        store.engineDidUpdateState(.playing)

        store.engineDidFail(message: "Transient drop", recoverable: true)
        await waitUntil {
            store.playbackState == .reconnecting(attempt: 1, maxAttempts: 1)
                && mock.loadedRequests.count == 2
        }

        store.engineDidUpdateState(.playing)
        try? await Task.sleep(for: .milliseconds(60))

        store.engineDidFail(message: "Later drop", recoverable: true)
        await waitUntil {
            store.playbackState == .reconnecting(attempt: 1, maxAttempts: 1)
                && mock.loadedRequests.count == 3
        }
        #expect(store.playbackState == .reconnecting(attempt: 1, maxAttempts: 1))

        store.engineDidUpdateState(.playing)
        #expect(store.playbackState == .playing)
    }

    @Test("Classifies network errors and invalid 200 OK stream responses")
    func classifiesNetworkErrorsAndInvalidSuccessBodies() {
        #expect(
            StreamFailureClassifier.classifyNetworkError(
                URLError(.cannotFindHost),
                fallbackMessage: "Fallback"
            ) == StreamFailureDiagnosis(
                kind: .unavailable,
                message: "Stream host not found (DNS error).",
                isRecoverable: false
            )
        )
        #expect(
            StreamFailureClassifier.classifyNetworkError(
                URLError(.dnsLookupFailed),
                fallbackMessage: "Fallback"
            ) == StreamFailureDiagnosis(
                kind: .unavailable,
                message: "Stream host not found (DNS error).",
                isRecoverable: false
            )
        )
        #expect(
            StreamFailureClassifier.classifyNetworkError(
                URLError(.cannotConnectToHost),
                fallbackMessage: "Fallback"
            ) == StreamFailureDiagnosis(
                kind: .unavailable,
                message: "Could not reach stream server.",
                isRecoverable: false
            )
        )
        #expect(
            StreamFailureClassifier.classifyNetworkError(
                URLError(.serverCertificateUntrusted),
                fallbackMessage: "Fallback"
            ) == StreamFailureDiagnosis(
                kind: .unavailable,
                message: "Secure connection (TLS) failed.",
                isRecoverable: false
            )
        )
        #expect(
            StreamFailureClassifier.classifyNetworkError(
                URLError(.notConnectedToInternet),
                fallbackMessage: "Fallback"
            ) == StreamFailureDiagnosis(
                kind: .unavailable,
                message: "No internet connection.",
                isRecoverable: false
            )
        )
        #expect(
            StreamFailureClassifier.classifyNetworkError(
                URLError(.timedOut),
                fallbackMessage: "Fallback"
            ) == StreamFailureDiagnosis(
                kind: .timedOut,
                message: "Stream server didn't respond in time.",
                isRecoverable: false
            )
        )
        #expect(
            StreamFailureClassifier.classifyNetworkError(
                URLError(.badURL),
                fallbackMessage: "Fallback"
            ) == StreamFailureDiagnosis(
                kind: .unavailable,
                message: "Invalid stream URL.",
                isRecoverable: false
            )
        )
        #expect(
            StreamFailureClassifier.classifyNetworkError(
                URLError(.networkConnectionLost),
                fallbackMessage: "Fallback"
            ) == StreamFailureDiagnosis(
                kind: .general,
                message: "Connection dropped by server.",
                isRecoverable: true
            )
        )

        #expect(
            StreamFailureClassifier.classifySuccessResponse(
                contentType: "text/html",
                pathExtension: "",
                contentLengthHeader: nil,
                bodyData: Data("<html><body>Oops</body></html>".utf8),
                fallbackMessage: "Fallback"
            ) == StreamFailureDiagnosis(
                kind: .unavailable,
                message: "Server returned a web page instead of video.",
                isRecoverable: false
            )
        )
        #expect(
            StreamFailureClassifier.classifySuccessResponse(
                contentType: "text/html",
                pathExtension: "",
                contentLengthHeader: nil,
                bodyData: Data("<html>Not available in your country</html>".utf8),
                fallbackMessage: "Fallback"
            ) == StreamFailureDiagnosis(
                kind: .geoBlocked,
                message: "Geo-blocked in your region.",
                isRecoverable: false
            )
        )
        #expect(
            StreamFailureClassifier.classifySuccessResponse(
                contentType: "video/mp2t",
                pathExtension: "ts",
                contentLengthHeader: "0",
                bodyData: Data(),
                fallbackMessage: "Fallback"
            ) == StreamFailureDiagnosis(
                kind: .unavailable,
                message: "Channel returned an empty stream.",
                isRecoverable: false
            )
        )
        #expect(
            StreamFailureClassifier.classifySuccessResponse(
                contentType: "video/mp2t",
                pathExtension: "ts",
                contentLengthHeader: "0",
                bodyData: nil,
                fallbackMessage: "Fallback"
            ) == StreamFailureDiagnosis(
                kind: .unavailable,
                message: "Channel returned an empty stream.",
                isRecoverable: false
            )
        )
        #expect(
            StreamFailureClassifier.classifySuccessResponse(
                contentType: "application/vnd.apple.mpegurl",
                pathExtension: "m3u8",
                contentLengthHeader: nil,
                bodyData: Data("channel offline".utf8),
                fallbackMessage: "Fallback"
            ) == StreamFailureDiagnosis(
                kind: .unavailable,
                message: "Invalid or offline stream playlist.",
                isRecoverable: false
            )
        )
        #expect(
            StreamFailureClassifier.classifySuccessResponse(
                contentType: "application/json",
                pathExtension: "",
                contentLengthHeader: nil,
                bodyData: Data("{\"error\":\"offline\"}".utf8),
                fallbackMessage: "Fallback"
            ) == StreamFailureDiagnosis(
                kind: .unavailable,
                message: "Server returned an error instead of video.",
                isRecoverable: false
            )
        )
        #expect(
            StreamFailureClassifier.classifySuccessResponse(
                contentType: "application/vnd.apple.mpegurl",
                pathExtension: "m3u8",
                contentLengthHeader: nil,
                bodyData: Data("#EXTM3U\n#EXTINF:-1,\nseg.ts\n".utf8),
                fallbackMessage: "Fallback"
            ) == nil
        )
        #expect(
            StreamFailureClassifier.classifySuccessResponse(
                contentType: "",
                pathExtension: "",
                contentLengthHeader: nil,
                bodyData: Data([0x47, 0x40, 0x00, 0xFF, 0xFE]),
                fallbackMessage: "Fallback"
            ) == nil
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
