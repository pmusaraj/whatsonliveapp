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

    @Test("Defers matching of collapsed UPCOMING events until explicitly requested")
    func defersLaterEventsWhenUpcomingCollapsedByDefault() async throws {
        let now = Date.now
        let iso = ISO8601DateFormatter()
        let generatedAt = iso.string(from: now)

        let liveStart = now.addingTimeInterval(-900)
        let liveEnd = now.addingTimeInterval(3600)
        let soonStart = now.addingTimeInterval(3600)
        let soonEnd = now.addingTimeInterval(7200)
        let laterStart = now.addingTimeInterval(5 * 3600)
        let laterEnd = now.addingTimeInterval(7 * 3600)

        let live1 = pickJSON(
            id: "live-1",
            title: "Arsenal vs Chelsea",
            startAt: liveStart,
            endAt: liveEnd,
            country: "UK",
            channelID: "SkySportsPL.uk",
            channelName: "Sky Sports Premier League"
        )
        let live2 = pickJSON(
            id: "live-2",
            title: "Liverpool vs Everton",
            startAt: liveStart,
            endAt: liveEnd,
            country: "UK",
            channelID: "SkySportsPL.uk",
            channelName: "Sky Sports Premier League"
        )
        let soon1 = pickJSON(
            id: "soon-1",
            title: "Man City vs Spurs",
            startAt: soonStart,
            endAt: soonEnd,
            country: "UK",
            channelID: "SkySportsPL.uk",
            channelName: "Sky Sports Premier League"
        )
        let later1 = pickJSON(
            id: "later-1",
            title: "Real Madrid vs Sevilla",
            startAt: laterStart,
            endAt: laterEnd,
            country: "UK",
            channelID: "SkySportsPL.uk",
            channelName: "Sky Sports Premier League"
        )

        installFeedMock(
            now: now,
            picksJSON: """
            {
              "generatedAt": "\(generatedAt)",
              "picks": [\(live1), \(live2), \(soon1), \(later1)]
            }
            """,
            liveSportsJSON: """
            {
              "generatedAt": "\(generatedAt)",
              "picks": []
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
            deferCollapsedUpcoming: true,
            now: now
        )
        await store.waitForPendingUpcomingMatch()

        #expect(!store.matchedChannels(for: "live-1").isEmpty)
        #expect(!store.matchedChannels(for: "live-2").isEmpty)
        #expect(!store.matchedChannels(for: "soon-1").isEmpty)
        #expect(store.matchedChannels(for: "later-1").isEmpty)
        #expect(store.hasDeferredUpcomingMatches)
        #expect(store.laterEventsCount(at: now, filter: .editorsPicks, watchableOnly: false, searchText: "") == 1)

        store.matchDeferredUpcomingIfNeeded()
        await store.waitForPendingUpcomingMatch()

        #expect(!store.hasDeferredUpcomingMatches)
        #expect(!store.matchedChannels(for: "later-1").isEmpty)
    }

    @Test("Single-pass displaySnapshot matches individual query helpers and increments matchRevision")
    func displaySnapshotMatchesIndividualHelpersAndIncrementsMatchRevision() async throws {
        let now = Date.now
        let iso = ISO8601DateFormatter()
        let generatedAt = iso.string(from: now)

        let liveStart = now.addingTimeInterval(-600)
        let liveEnd = now.addingTimeInterval(3600)
        let soonStart = now.addingTimeInterval(3600)
        let soonEnd = now.addingTimeInterval(7200)
        let laterStart = now.addingTimeInterval(18_000)
        let laterEnd = now.addingTimeInterval(21_600)

        let live1 = pickJSON(
            id: "s-live-1",
            title: "Arsenal vs Chelsea",
            startAt: liveStart,
            endAt: liveEnd,
            country: "UK",
            channelID: "SkySportsPL.uk",
            channelName: "Sky Sports Premier League"
        )
        let live2 = pickJSON(
            id: "s-live-2",
            title: "Liverpool vs Everton",
            startAt: liveStart,
            endAt: liveEnd,
            country: "UK",
            channelID: "SkySportsPL.uk",
            channelName: "Sky Sports Premier League"
        )
        let soon1 = pickJSON(
            id: "s-soon-1",
            title: "Man City vs Spurs",
            startAt: soonStart,
            endAt: soonEnd,
            country: "UK",
            channelID: "SkySportsPL.uk",
            channelName: "Sky Sports Premier League"
        )
        let later1 = pickJSON(
            id: "s-later-1",
            title: "Real Madrid vs Sevilla",
            startAt: laterStart,
            endAt: laterEnd,
            country: "UK",
            channelID: "SkySportsPL.uk",
            channelName: "Sky Sports Premier League"
        )
        let nonPick = pickJSON(
            id: "s-nonpick-1",
            title: "PSV vs Ajax",
            startAt: soonStart,
            endAt: soonEnd,
            country: "UK",
            channelID: "SkySportsPL.uk",
            channelName: "Sky Sports Premier League"
        )

        installFeedMock(
            now: now,
            picksJSON: """
            {
              "generatedAt": "\(generatedAt)",
              "picks": [\(live1), \(live2), \(soon1), \(later1)]
            }
            """,
            liveSportsJSON: """
            {
              "generatedAt": "\(generatedAt)",
              "picks": [\(nonPick)]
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
        #expect(store.matchRevision == 0)

        await store.refreshFeed(
            forceRefresh: false,
            channels: [skyChannel],
            serversByID: [server.id: server],
            preferredRegions: [.uk],
            prioritizeLiveEvents: true,
            homeFilter: .editorsPicks,
            deferCollapsedUpcoming: false,
            now: now
        )
        await store.waitForPendingUpcomingMatch()

        #expect(store.matchRevision >= 2)

        for filter in [HomeFeedFilter.editorsPicks, HomeFeedFilter.all, HomeFeedFilter.sport("Football")] {
            for watchableOnly in [false, true] {
                for expandOverride: Bool? in [nil, false, true] {
                    let snapshot = store.displaySnapshot(
                        at: now,
                        filter: filter,
                        watchableOnly: watchableOnly,
                        searchText: "",
                        upcomingExpandedOverride: expandOverride
                    )

                    #expect(snapshot.editorsPicksCount == store.editorsPicksCount(at: now, watchableOnly: watchableOnly))
                    #expect(snapshot.allEventsCount == store.allVisibleEventsCount(at: now, watchableOnly: watchableOnly))
                    #expect(snapshot.allLiveCount == store.liveNowEvents(at: now, filter: .all, watchableOnly: watchableOnly, searchText: "").count)
                    #expect(snapshot.sportCounts.map(\.sport) == store.sportFilterCounts(at: now, watchableOnly: watchableOnly).map(\.sport))
                    #expect(snapshot.sportCounts.map(\.count) == store.sportFilterCounts(at: now, watchableOnly: watchableOnly).map(\.count))
                    #expect(snapshot.liveEvents.map(\.id) == store.liveNowEvents(at: now, filter: filter, watchableOnly: watchableOnly, searchText: "").map(\.id))
                    #expect(snapshot.soonEvents.map(\.id) == store.startingSoonEvents(at: now, filter: filter, watchableOnly: watchableOnly, searchText: "").map(\.id))
                    #expect(snapshot.laterEventsCount == store.laterEventsCount(at: now, filter: filter, watchableOnly: watchableOnly, searchText: ""))
                    if !snapshot.isUpcomingCollapsed {
                        #expect(snapshot.laterEvents.map(\.id) == store.laterEvents(at: now, filter: filter, watchableOnly: watchableOnly, searchText: "").map(\.id))
                    } else {
                        #expect(snapshot.laterEvents.isEmpty)
                    }
                }
            }
        }
    }
}
