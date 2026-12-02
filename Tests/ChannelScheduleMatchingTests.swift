import Foundation
import Testing
@testable import WhatsOnLive

@Suite("ChannelScheduleMatching", .serialized)
struct ChannelScheduleMatchingTests {
    @Test("Evaluates 4-channel layered matching matrix across Sportsnet One, BT Sport 1, BBC 1, and beIN Sports 1")
    func evaluatesFourChannelFeasibilityMatrix() throws {
        let now = try #require(ISO8601DateParser.parse("2026-12-01T18:00:00Z"))
        let sampleProgram = [
            ScheduleProgram(
                title: "Live Coverage",
                subtitle: nil,
                descriptionText: nil,
                startAt: now,
                endAt: now.addingTimeInterval(3600)
            )
        ]

        let caSportsnetOne = HeyWhatsOnChannelSchedule(
            id: "CA:sportsnetone.ca",
            region: .ca,
            channelID: "SportsnetOne.ca",
            strippedChannelID: "sportsnetone.ca",
            channelName: "Sportsnet One",
            normalizedName: "Sportsnet One",
            canonicalNetworkID: "sportsnet_one_ca",
            programs: sampleProgram
        )
        let ukTNTSports1 = HeyWhatsOnChannelSchedule(
            id: "UK:tntsports1.uk",
            region: .uk,
            channelID: "TNTSports1.uk",
            strippedChannelID: "tntsports1.uk",
            channelName: "TNT Sports 1 HD",
            normalizedName: "TNT Sports 1",
            canonicalNetworkID: "tnt_sports_1_uk",
            programs: sampleProgram
        )
        let ukBBCOne = HeyWhatsOnChannelSchedule(
            id: "UK:bbcone.uk",
            region: .uk,
            channelID: "mytelly-uk:BBCOne.uk",
            strippedChannelID: "bbcone.uk",
            channelName: "BBC One Northern Ireland",
            normalizedName: "BBC One Northern Ireland",
            canonicalNetworkID: nil,
            programs: sampleProgram
        )
        let frRMCSport1 = HeyWhatsOnChannelSchedule(
            id: "FR:rmcsport1.fr",
            region: .fr,
            channelID: "RMCSport1.fr",
            strippedChannelID: "rmcsport1.fr",
            channelName: "RMC SPORT 1",
            normalizedName: "RMC SPORT 1",
            canonicalNetworkID: "rmc_sport_1_fr",
            programs: sampleProgram
        )
        let frBein1 = HeyWhatsOnChannelSchedule(
            id: "FR:beinsports1.fr",
            region: .fr,
            channelID: "FR:beINSports1.fr",
            strippedChannelID: "beinsports1.fr",
            channelName: "beIN SPORTS 1",
            normalizedName: "beIN SPORTS 1",
            canonicalNetworkID: "bein_sports_1_fr",
            programs: sampleProgram
        )

        // 1. Canada- Sports Net One HD: clean fuzzy match when alias & canonical are omitted, canonical/alias when enabled
        let sportsnetNorm = ChannelNormalizer.normalize(name: "Canada- Sports Net One HD", categoryName: "Canada")
        let sportsnetFuzzy = ChannelScheduleMatcher.match(
            epgChannelID: "",
            normalizedName: sportsnetNorm.cleanedName,
            canonicalNetworkID: nil,
            region: sportsnetNorm.region,
            against: [caSportsnetOne],
            xmltvAliasLookup: { _, _ in nil },
            networkAliasLookup: { _, _ in nil }
        )
        #expect(sportsnetFuzzy?.kind == .fuzzyName)
        #expect(sportsnetFuzzy?.score == 58)
        #expect(sportsnetFuzzy?.schedule.strippedChannelID == "sportsnetone.ca")

        // 2. UK-BT Sport 1: pure fuzzy fails against TNT Sports 1 HD, canonical network ID succeeds
        let btNorm = ChannelNormalizer.normalize(name: "UK-BT Sport 1", categoryName: "UK")
        let btPureFuzzy = ChannelScheduleMatcher.match(
            epgChannelID: "",
            normalizedName: btNorm.cleanedName,
            canonicalNetworkID: nil,
            region: btNorm.region,
            against: [ukTNTSports1],
            xmltvAliasLookup: { _, _ in nil },
            networkAliasLookup: { _, _ in nil }
        )
        #expect(btPureFuzzy == nil)

        let btCanonical = ChannelScheduleMatcher.match(
            epgChannelID: "",
            normalizedName: btNorm.cleanedName,
            canonicalNetworkID: btNorm.canonicalNetworkID,
            region: btNorm.region,
            against: [ukTNTSports1],
            xmltvAliasLookup: { _, _ in nil }
        )
        #expect(btCanonical?.kind == .canonicalNetwork)
        #expect(btCanonical?.score == 75)
        #expect(btCanonical?.schedule.strippedChannelID == "tntsports1.uk")

        // 3. UK-BBC 1: pure fuzzy fails against BBC One Northern Ireland, alias targetXmltvId succeeds
        let bbcNorm = ChannelNormalizer.normalize(name: "UK-BBC 1", categoryName: "UK")
        let bbcPureFuzzy = ChannelScheduleMatcher.match(
            epgChannelID: "",
            normalizedName: bbcNorm.cleanedName,
            canonicalNetworkID: bbcNorm.canonicalNetworkID,
            region: bbcNorm.region,
            against: [ukBBCOne],
            xmltvAliasLookup: { _, _ in nil }
        )
        #expect(bbcPureFuzzy == nil)

        let bbcAlias = ChannelScheduleMatcher.match(
            epgChannelID: "",
            normalizedName: bbcNorm.cleanedName,
            canonicalNetworkID: bbcNorm.canonicalNetworkID,
            region: bbcNorm.region,
            against: [ukBBCOne],
            xmltvAliasLookup: { cleaned, region in
                (cleaned == "BBC 1" && region == .uk) ? "bbcone.uk" : nil
            }
        )
        #expect(bbcAlias?.kind == .aliasXMLTV)
        #expect(bbcAlias?.score == 90)
        #expect(bbcAlias?.schedule.strippedChannelID == "bbcone.uk")

        // 4. FR-SP:Bein-Sports-1FR V2: drifted epgChannelID ("beINSport1.fr") does NOT false-match RMC SPORT 1,
        // and DOES match FR:beINSports1.fr via alias/canonical
        let beinNorm = ChannelNormalizer.normalize(name: "FR-SP:Bein-Sports-1FR V2", categoryName: "French Sports")
        let beinAgainstRMCOnly = ChannelScheduleMatcher.match(
            epgChannelID: "beINSport1.fr",
            normalizedName: beinNorm.cleanedName,
            canonicalNetworkID: beinNorm.canonicalNetworkID,
            region: beinNorm.region,
            against: [frRMCSport1],
            xmltvAliasLookup: { _, _ in nil }
        )
        #expect(beinAgainstRMCOnly == nil)

        let beinMatchedByAlias = ChannelScheduleMatcher.match(
            epgChannelID: "beINSport1.fr",
            normalizedName: beinNorm.cleanedName,
            canonicalNetworkID: beinNorm.canonicalNetworkID,
            region: beinNorm.region,
            against: [frRMCSport1, frBein1],
            xmltvAliasLookup: { _, region in region == .fr ? "beinsports1.fr" : nil }
        )
        #expect(beinMatchedByAlias?.kind == .aliasXMLTV)
        #expect(beinMatchedByAlias?.schedule.strippedChannelID == "beinsports1.fr")
    }

    @Test("Enforces number, qualifier, and region safety guards during schedule matching")
    func enforcesSafetyGuards() throws {
        let now = try #require(ISO8601DateParser.parse("2026-12-01T18:00:00Z"))
        let prog = [
            ScheduleProgram(
                title: "Show",
                subtitle: nil,
                descriptionText: nil,
                startAt: now,
                endAt: now.addingTimeInterval(3600)
            )
        ]

        let usESPN = HeyWhatsOnChannelSchedule(
            id: "US:espn.us",
            region: .us,
            channelID: "ESPN.us",
            strippedChannelID: "espn.us",
            channelName: "ESPN",
            normalizedName: "ESPN",
            canonicalNetworkID: "espn_us",
            programs: prog
        )
        let esDAZN1 = HeyWhatsOnChannelSchedule(
            id: "ES:dazn1.es",
            region: .es,
            channelID: "DAZN1.es",
            strippedChannelID: "dazn1.es",
            channelName: "DAZN 1",
            normalizedName: "DAZN 1",
            canonicalNetworkID: "dazn_1_es",
            programs: prog
        )
        let esAntena3 = HeyWhatsOnChannelSchedule(
            id: "ES:antena3.es",
            region: .es,
            channelID: "validated:Antena3.es",
            strippedChannelID: "antena3.es",
            channelName: "Antena 3",
            normalizedName: "Antena 3",
            canonicalNetworkID: nil,
            programs: prog
        )

        let espn2Norm = ChannelNormalizer.normalize(name: "US | ESPN 2", categoryName: "USA")
        #expect(
            ChannelScheduleMatcher.match(
                epgChannelID: "",
                normalizedName: espn2Norm.cleanedName,
                canonicalNetworkID: espn2Norm.canonicalNetworkID,
                region: espn2Norm.region,
                against: [usESPN],
                xmltvAliasLookup: { _, _ in nil }
            ) == nil
        )

        let espnPlusNorm = ChannelNormalizer.normalize(name: "US | ESPN+", categoryName: "USA")
        #expect(
            ChannelScheduleMatcher.match(
                epgChannelID: "",
                normalizedName: espnPlusNorm.cleanedName,
                canonicalNetworkID: espnPlusNorm.canonicalNetworkID,
                region: espnPlusNorm.region,
                against: [usESPN],
                xmltvAliasLookup: { _, _ in nil }
            ) == nil
        )

        let deDAZN1Norm = ChannelNormalizer.normalize(name: "DE | DAZN 1", categoryName: "Germany")
        #expect(
            ChannelScheduleMatcher.match(
                epgChannelID: "",
                normalizedName: deDAZN1Norm.cleanedName,
                canonicalNetworkID: deDAZN1Norm.canonicalNetworkID,
                region: deDAZN1Norm.region,
                against: [esDAZN1],
                xmltvAliasLookup: { _, _ in nil }
            ) == nil
        )

        let typoNorm = ChannelNormalizer.normalize(name: "ESP-ANTENNA3", categoryName: "Spain")
        #expect(
            ChannelScheduleMatcher.match(
                epgChannelID: "",
                normalizedName: typoNorm.cleanedName,
                canonicalNetworkID: typoNorm.canonicalNetworkID,
                region: typoNorm.region,
                against: [esAntena3],
                xmltvAliasLookup: { _, _ in nil }
            ) == nil
        )
    }

    @Test("Fetches, retains non-sports programs, merges, and caches country + premium channel schedules")
    func fetchesAndMergesCountryChannelSchedules() async throws {
        let baseURL = try #require(URL(string: "https://mock.schedule.test/data"))
        let freeCAURL = try #require(HeyWhatsOnClient.countryFeedURL(for: .ca, baseURL: baseURL))
        let premCAURL = try #require(HeyWhatsOnClient.premiumFeedURL(for: .ca, baseURL: baseURL))

        let freePayload = """
        {
          "country": "CA",
          "countryName": "Canada",
          "generatedAt": "2026-12-01T12:00:00Z",
          "channels": [
            {
              "id": "validated:CBLTDT.ca",
              "name": "CBC (CBLT) Toronto, ON",
              "canonicalNetworkId": null,
              "logoUrl": null,
              "programs": [
                {
                  "title": "The National",
                  "subtitle": "Evening News",
                  "description": "Canadian news broadcast.",
                  "categories": ["News"],
                  "sportType": null,
                  "competition": null,
                  "startAt": "2026-12-01T21:00:00Z",
                  "endAt": "2026-12-01T22:00:00Z"
                }
              ]
            },
            {
              "id": "validated:SportsnetOne.ca",
              "name": "Sportsnet One",
              "canonicalNetworkId": null,
              "logoUrl": null,
              "programs": [
                {
                  "title": "NHL Tonight",
                  "subtitle": null,
                  "description": null,
                  "categories": ["Sports"],
                  "sportType": "Ice Hockey",
                  "competition": "NHL",
                  "startAt": "2026-12-01T19:00:00Z",
                  "endAt": "2026-12-01T20:00:00Z"
                }
              ]
            }
          ]
        }
        """.data(using: .utf8) ?? Data()

        let premPayload = """
        {
          "country": "CA",
          "countryName": "Canada",
          "generatedAt": "2026-12-01T12:00:00Z",
          "channels": [
            {
              "id": "SportsnetOne.ca",
              "name": "Sportsnet One HD",
              "canonicalNetworkId": "sportsnet_one_ca",
              "logoUrl": null,
              "programs": [
                {
                  "title": "NHL Tonight",
                  "subtitle": null,
                  "description": null,
                  "categories": ["Sports"],
                  "sportType": "Ice Hockey",
                  "competition": "NHL",
                  "startAt": "2026-12-01T19:00:00Z",
                  "endAt": "2026-12-01T20:00:00Z"
                },
                {
                  "title": "Leafs vs Canadiens",
                  "subtitle": null,
                  "description": null,
                  "categories": ["Sports"],
                  "sportType": "Ice Hockey",
                  "competition": "NHL",
                  "startAt": "2026-12-01T20:00:00Z",
                  "endAt": "2026-12-01T23:00:00Z"
                }
              ]
            }
          ]
        }
        """.data(using: .utf8) ?? Data()

        nonisolated(unsafe) var requestCount = 0
        ScheduleMockURLProtocol.handler = { request in
            requestCount += 1
            let url = try #require(request.url)
            let response = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            if url == freeCAURL {
                return (response, freePayload)
            }
            if url == premCAURL {
                return (response, premPayload)
            }
            let notFound = try #require(HTTPURLResponse(url: url, statusCode: 404, httpVersion: nil, headerFields: nil))
            return (notFound, Data())
        }
        defer { ScheduleMockURLProtocol.handler = nil }

        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [ScheduleMockURLProtocol.self]
        let client = HeyWhatsOnClient(
            session: URLSession(configuration: config),
            dataBaseURL: baseURL
        )

        let firstFetch = await client.fetchChannelSchedules(for: [.ca, .ca], forceRefresh: false)
        #expect(requestCount == 2)
        #expect(firstFetch.count == 2)

        let cbc = try #require(firstFetch.first(where: { $0.strippedChannelID == "cbltdt.ca" }))
        #expect(cbc.programs.count == 1)
        #expect(cbc.programs[0].title == "The National")

        let snOne = try #require(firstFetch.first(where: { $0.strippedChannelID == "sportsnetone.ca" }))
        #expect(snOne.programs.count == 2)
        #expect(snOne.canonicalNetworkID == "sportsnet_one_ca")

        // Cached call should hit in-memory cache with 0 extra HTTP requests
        let cachedFetch = await client.fetchChannelSchedules(for: [.ca], forceRefresh: false)
        #expect(cachedFetch.count == 2)
        #expect(requestCount == 2)

        // Force refresh should bypass cache
        let forcedFetch = await client.fetchChannelSchedules(for: [.ca], forceRefresh: true)
        #expect(forcedFetch.count == 2)
        #expect(requestCount == 4)
    }

    @Test("Matches XMLTV channel definitions by alias, canonical network, and fuzzy display-name while skipping empty channels")
    func parsesXMLTVWithChannelDisplayNameMatching() async throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <tv>
          <channel id="UK:TNTSports1.uk">
            <display-name>UK-BT Sport 1</display-name>
            <display-name>TNT Sports 1</display-name>
          </channel>
          <channel id="FR:beINSports1.fr">
            <display-name>beIN SPORTS 1</display-name>
          </channel>
          <channel id="custom.tsn4">
            <display-name>TSN 4 HD</display-name>
          </channel>
          <channel id="custom.northern">
            <display-name>Northern Sports Network</display-name>
          </channel>
          <channel id="UK:Empty.uk">
            <display-name>Empty Channel</display-name>
          </channel>
          <programme start="20261201180000 +0000" stop="20261201200000 +0000" channel="UK:TNTSports1.uk">
            <title>Premier League Live</title>
          </programme>
          <programme start="20261201180000 +0000" stop="20261201200000 +0000" channel="FR:beINSports1.fr">
            <title>Ligue 1 Live</title>
          </programme>
          <programme start="20261201180000 +0000" stop="20261201200000 +0000" channel="custom.tsn4">
            <title>SportsCentre</title>
          </programme>
          <programme start="20261201180000 +0000" stop="20261201200000 +0000" channel="custom.northern">
            <title>Northern Curling</title>
          </programme>
        </tv>
        """.data(using: .utf8) ?? Data()

        let windowStart = try #require(ISO8601DateParser.parse("2026-12-01T17:00:00Z"))
        let windowEnd = try #require(ISO8601DateParser.parse("2026-12-01T22:00:00Z"))
        let serverID = UUID()

        let targets: [XMLTVChannelTarget] = [
            XMLTVChannelTarget(
                channelID: "\(serverID):1",
                normalizedName: "BT Sport 1",
                canonicalNetworkID: "tnt_sports_1_uk",
                region: .uk,
                strippedEPGID: "",
                aliasXMLTVID: nil
            ),
            XMLTVChannelTarget(
                channelID: "\(serverID):2",
                normalizedName: "Bein Sports 1FR",
                canonicalNetworkID: "bein_sports_1_fr",
                region: .fr,
                strippedEPGID: "beinsport1.fr",
                aliasXMLTVID: "beinsports1.fr"
            ),
            XMLTVChannelTarget(
                channelID: "\(serverID):3",
                normalizedName: "TSN 4",
                canonicalNetworkID: "tsn_4_ca",
                region: .ca,
                strippedEPGID: "",
                aliasXMLTVID: nil
            ),
            XMLTVChannelTarget(
                channelID: "\(serverID):4",
                normalizedName: "Northern Sports Network",
                canonicalNetworkID: nil,
                region: .ca,
                strippedEPGID: "",
                aliasXMLTVID: nil
            ),
            XMLTVChannelTarget(
                channelID: "\(serverID):5",
                normalizedName: "Empty Channel",
                canonicalNetworkID: nil,
                region: .uk,
                strippedEPGID: "",
                aliasXMLTVID: nil
            )
        ]

        let parser = XMLTVParser()
        let result = try await parser.parseWithMatching(
            data: xml,
            serverID: serverID,
            allowedChannelIDs: ["beinsport1.fr", "beinsports1.fr"],
            channelTargets: targets,
            windowStart: windowStart,
            windowEnd: windowEnd
        )

        #expect(result.programs.count == 4)
        #expect(result.matchedEPGIDByChannelID["\(serverID):1"] == "tntsports1.uk")
        #expect(result.matchedEPGIDByChannelID["\(serverID):2"] == "beinsports1.fr")
        #expect(result.matchedEPGIDByChannelID["\(serverID):3"] == "custom.tsn4")
        #expect(result.matchedEPGIDByChannelID["\(serverID):4"] == "custom.northern")
        #expect(result.matchedEPGIDByChannelID["\(serverID):5"] == nil)
    }

    @Test("Prioritizes local/short EPG over HeyWhatsOn channel schedule over matched SportsEvents in FavoritesGuideViewModel")
    @MainActor
    func prioritizesFavoriteGuideProgramSources() {
        let base = GuideTimelineMetrics.floorToHalfHour(.now)
        let windowEnd = base.addingTimeInterval(16 * 1800)

        let epgProgram = GuideProgram(
            id: "epg-1",
            channelID: "ch1",
            title: "Local XMLTV Show",
            subtitle: nil,
            descriptionText: nil,
            startAt: base,
            endAt: base.addingTimeInterval(3600),
            isFromSportsFeed: false
        )
        let heyWhatsOnProgram = ScheduleProgram(
            title: "HeyWhatsOn Schedule Show",
            subtitle: "Episode 1",
            descriptionText: nil,
            startAt: base,
            endAt: base.addingTimeInterval(3600)
        ).toGuideProgram(channelID: "ch1", sourcePrefix: "hwo")

        let sportsEvent = SportsEvent(
            id: "evt-1",
            title: "Arsenal vs Chelsea",
            subtitle: nil,
            description: nil,
            sportType: "Football",
            competition: "Premier League",
            startAt: base,
            endAt: base.addingTimeInterval(7200),
            broadcasts: []
        )

        let tier1 = FavoritesGuideViewModel.mergePrograms(
            epgPrograms: [epgProgram],
            heyWhatsOnPrograms: [heyWhatsOnProgram],
            matchedEvents: [sportsEvent],
            channelID: "ch1",
            windowStart: base,
            windowEnd: windowEnd
        )
        #expect(tier1.count == 1)
        #expect(tier1[0].title == "Local XMLTV Show")
        #expect(!tier1[0].isFromSportsFeed)

        let tier2 = FavoritesGuideViewModel.mergePrograms(
            epgPrograms: [],
            heyWhatsOnPrograms: [heyWhatsOnProgram],
            matchedEvents: [sportsEvent],
            channelID: "ch1",
            windowStart: base,
            windowEnd: windowEnd
        )
        #expect(tier2.count == 1)
        #expect(tier2[0].title == "HeyWhatsOn Schedule Show")
        #expect(!tier2[0].isFromSportsFeed)

        let tier3 = FavoritesGuideViewModel.mergePrograms(
            epgPrograms: [],
            heyWhatsOnPrograms: [],
            matchedEvents: [sportsEvent],
            channelID: "ch1",
            windowStart: base,
            windowEnd: windowEnd
        )
        #expect(tier3.count == 1)
        #expect(tier3[0].title == "Arsenal vs Chelsea")
        #expect(tier3[0].isFromSportsFeed)
    }
}

private final class ScheduleMockURLProtocol: URLProtocol, @unchecked Sendable {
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
