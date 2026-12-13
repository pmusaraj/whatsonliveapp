import Foundation
import Testing
@testable import WhatsOnLive

@Suite("EventChannelMatcher")
struct EventChannelMatcherTests {
    @Test("Matches Tier 1 Event Feeds, Tier 2 EPG IDs, and Tier 3 Canonical Networks with ranking")
    func matchesAndRanksChannels() async throws {
        let server1ID = UUID()
        let server2ID = UUID()

        let serversByID: [UUID: ServerSummary] = [
            server1ID: ServerSummary(
                id: server1ID,
                name: "Main IPTV",
                colorToken: .blue,
                preferredFormat: .auto,
                baseURL: "http://one.example.com",
                username: "u",
                password: "p",
                userAgent: ""
            ),
            server2ID: ServerSummary(
                id: server2ID,
                name: "EU Backup",
                colorToken: .purple,
                preferredFormat: .ts,
                baseURL: "http://two.example.com",
                username: "u",
                password: "p",
                userAgent: ""
            )
        ]

        let start = try #require(ISO8601DateParser.parse("2026-11-28T15:00:00Z"))
        let end = try #require(ISO8601DateParser.parse("2026-11-28T17:00:00Z"))

        let event = SportsEvent(
            id: "event-pl-1",
            title: "Premier League: Manchester United vs Brentford",
            subtitle: nil,
            description: nil,
            sportType: "Football",
            competition: "Premier League",
            startAt: start,
            endAt: end,
            broadcasts: [
                EventBroadcast(
                    id: "b1",
                    country: "PT",
                    region: .pt,
                    channelID: "nos-pt:DAZN1.uk",
                    strippedChannelID: "DAZN1.uk",
                    channelName: "DAZN 1",
                    canonicalNetworkID: "dazn_1_pt",
                    sourceTitle: nil,
                    startAt: start,
                    endAt: end
                ),
                EventBroadcast(
                    id: "b2",
                    country: "FR",
                    region: .fr,
                    channelID: "CanalPlusFoot.fr",
                    strippedChannelID: "CanalPlusFoot.fr",
                    channelName: "CANAL+FOOT",
                    canonicalNetworkID: "canal_plus_foot_fr",
                    sourceTitle: nil,
                    startAt: start,
                    endAt: end
                )
            ]
        )

        func makeChannel(
            serverID: UUID,
            streamID: Int,
            rawName: String,
            category: String,
            epgID: String = "",
            isFavorite: Bool = false
        ) -> LiveChannelSnapshot {
            let norm = ChannelNormalizer.normalize(name: rawName, categoryName: category)
            return LiveChannelSnapshot(
                id: "\(serverID.uuidString):\(streamID)",
                serverID: serverID,
                streamID: streamID,
                name: rawName,
                normalizedName: norm.cleanedName,
                canonicalNetworkID: norm.canonicalNetworkID,
                region: norm.region,
                resolutionTier: norm.resolutionTier,
                fpsHint: norm.fpsHint,
                isRaw: norm.isRaw,
                isBackup: norm.isBackup,
                isEventChannel: norm.isEventChannel,
                categoryID: "1",
                categoryName: category,
                epgChannelID: epgID,
                iconURL: "",
                isFavorite: isFavorite
            )
        }

        let channels: [LiveChannelSnapshot] = [
            // Tier 1: PPV Event feed using Man Utd alias
            makeChannel(
                serverID: server1ID,
                streamID: 101,
                rawName: "EPL PPV 02: Man Utd vs Brentford FHD 60fps",
                category: "UK PPV Events"
            ),
            // Tier 2: Exact EPG ID match for France
            makeChannel(
                serverID: server2ID,
                streamID: 102,
                rawName: "FR: C+ Foot UHD",
                category: "France Sports",
                epgID: "CanalPlusFoot.fr"
            ),
            // Tier 3: Network match for PT (DAZN Eleven 1 -> dazn_1_pt)
            makeChannel(
                serverID: server1ID,
                streamID: 103,
                rawName: "PT | DAZN Eleven 1 HD",
                category: "Portugal"
            ),
            // Should NOT match: German DAZN 1 must not match Portuguese DAZN 1
            makeChannel(
                serverID: server1ID,
                streamID: 104,
                rawName: "DE | DAZN 1 FHD",
                category: "Germany"
            ),
            // Should NOT match: different matchup on PPV
            makeChannel(
                serverID: server1ID,
                streamID: 105,
                rawName: "EPL PPV 03: Arsenal vs Chelsea FHD",
                category: "UK PPV Events"
            )
        ]

        let matcher = EventChannelMatcher()
        let matchesByEvent = await matcher.match(
            events: [event],
            channels: channels,
            serversByID: serversByID,
            preferredRegions: BroadcastRegion.priorityRegions
        )

        let matched = try #require(matchesByEvent[event.id])
        #expect(matched.count == 3)
        #expect(matched[0].channel.streamID == 101)
        #expect(matched[0].matchTier == .eventNameMatch)
        #expect(matched[1].channel.streamID == 102)
        #expect(matched[1].matchTier == .epgIDMatch)
        #expect(matched[2].channel.streamID == 103)
        #expect(matched[2].matchTier == .networkMatch)
    }

    @Test("Applies number-safe, qualifier-safe Tier 4 fuzzy matching without false positives")
    func tier4FuzzyMatchingRespectsNumbersAndQualifiers() async throws {
        func makeBroadcast(
            id: String = "b1",
            country: String,
            region: BroadcastRegion,
            channelName: String,
            canonicalNetworkID: String? = nil
        ) -> EventBroadcast {
            EventBroadcast(
                id: id,
                country: country,
                region: region,
                channelID: id,
                strippedChannelID: id,
                channelName: channelName,
                canonicalNetworkID: canonicalNetworkID,
                sourceTitle: nil,
                startAt: nil,
                endAt: nil
            )
        }

        func fuzzyScore(rawName: String, category: String, against broadcast: EventBroadcast) -> Int? {
            let norm = ChannelNormalizer.normalize(name: rawName, categoryName: category)
            return FuzzyChannelMatcher.score(
                channelName: norm.cleanedName,
                channelRegion: norm.region,
                against: broadcast
            )
        }

        // Positive fuzzy matches
        let ptSportTV2 = makeBroadcast(country: "Portugal", region: .pt, channelName: "Sport TV2")
        #expect(fuzzyScore(rawName: "PT: Canal Sport TV 2 Direto", category: "Portugal", against: ptSportTV2) != nil)

        let caSportsnetOntario = makeBroadcast(country: "Canada", region: .ca, channelName: "Sportsnet (Ontario)")
        #expect(fuzzyScore(rawName: "CA | Sports Net Regional Ontario", category: "Canada", against: caSportsnetOntario) != nil)

        let esMovistar = makeBroadcast(country: "Spain", region: .es, channelName: "Movistar Deportes")
        #expect(fuzzyScore(rawName: "ES | Movistar Deportes Extra", category: "Spain", against: esMovistar) != nil)

        // Strict negative fuzzy guards (numbers, plus qualifier, and region mismatches)
        let usESPN = makeBroadcast(country: "United States", region: .us, channelName: "ESPN")
        #expect(fuzzyScore(rawName: "US | ESPN 2", category: "USA", against: usESPN) == nil)
        #expect(fuzzyScore(rawName: "US | ESPN+", category: "USA", against: usESPN) == nil)

        let caTSN1 = makeBroadcast(country: "Canada", region: .ca, channelName: "TSN 1")
        #expect(fuzzyScore(rawName: "CA | TSN 4", category: "Canada", against: caTSN1) == nil)

        let ptDAZN1 = makeBroadcast(country: "Portugal", region: .pt, channelName: "DAZN 1")
        #expect(fuzzyScore(rawName: "DE | DAZN 1", category: "Germany", against: ptDAZN1) == nil)

        // End-to-end Tier 4 EventChannelMatcher verification
        let serverID = UUID()
        let serversByID: [UUID: ServerSummary] = [
            serverID: ServerSummary(
                id: serverID,
                name: "Primary",
                colorToken: .blue,
                preferredFormat: .ts,
                baseURL: "https://example.com",
                username: "user",
                password: "password",
                userAgent: "WhatsOnLive"
            )
        ]

        func snapshot(streamID: Int, rawName: String, category: String) -> LiveChannelSnapshot {
            let norm = ChannelNormalizer.normalize(name: rawName, categoryName: category)
            return LiveChannelSnapshot(
                id: "\(serverID.uuidString):\(streamID)",
                serverID: serverID,
                streamID: streamID,
                name: rawName,
                normalizedName: norm.cleanedName,
                canonicalNetworkID: norm.canonicalNetworkID,
                region: norm.region,
                resolutionTier: norm.resolutionTier,
                fpsHint: norm.fpsHint,
                isRaw: norm.isRaw,
                isBackup: norm.isBackup,
                isEventChannel: norm.isEventChannel,
                categoryID: "1",
                categoryName: category,
                epgChannelID: "",
                iconURL: "",
                isFavorite: false
            )
        }

        let matchingChannel = snapshot(streamID: 201, rawName: "PT: Canal Sport TV 2 Direto", category: "Portugal")
        let wrongNumberChannel = snapshot(streamID: 202, rawName: "PT: Canal Sport TV 4 Direto", category: "Portugal")
        #expect(matchingChannel.canonicalNetworkID == nil)

        let now = Date.now
        let event = SportsEvent(
            id: "evt-fuzzy",
            title: "Benfica vs Sporting",
            subtitle: nil,
            description: nil,
            sportType: "Football",
            competition: "Liga Portugal",
            startAt: now.addingTimeInterval(-600),
            endAt: now.addingTimeInterval(3600),
            broadcasts: [ptSportTV2]
        )

        let matcher = EventChannelMatcher()
        let results = await matcher.match(
            events: [event],
            channels: [matchingChannel, wrongNumberChannel],
            serversByID: serversByID,
            preferredRegions: BroadcastRegion.priorityRegions
        )

        let matched = try #require(results[event.id])
        #expect(matched.count == 1)
        #expect(matched[0].channel.streamID == 201)
        #expect(matched[0].matchTier == .fuzzyNameMatch)
    }

    @Test("Preserves Tier 4 compact-key matches for short or split tokens when indexed")
    func tier4CompactKeyMatchesShortTokens() async throws {
        let serverID = UUID()
        let serversByID: [UUID: ServerSummary] = [
            serverID: ServerSummary(
                id: serverID,
                name: "Primary",
                colorToken: .blue,
                preferredFormat: .ts,
                baseURL: "https://example.com",
                username: "u",
                password: "p",
                userAgent: ""
            )
        ]

        let norm = ChannelNormalizer.normalize(name: "PT | Z 9 HD", categoryName: "Portugal")
        #expect(norm.canonicalNetworkID == nil)

        let shortChannel = LiveChannelSnapshot(
            id: "\(serverID.uuidString):301",
            serverID: serverID,
            streamID: 301,
            name: "PT | Z 9 HD",
            normalizedName: norm.cleanedName,
            canonicalNetworkID: norm.canonicalNetworkID,
            region: norm.region,
            resolutionTier: norm.resolutionTier,
            fpsHint: norm.fpsHint,
            isRaw: norm.isRaw,
            isBackup: norm.isBackup,
            isEventChannel: norm.isEventChannel,
            categoryID: "1",
            categoryName: "Portugal",
            epgChannelID: "",
            iconURL: "",
            isFavorite: false
        )

        let now = Date.now
        let event = SportsEvent(
            id: "evt-compact",
            title: "Porto vs Braga",
            subtitle: nil,
            description: nil,
            sportType: "Football",
            competition: "Liga Portugal",
            startAt: now.addingTimeInterval(-300),
            endAt: now.addingTimeInterval(3600),
            broadcasts: [
                EventBroadcast(
                    id: "b-compact",
                    country: "PT",
                    region: .pt,
                    channelID: "z9.pt",
                    strippedChannelID: "z9.pt",
                    channelName: "Z9",
                    canonicalNetworkID: nil,
                    sourceTitle: nil,
                    startAt: now,
                    endAt: now.addingTimeInterval(3600)
                )
            ]
        )

        let matcher = EventChannelMatcher()
        let results = await matcher.match(
            events: [event],
            channels: [shortChannel],
            serversByID: serversByID,
            preferredRegions: BroadcastRegion.priorityRegions
        )

        let matched = try #require(results[event.id])
        #expect(matched.count == 1)
        #expect(matched[0].channel.streamID == 301)
        #expect(matched[0].matchTier == .fuzzyNameMatch)
    }

    @Test("Normalizes and indexes 2,000 channels against 50 events accurately under 2 seconds")
    func indexedMatcherScalesEfficiently() async throws {
        let serverID = UUID()
        let serversByID: [UUID: ServerSummary] = [
            serverID: ServerSummary(
                id: serverID,
                name: "Large IPTV",
                colorToken: .blue,
                preferredFormat: .ts,
                baseURL: "https://example.com",
                username: "u",
                password: "p",
                userAgent: ""
            )
        ]

        let clock = ContinuousClock()
        let start = clock.now

        var channels: [LiveChannelSnapshot] = []
        channels.reserveCapacity(2000)
        for index in 0..<2000 {
            let rawName: String
            let category: String
            let epgID: String
            switch index {
            case 42:
                rawName = "UK | Sky Sports Premier League FHD 50fps"
                category = "UK Sports"
                epgID = "SkySportsPL.uk"
            case 777:
                rawName = "FR-SP: CANAL+ FOOT UHD"
                category = "France Sports"
                epgID = "CanalPlusFoot.fr"
            case 1500:
                rawName = "US | ESPN 2 HD"
                category = "USA Sports"
                epgID = "ESPN2.us"
            default:
                rawName = "EU | Sports Feed \(index) FHD"
                category = "Europe General"
                epgID = "feed\(index).eu"
            }
            let norm = ChannelNormalizer.normalize(name: rawName, categoryName: category)
            channels.append(
                LiveChannelSnapshot(
                    id: "\(serverID.uuidString):\(index)",
                    serverID: serverID,
                    streamID: index,
                    name: rawName,
                    normalizedName: norm.cleanedName,
                    canonicalNetworkID: norm.canonicalNetworkID,
                    region: norm.region,
                    resolutionTier: norm.resolutionTier,
                    fpsHint: norm.fpsHint,
                    isRaw: norm.isRaw,
                    isBackup: norm.isBackup,
                    isEventChannel: norm.isEventChannel,
                    categoryID: "1",
                    categoryName: category,
                    epgChannelID: epgID,
                    iconURL: "",
                    isFavorite: false
                )
            )
        }

        let now = Date.now
        let events: [SportsEvent] = (0..<50).map { idx in
            let broadcasts: [EventBroadcast] = if idx % 2 == 0 {
                [
                    EventBroadcast(
                        id: "b-\(idx)",
                        country: "UK",
                        region: .uk,
                        channelID: "SkySportsPL.uk",
                        strippedChannelID: "SkySportsPL.uk",
                        channelName: "Sky Sports Premier League",
                        canonicalNetworkID: "sky_sports_premier_league_uk",
                        sourceTitle: nil,
                        startAt: now,
                        endAt: now.addingTimeInterval(7200)
                    )
                ]
            } else {
                [
                    EventBroadcast(
                        id: "b-\(idx)",
                        country: "US",
                        region: .us,
                        channelID: "ESPN2.us",
                        strippedChannelID: "ESPN2.us",
                        channelName: "ESPN 2",
                        canonicalNetworkID: "espn2_us",
                        sourceTitle: nil,
                        startAt: now,
                        endAt: now.addingTimeInterval(7200)
                    )
                ]
            }
            return SportsEvent(
                id: "evt-\(idx)",
                title: "Team A\(idx) vs Team B\(idx)",
                subtitle: nil,
                description: nil,
                sportType: "Football",
                competition: "League",
                startAt: now.addingTimeInterval(-300),
                endAt: now.addingTimeInterval(7200),
                broadcasts: broadcasts
            )
        }

        let matcher = EventChannelMatcher()
        let results = await matcher.match(
            events: events,
            channels: channels,
            serversByID: serversByID,
            preferredRegions: BroadcastRegion.priorityRegions
        )
        let elapsed = clock.now - start

        #expect(elapsed < .seconds(2))
        #expect(results.count == 50)
        #expect(results["evt-0"]?.first?.channel.streamID == 42)
        #expect(results["evt-1"]?.first?.channel.streamID == 1500)
    }
}
