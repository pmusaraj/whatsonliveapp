import Foundation
import os
import Testing
@testable import WhatsOnLive

@Suite("HeyWhatsOnClient", .serialized)
struct HeyWhatsOnClientTests {
    @Test("Maps editors-picks payload, strips provider prefixes, deduplicates broadcasts, and detects live status")
    func mapsPicksAndDeduplicates() throws {
        let json = """
        {
          "generatedAt": "2026-11-28T16:33:19.162460Z",
          "picks": [
            {
              "id": "event-2",
              "title": "Premier League: Manchester United vs Brentford",
              "subtitle": "2627",
              "description": "Live match",
              "sportType": "Football",
              "competition": "Premier League",
              "highlightType": "liveSport",
              "startAt": "2026-11-28T14:50:00Z",
              "endAt": "2026-11-28T17:05:00Z",
              "channels": [
                {
                  "country": "PT",
                  "countryName": "Portugal",
                  "channelId": "nos-pt:DAZN1.uk",
                  "channelName": "DAZN 1",
                  "sourceTitle": "Premier League - Man United x Brentford",
                  "startAt": "2026-11-28T14:50:00Z",
                  "endAt": "2026-11-28T17:05:00Z"
                },
                {
                  "country": "PT",
                  "countryName": "Portugal",
                  "channelId": "meo-pt:DAZN1.uk",
                  "channelName": "DAZN 1",
                  "sourceTitle": "Man United x Brentford",
                  "startAt": "2026-11-28T14:50:00Z",
                  "endAt": "2026-11-28T17:05:00Z"
                },
                {
                  "country": "FR",
                  "countryName": "France",
                  "channelId": "CanalPlusFoot.fr",
                  "channelName": "CANAL+FOOT",
                  "sourceTitle": "Football : Premier League",
                  "startAt": "2026-11-28T14:55:00Z",
                  "endAt": "2026-11-28T17:00:00Z"
                }
              ]
            }
          ]
        }
        """.data(using: .utf8) ?? Data()

        let decoded = try JSONDecoder().decode(HeyWhatsOnPicksResponse.self, from: json)
        let result = HeyWhatsOnClient.mapResponse(decoded)

        #expect(result.generatedAt != nil)
        #expect(result.events.count == 1)

        let event = try #require(result.events.first)
        #expect(event.displayTitle == "Manchester United vs Brentford")
        #expect(event.broadcasts.count == 2)
        #expect(event.broadcasts[0].region == .pt)
        #expect(event.broadcasts[0].strippedChannelID == "DAZN1.uk")
        #expect(event.broadcasts[0].canonicalNetworkID == "dazn_1_pt")
        #expect(event.broadcasts[1].canonicalNetworkID == "canal_plus_foot_fr")

        let duringMatch = try #require(ISO8601DateParser.parse("2026-11-28T15:30:00Z"))
        let beforeMatch = try #require(ISO8601DateParser.parse("2026-11-28T13:00:00Z"))
        let afterMatch = try #require(ISO8601DateParser.parse("2026-11-28T18:00:00Z"))

        #expect(event.isLive(at: duringMatch))
        #expect(!event.isLive(at: beforeMatch))
        #expect(event.isStartingSoon(at: beforeMatch, withinHours: 3))
        #expect(!event.isLive(at: afterMatch))

        let trailingCompetitionEvent = SportsEvent(
            id: "event-trailing",
            title: "Manchester United vs. Brentford — Premier League",
            subtitle: nil,
            description: nil,
            sportType: "Football",
            competition: "Premier League",
            startAt: event.startAt,
            endAt: event.endAt,
            broadcasts: []
        )
        #expect(trailingCompetitionEvent.displayTitle == "Manchester United vs. Brentford")
    }

    @Test("Extracts live events from premium country feeds while filtering documentaries and replays")
    func mapsPremiumCountryFeedAndSkipsShoulderContent() throws {
        let now = try #require(ISO8601DateParser.parse("2026-11-28T13:00:00Z"))
        let json = """
        {
          "country": "UK",
          "countryName": "United Kingdom",
          "generatedAt": "2026-11-28T12:00:00Z",
          "channels": [
            {
              "id": "1638/premier-sports-1-hd",
              "name": "Premier Sports 1 HD",
              "logoUrl": null,
              "programs": [
                {
                  "title": "LaLiga",
                  "subtitle": "Real Betis v Getafe",
                  "description": null,
                  "categories": [],
                  "sportType": "Football",
                  "competition": "LaLiga",
                  "startAt": "2026-11-28T14:00:00Z",
                  "endAt": "2026-11-28T16:00:00Z"
                },
                {
                  "title": "The Big Interview",
                  "subtitle": "Premier League Legends",
                  "description": null,
                  "categories": [],
                  "sportType": "Football",
                  "competition": "Premier League",
                  "startAt": "2026-11-28T16:00:00Z",
                  "endAt": "2026-11-28T17:00:00Z"
                },
                {
                  "title": "LaLiga Highlights",
                  "subtitle": null,
                  "description": null,
                  "categories": [],
                  "sportType": "Football",
                  "competition": "LaLiga",
                  "startAt": "2026-11-28T17:00:00Z",
                  "endAt": "2026-11-28T18:00:00Z"
                }
              ]
            },
            {
              "id": "sky-f1-de",
              "name": "Sky Sport F1 HD",
              "logoUrl": null,
              "programs": [
                {
                  "title": "F1: Rennen - GP Niederlande",
                  "subtitle": "GP Niederlande: Rennen",
                  "description": null,
                  "categories": [],
                  "sportType": "Formula 1",
                  "competition": "Formula 1",
                  "startAt": "2026-11-28T13:30:00Z",
                  "endAt": "2026-11-28T15:30:00Z"
                },
                {
                  "title": "F1 La Película",
                  "subtitle": null,
                  "description": null,
                  "categories": [],
                  "sportType": "Formula 1",
                  "competition": "Formula 1",
                  "startAt": "2026-11-28T18:00:00Z",
                  "endAt": "2026-11-28T20:00:00Z"
                }
              ]
            }
          ]
        }
        """.data(using: .utf8) ?? Data()

        let decoded = try JSONDecoder().decode(HeyWhatsOnPremiumResponse.self, from: json)
        let events = HeyWhatsOnClient.mapPremiumResponse(decoded, now: now)

        #expect(events.count == 2)
        #expect(events[0].title == "F1: Rennen - GP Niederlande")
        #expect(events[1].title == "LaLiga: Real Betis v Getafe")
        #expect(events[1].broadcasts.first?.region == .uk)
    }

    @Test("Honors server structured isLive, isReplay, isPPV, and canonicalNetworkId fields")
    func honorsStructuredProgramAndPickFields() throws {
        let now = try #require(ISO8601DateParser.parse("2026-11-28T13:00:00Z"))
        let json = """
        {
          "country": "UK",
          "countryName": "United Kingdom",
          "generatedAt": "2026-11-28T12:00:00Z",
          "channels": [
            {
              "id": "custom-box-office",
              "name": "Special Arena",
              "canonicalNetworkId": "sky_sports_box_office_uk",
              "logoUrl": null,
              "programs": [
                {
                  "title": "Championship Main Card",
                  "subtitle": null,
                  "description": null,
                  "categories": ["Sports"],
                  "sportType": "Combat sports",
                  "competition": null,
                  "isLive": true,
                  "isReplay": false,
                  "isPPV": true,
                  "matchupKey": null,
                  "startAt": "2026-11-28T14:00:00Z",
                  "endAt": "2026-11-28T17:00:00Z"
                },
                {
                  "title": "Arsenal vs Chelsea",
                  "subtitle": null,
                  "description": null,
                  "categories": ["Sports"],
                  "sportType": "Football",
                  "competition": "Premier League",
                  "isLive": false,
                  "isReplay": true,
                  "isPPV": false,
                  "matchupKey": "arsenal|chelsea",
                  "startAt": "2026-11-28T18:00:00Z",
                  "endAt": "2026-11-28T20:00:00Z"
                }
              ]
            }
          ]
        }
        """.data(using: .utf8) ?? Data()

        let decoded = try JSONDecoder().decode(HeyWhatsOnPremiumResponse.self, from: json)
        let events = HeyWhatsOnClient.mapPremiumResponse(decoded, now: now)

        #expect(events.count == 1)
        #expect(events[0].title == "Championship Main Card")
        #expect(events[0].isPPV)
        #expect(events[0].broadcasts.first?.canonicalNetworkID == "sky_sports_box_office_uk")
    }

    @Test("Fetches live-sports feed and channel-aliases JSON over URLSession")
    func fetchesLiveSportsAndChannelAliases() async throws {
        let liveSportsURL = try #require(URL(string: "https://mock.heywhatson.test/live-sports.json"))
        let aliasesURL = try #require(URL(string: "https://mock.heywhatson.test/channel-aliases.json"))

        let liveSportsPayload = """
        {
          "generatedAt": "2026-11-28T12:00:00Z",
          "eventCount": 1,
          "picks": [
            {
              "id": "live-1",
              "title": "Championship Boxing Main Event",
              "subtitle": null,
              "description": null,
              "sportType": "Combat sports",
              "competition": "Boxing",
              "highlightType": "liveSport",
              "isLive": true,
              "isPPV": true,
              "startAt": "2026-11-28T20:00:00Z",
              "endAt": "2026-11-28T23:00:00Z",
              "channels": [
                {
                  "country": "UK",
                  "countryName": "United Kingdom",
                  "channelId": "SkySportsBoxOffice.uk",
                  "channelName": "Special Event Feed",
                  "canonicalNetworkId": "sky_sports_box_office_uk",
                  "sourceTitle": "Championship Boxing Main Event",
                  "startAt": "2026-11-28T20:00:00Z",
                  "endAt": "2026-11-28T23:00:00Z"
                }
              ]
            }
          ]
        }
        """.data(using: .utf8) ?? Data()

        let aliasesPayload = """
        {
          "generatedAt": "2026-11-28T12:00:00Z",
          "version": 1,
          "entryCount": 1,
          "aliases": [
            {
              "alias": "US | Custom Alias Feed HD",
              "normalizedAlias": "custom alias feed",
              "country": "US",
              "targetXmltvId": "US:CustomFeed.us",
              "targetName": "Custom Feed",
              "canonicalNetworkId": "custom_feed_us",
              "isSports": true
            }
          ]
        }
        """.data(using: .utf8) ?? Data()

        IsolatedURLProtocol.handler = { request in
            let url = try #require(request.url)
            let response = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            if url == liveSportsURL {
                return (response, liveSportsPayload)
            }
            return (response, aliasesPayload)
        }
        defer { IsolatedURLProtocol.handler = nil }

        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [IsolatedURLProtocol.self]
        let client = HeyWhatsOnClient(
            session: URLSession(configuration: config),
            liveSportsURL: liveSportsURL,
            channelAliasesURL: aliasesURL
        )

        let feed = try #require(await client.fetchLiveSportsFeed(forceRefresh: true))
        #expect(feed.events.count == 1)
        #expect(feed.events[0].isPPV)
        #expect(feed.events[0].broadcasts.first?.canonicalNetworkID == "sky_sports_box_office_uk")

        let aliases = await client.fetchChannelAliases(forceRefresh: true)
        #expect(aliases.count == 1)
        #expect(aliases[0].canonicalNetworkId == "custom_feed_us")
    }

    @Test("Stores raw JSON on disk cache and honors file modification date TTL and expiry")
    func diskCacheStoresRawJSONAndHonorsModificationDateTTL() async throws {
        let feedURL = try #require(URL(string: "https://mock.heywhatson.test/editors-picks.json"))
        let cacheDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("heywhatson-cache-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: cacheDir) }

        let payload = """
        {
          "generatedAt": "2026-12-13T10:00:00Z",
          "picks": [
            {
              "id": "disk-pick-1",
              "title": "Arsenal vs Chelsea",
              "sportType": "Football",
              "competition": "Premier League",
              "highlightType": "liveSport",
              "isLive": true,
              "startAt": "2026-12-13T10:00:00Z",
              "endAt": "2026-12-13T12:00:00Z",
              "channels": []
            }
          ]
        }
        """.data(using: .utf8) ?? Data()

        let requestCount = OSAllocatedUnfairLock(initialState: 0)
        IsolatedURLProtocol.handler = { request in
            requestCount.withLock { $0 += 1 }
            let url = try #require(request.url)
            let response = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            return (response, payload)
        }
        defer { IsolatedURLProtocol.handler = nil }

        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [IsolatedURLProtocol.self]
        let session = URLSession(configuration: config)

        let client1 = HeyWhatsOnClient(
            session: session,
            feedURL: feedURL,
            cacheTTL: 60,
            cacheDirectory: cacheDir
        )
        let firstResult = try await client1.fetchSportsFeed(forceRefresh: false)
        #expect(firstResult.events.map(\.id) == ["disk-pick-1"])
        #expect(requestCount.withLock { $0 } == 1)

        // Verify disk file is stored as raw JSON, not wrapped in a Base64 envelope.
        let diskFile = cacheDir.appendingPathComponent("editors-picks.json")
        let diskData = try Data(contentsOf: diskFile)
        let decodedRaw = try JSONDecoder().decode(HeyWhatsOnPicksResponse.self, from: diskData)
        #expect(decodedRaw.picks.first?.id == "disk-pick-1")

        // A new client instance reads from disk cache without making an HTTP request.
        let client2 = HeyWhatsOnClient(
            session: session,
            feedURL: feedURL,
            cacheTTL: 60,
            cacheDirectory: cacheDir
        )
        let cachedResult = try await client2.fetchSportsFeed(forceRefresh: false)
        #expect(cachedResult.events.map(\.id) == ["disk-pick-1"])
        #expect(requestCount.withLock { $0 } == 1)

        // Backdating modificationDate past TTL triggers a fresh fetch.
        try FileManager.default.setAttributes(
            [.modificationDate: Date.now.addingTimeInterval(-120)],
            ofItemAtPath: diskFile.path
        )
        let client3 = HeyWhatsOnClient(
            session: session,
            feedURL: feedURL,
            cacheTTL: 60,
            cacheDirectory: cacheDir
        )
        let refreshedResult = try await client3.fetchSportsFeed(forceRefresh: false)
        #expect(refreshedResult.events.map(\.id) == ["disk-pick-1"])
        #expect(requestCount.withLock { $0 } == 2)
    }
}

private final class IsolatedURLProtocol: URLProtocol, @unchecked Sendable {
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
