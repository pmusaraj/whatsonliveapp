import Foundation
import Testing
@testable import WhatsOnLive

private final class LiveFirstMockURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var handler: (@Sendable (URLRequest) throws -> (HTTPURLResponse, Data))?

    override class func canInit(with request: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }

        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

@Suite("LiveFirstMatching", .serialized)
@MainActor
struct LiveFirstMatchingTests {
    private func makeSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [LiveFirstMockURLProtocol.self]
        return URLSession(configuration: config)
    }

    private func makeServer() -> ServerSummary {
        ServerSummary(
            id: UUID(),
            name: "Main IPTV",
            colorToken: .blue,
            preferredFormat: .auto,
            baseURL: "http://panel.example.com:8080",
            username: "user",
            password: "pass",
            userAgent: ""
        )
    }

    private func makeChannel(
        serverID: UUID,
        streamID: Int,
        name: String,
        epgID: String,
        region: BroadcastRegion
    ) -> LiveChannelSnapshot {
        let norm = ChannelNormalizer.normalize(name: name, categoryName: "Sports", hintRegion: region)
        return LiveChannelSnapshot(
            id: "\(serverID.uuidString):\(streamID)",
            serverID: serverID,
            streamID: streamID,
            name: name,
            normalizedName: norm.cleanedName,
            canonicalNetworkID: norm.canonicalNetworkID,
            region: region,
            resolutionTier: norm.resolutionTier,
            fpsHint: norm.fpsHint,
            isRaw: norm.isRaw,
            isBackup: norm.isBackup,
            isEventChannel: norm.isEventChannel,
            categoryID: "1",
            categoryName: "Sports",
            epgChannelID: epgID,
            iconURL: "",
            isFavorite: false
        )
    }

    private func installFeedMock(
        now: Date,
        picksJSON: String,
        liveSportsJSON: String
    ) {
        let iso = ISO8601DateFormatter()
        _ = iso.string(from: now)
        let aliasesData = Data(#"{"aliases":[]}"#.utf8)
        let picksData = Data(picksJSON.utf8)
        let liveData = Data(liveSportsJSON.utf8)

        LiveFirstMockURLProtocol.handler = { request in
            let url = try #require(request.url)
            let response = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            switch url.lastPathComponent {
            case "channel-aliases.json":
                return (response, aliasesData)
            case "editors-picks.json":
                return (response, picksData)
            case "live-sports.json":
                return (response, liveData)
            default:
                return (response, Data(#"{"generatedAt":"2026-12-03T00:00:00Z","picks":[]}"#.utf8))
            }
        }
    }

    private func pickJSON(
        id: String,
        title: String,
        startAt: Date,
        endAt: Date,
        country: String,
        channelID: String,
        channelName: String
    ) -> String {
        let iso = ISO8601DateFormatter()
        let start = iso.string(from: startAt)
        let end = iso.string(from: endAt)
        return """
        {
          "id": "\(id)",
          "title": "\(title)",
          "sportType": "Football",
          "competition": "League",
          "startAt": "\(start)",
          "endAt": "\(end)",
          "channels": [
            {
              "country": "\(country)",
              "channelId": "\(channelID)",
              "channelName": "\(channelName)",
              "startAt": "\(start)",
              "endAt": "\(end)"
            }
          ]
        }
        """
    }

    @Test("Matches visible live section picks first and queues remaining events afterward")
    func prioritizesLiveEditorsPicksThenQueuesUpcoming() async throws {
        let now = Date.now
        let iso = ISO8601DateFormatter()
        let generatedAt = iso.string(from: now)

        let liveStart = now.addingTimeInterval(-900)
        let liveEnd = now.addingTimeInterval(3600)
        let upcomingStart = now.addingTimeInterval(7200)
        let upcomingEnd = now.addingTimeInterval(14_400)

        let livePickMatched = pickJSON(
            id: "live-pick-1",
            title: "Arsenal vs Liverpool",
            startAt: liveStart,
            endAt: liveEnd,
            country: "UK",
            channelID: "SkySportsPL.uk",
            channelName: "Sky Sports Premier League"
        )
        let livePickNoMatch = pickJSON(
            id: "live-pick-no-match",
            title: "PSG vs Lyon",
            startAt: liveStart,
            endAt: liveEnd,
            country: "FR",
            channelID: "Ligue1Plus.fr",
            channelName: "Ligue 1 Plus"
        )
        let upcomingPick = pickJSON(
            id: "upcoming-pick-1",
            title: "Real Madrid vs Barcelona",
            startAt: upcomingStart,
            endAt: upcomingEnd,
            country: "UK",
            channelID: "SkySportsPL.uk",
            channelName: "Sky Sports Premier League"
        )
        let liveNonPick = pickJSON(
            id: "live-other-1",
            title: "Celtics vs Lakers",
            startAt: liveStart,
            endAt: liveEnd,
            country: "UK",
            channelID: "SkySportsPL.uk",
            channelName: "Sky Sports Premier League"
        )

        installFeedMock(
            now: now,
            picksJSON: """
            {
              "generatedAt": "\(generatedAt)",
              "picks": [\(livePickMatched), \(livePickNoMatch), \(upcomingPick)]
            }
            """,
            liveSportsJSON: """
            {
              "generatedAt": "\(generatedAt)",
              "picks": [\(liveNonPick)]
            }
            """
        )
        defer { LiveFirstMockURLProtocol.handler = nil }

        let server = makeServer()
        let skyChannel = makeChannel(
            serverID: server.id,
            streamID: 101,
            name: "UK| Sky Sports Premier League FHD",
            epgID: "SkySportsPL.uk",
            region: .uk
        )

        let store = SportsGridStore(feedClient: HeyWhatsOnClient(session: makeSession()))
        await store.refreshFeed(
            forceRefresh: false,
            channels: [skyChannel],
            serversByID: [server.id: server],
            preferredRegions: [.uk],
            prioritizeLiveEvents: true,
            homeFilter: .editorsPicks,
            now: now
        )

        #expect(!store.matchedChannels(for: "live-pick-1").isEmpty)
        #expect(store.matchedChannels(for: "live-pick-no-match").isEmpty)
        #expect(store.matchedChannels(for: "upcoming-pick-1").isEmpty)
        #expect(store.matchedChannels(for: "live-other-1").isEmpty)

        #expect(store.resolvedEventIDs == Set(["live-pick-1", "live-pick-no-match"]))
        #expect(!store.isResolvingChannels(for: "live-pick-1"))
        #expect(!store.isResolvingChannels(for: "live-pick-no-match"))
        #expect(store.isResolvingChannels(for: "upcoming-pick-1"))
        #expect(store.isResolvingChannels(for: "live-other-1"))
        #expect(!store.isMatchingChannels)
        #expect(store.isMatchingUpcomingChannels)

        await store.waitForPendingUpcomingMatch()

        #expect(!store.matchedChannels(for: "live-pick-1").isEmpty)
        #expect(!store.matchedChannels(for: "live-other-1").isEmpty)
        #expect(!store.matchedChannels(for: "upcoming-pick-1").isEmpty)
        #expect(!store.isMatchingUpcomingChannels)
        #expect(store.hasCompletedInitialMatch)
        #expect(!store.isResolvingChannels)
        #expect(!store.isResolvingChannels(for: "upcoming-pick-1"))
    }

    @Test("Falls back to single pass when home filter has no live section")
    func runsSinglePassWhenNoLiveSectionVisible() async throws {
        let now = Date.now
        let iso = ISO8601DateFormatter()
        let generatedAt = iso.string(from: now)

        let liveStart = now.addingTimeInterval(-900)
        let liveEnd = now.addingTimeInterval(3600)
        let upcomingStart = now.addingTimeInterval(7200)
        let upcomingEnd = now.addingTimeInterval(14_400)

        let upcomingPick = pickJSON(
            id: "upcoming-pick-1",
            title: "Real Madrid vs Barcelona",
            startAt: upcomingStart,
            endAt: upcomingEnd,
            country: "UK",
            channelID: "SkySportsPL.uk",
            channelName: "Sky Sports Premier League"
        )
        let liveNonPick = pickJSON(
            id: "live-other-1",
            title: "Celtics vs Lakers",
            startAt: liveStart,
            endAt: liveEnd,
            country: "UK",
            channelID: "SkySportsPL.uk",
            channelName: "Sky Sports Premier League"
        )

        installFeedMock(
            now: now,
            picksJSON: """
            {
              "generatedAt": "\(generatedAt)",
              "picks": [\(upcomingPick)]
            }
            """,
            liveSportsJSON: """
            {
              "generatedAt": "\(generatedAt)",
              "picks": [\(liveNonPick)]
            }
            """
        )
        defer { LiveFirstMockURLProtocol.handler = nil }

        let server = makeServer()
        let skyChannel = makeChannel(
            serverID: server.id,
            streamID: 101,
            name: "UK| Sky Sports Premier League FHD",
            epgID: "SkySportsPL.uk",
            region: .uk
        )

        let store = SportsGridStore(feedClient: HeyWhatsOnClient(session: makeSession()))
        await store.refreshFeed(
            forceRefresh: false,
            channels: [skyChannel],
            serversByID: [server.id: server],
            preferredRegions: [.uk],
            prioritizeLiveEvents: true,
            homeFilter: .editorsPicks,
            now: now
        )

        #expect(!store.isMatchingUpcomingChannels)
        #expect(store.hasCompletedInitialMatch)
        #expect(!store.isResolvingChannels)
        #expect(!store.matchedChannels(for: "upcoming-pick-1").isEmpty)
        #expect(!store.matchedChannels(for: "live-other-1").isEmpty)
    }

    @Test("Prioritizes all live events under All filter before matching upcoming events")
    func prioritizesAllLiveEventsUnderAllFilter() async throws {
        let now = Date.now
        let iso = ISO8601DateFormatter()
        let generatedAt = iso.string(from: now)

        let liveStart = now.addingTimeInterval(-900)
        let liveEnd = now.addingTimeInterval(3600)
        let upcomingStart = now.addingTimeInterval(7200)
        let upcomingEnd = now.addingTimeInterval(14_400)

        let livePick = pickJSON(
            id: "live-pick-1",
            title: "Arsenal vs Liverpool",
            startAt: liveStart,
            endAt: liveEnd,
            country: "UK",
            channelID: "SkySportsPL.uk",
            channelName: "Sky Sports Premier League"
        )
        let upcomingPick = pickJSON(
            id: "upcoming-pick-1",
            title: "Real Madrid vs Barcelona",
            startAt: upcomingStart,
            endAt: upcomingEnd,
            country: "UK",
            channelID: "SkySportsPL.uk",
            channelName: "Sky Sports Premier League"
        )
        let liveNonPick = pickJSON(
            id: "live-other-1",
            title: "Celtics vs Lakers",
            startAt: liveStart,
            endAt: liveEnd,
            country: "UK",
            channelID: "SkySportsPL.uk",
            channelName: "Sky Sports Premier League"
        )

        installFeedMock(
            now: now,
            picksJSON: """
            {
              "generatedAt": "\(generatedAt)",
              "picks": [\(livePick), \(upcomingPick)]
            }
            """,
            liveSportsJSON: """
            {
              "generatedAt": "\(generatedAt)",
              "picks": [\(liveNonPick)]
            }
            """
        )
        defer { LiveFirstMockURLProtocol.handler = nil }

        let server = makeServer()
        let skyChannel = makeChannel(
            serverID: server.id,
            streamID: 101,
            name: "UK| Sky Sports Premier League FHD",
            epgID: "SkySportsPL.uk",
            region: .uk
        )

        let store = SportsGridStore(feedClient: HeyWhatsOnClient(session: makeSession()))
        await store.refreshFeed(
            forceRefresh: false,
            channels: [skyChannel],
            serversByID: [server.id: server],
            preferredRegions: [.uk],
            prioritizeLiveEvents: true,
            homeFilter: .all,
            now: now
        )

        #expect(!store.matchedChannels(for: "live-pick-1").isEmpty)
        #expect(!store.matchedChannels(for: "live-other-1").isEmpty)
        #expect(store.matchedChannels(for: "upcoming-pick-1").isEmpty)
        #expect(store.resolvedEventIDs == Set(["live-pick-1", "live-other-1"]))
        #expect(store.isMatchingUpcomingChannels)

        await store.waitForPendingUpcomingMatch()

        #expect(!store.matchedChannels(for: "upcoming-pick-1").isEmpty)
        #expect(!store.isMatchingUpcomingChannels)
        #expect(store.hasCompletedInitialMatch)
    }

    @Test("Superseding rematch cancels queued upcoming match and keeps latest channels")
    func supersedingRematchCancelsQueuedUpcomingTask() async throws {
        let now = Date.now
        let iso = ISO8601DateFormatter()
        let generatedAt = iso.string(from: now)

        let liveStart = now.addingTimeInterval(-900)
        let liveEnd = now.addingTimeInterval(3600)
        let upcomingStart = now.addingTimeInterval(7200)
        let upcomingEnd = now.addingTimeInterval(14_400)

        let livePick = pickJSON(
            id: "live-pick-1",
            title: "Arsenal vs Liverpool",
            startAt: liveStart,
            endAt: liveEnd,
            country: "UK",
            channelID: "SkySportsPL.uk",
            channelName: "Sky Sports Premier League"
        )
        let upcomingSky = pickJSON(
            id: "upcoming-sky-1",
            title: "Real Madrid vs Barcelona",
            startAt: upcomingStart,
            endAt: upcomingEnd,
            country: "UK",
            channelID: "SkySportsPL.uk",
            channelName: "Sky Sports Premier League"
        )
        let upcomingESPN = pickJSON(
            id: "upcoming-espn-1",
            title: "Yankees vs Dodgers",
            startAt: upcomingStart,
            endAt: upcomingEnd,
            country: "US",
            channelID: "ESPN.us",
            channelName: "ESPN"
        )

        let liveNonPick = pickJSON(
            id: "live-other-1",
            title: "Celtics vs Lakers",
            startAt: liveStart,
            endAt: liveEnd,
            country: "UK",
            channelID: "SkySportsPL.uk",
            channelName: "Sky Sports Premier League"
        )

        installFeedMock(
            now: now,
            picksJSON: """
            {
              "generatedAt": "\(generatedAt)",
              "picks": [\(livePick), \(upcomingSky), \(upcomingESPN)]
            }
            """,
            liveSportsJSON: """
            {
              "generatedAt": "\(generatedAt)",
              "picks": [\(liveNonPick)]
            }
            """
        )
        defer { LiveFirstMockURLProtocol.handler = nil }

        let server = makeServer()
        let skyChannel = makeChannel(
            serverID: server.id,
            streamID: 101,
            name: "UK| Sky Sports Premier League FHD",
            epgID: "SkySportsPL.uk",
            region: .uk
        )
        let espnChannel = makeChannel(
            serverID: server.id,
            streamID: 202,
            name: "US| ESPN FHD",
            epgID: "ESPN.us",
            region: .us
        )

        let store = SportsGridStore(feedClient: HeyWhatsOnClient(session: makeSession()))
        await store.refreshFeed(
            forceRefresh: false,
            channels: [skyChannel],
            serversByID: [server.id: server],
            preferredRegions: [.uk, .us],
            prioritizeLiveEvents: true,
            homeFilter: .editorsPicks,
            now: now
        )

        #expect(store.isMatchingUpcomingChannels)

        await store.rematchChannels(
            channels: [espnChannel],
            serversByID: [server.id: server],
            preferredRegions: [.us, .uk]
        )
        await store.waitForPendingUpcomingMatch()
        await Task.yield()

        #expect(store.matchedChannels(for: "live-pick-1").isEmpty)
        #expect(store.matchedChannels(for: "upcoming-sky-1").isEmpty)
        #expect(store.matchedChannels(for: "upcoming-espn-1").map(\.channel.id) == [espnChannel.id])
        #expect(!store.isMatchingUpcomingChannels)
        #expect(store.hasCompletedInitialMatch)
    }
}
