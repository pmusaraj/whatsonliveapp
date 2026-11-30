import Foundation
import Testing
@testable import WhatsOnLive

@Suite("PPVChannelDiscovery")
struct PPVChannelDiscoveryTests {
    private func makeChannel(
        serverID: UUID,
        streamID: Int,
        rawName: String,
        category: String,
        epgID: String = ""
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
            categoryID: "ppv",
            categoryName: category,
            epgChannelID: epgID,
            iconURL: "",
            isFavorite: false
        )
    }

    @Test("Extracts PPV event info, detects placeholders, and rejects movie Box Office channels")
    func classifiesAndExtractsPPVChannels() throws {
        let ufc = try #require(
            PPVChannelClassifier.extractEventInfo(
                from: "PPV 01: UFC 315 - Adesanya vs Pereira FHD",
                categoryName: "PPV Events"
            )
        )
        #expect(ufc.sportType == "MMA")
        #expect(ufc.competition == "UFC")
        #expect(ufc.title.contains("Adesanya"))

        let nfl = try #require(
            PPVChannelClassifier.extractEventInfo(
                from: "NFL 04 | Chiefs @ Bills",
                categoryName: "US NFL"
            )
        )
        #expect(nfl.sportType == "American Football")
        #expect(nfl.competition == "NFL")

        let espnPlus = try #require(
            PPVChannelClassifier.extractEventInfo(
                from: "ESPN+ 12: Arsenal v Chelsea",
                categoryName: "ESPN+ Events"
            )
        )
        #expect(espnPlus.title == "Arsenal v Chelsea")

        #expect(PPVChannelClassifier.isPlaceholderOrOffline(name: "PPV 01"))
        #expect(PPVChannelClassifier.isPlaceholderOrOffline(name: "US PPV 05 | No Event"))
        #expect(PPVChannelClassifier.isPlaceholderOrOffline(name: "FR- Canal+live 12"))
        #expect(PPVChannelClassifier.isPlaceholderOrOffline(name: "US PPV 03 | Offline"))

        #expect(PPVChannelClassifier.extractEventInfo(from: "PPV 01", categoryName: "PPV Events") == nil)
        #expect(PPVChannelClassifier.extractEventInfo(from: "US PPV 05 | No Event", categoryName: "PPV") == nil)

        #expect(!PPVChannelClassifier.isPPVOrEventChannel(name: "Canal+ Box Office", categoryName: "French-FHD"))
        #expect(PPVChannelClassifier.isPPVOrEventChannel(name: "UK | Sky Sports Box Office PPV", categoryName: "UK"))
    }

    @Test("Groups PPV mirrors into one event and extracts events from active EPG on numbered slots")
    func extractsAndDeduplicatesPPVEvents() throws {
        let server1 = UUID()
        let server2 = UUID()
        let now = Date.now

        let channels = [
            makeChannel(serverID: server1, streamID: 1, rawName: "US | PPV 01: UFC 315 - Adesanya vs Pereira FHD", category: "PPV Events"),
            makeChannel(serverID: server2, streamID: 2, rawName: "UK: PPV 04 | Adesanya v Pereira 4K", category: "UK PPV"),
            makeChannel(serverID: server1, streamID: 3, rawName: "US | PPV 07", category: "PPV Events", epgID: "ppv7.us"),
            makeChannel(serverID: server1, streamID: 4, rawName: "US | PPV 08", category: "PPV Events")
        ]

        let epgByKey: [String: [EPGProgramSnapshot]] = [
            "\(server1.uuidString):ppv7.us": [
                EPGProgramSnapshot(
                    id: "epg-ppv7",
                    serverID: server1,
                    channelEPGID: "ppv7.us",
                    title: "Tyson Fury vs Oleksandr Usyk",
                    subtitle: "Heavyweight Boxing",
                    descriptionText: nil,
                    startAt: now.addingTimeInterval(-600),
                    endAt: now.addingTimeInterval(3600)
                )
            ]
        ]

        let extracted = XtreamEventExtractor.extractEvents(
            from: channels,
            epgProgramsByKey: epgByKey,
            now: now
        )

        #expect(extracted.count == 2)
        let ufcEvent = try #require(extracted.first { $0.displayTitle.contains("Adesanya") })
        #expect(ufcEvent.isPPV)
        #expect(ufcEvent.broadcasts.count == 2)

        let boxingEvent = try #require(extracted.first { $0.displayTitle.contains("Fury") })
        #expect(boxingEvent.isPPV)
        #expect(boxingEvent.sportType == "Boxing")
    }

    @Test("Aggregates duplicate matchups across editors picks, premium, and PPV feeds")
    func aggregatesAcrossFeedsWithoutDuplicates() {
        let now = Date.now
        let picksEvent = SportsEvent(
            id: "pick-1",
            title: "Premier League: Arsenal vs Chelsea",
            subtitle: nil,
            description: nil,
            sportType: "Football",
            competition: "Premier League",
            startAt: now,
            endAt: now.addingTimeInterval(7200),
            broadcasts: [
                EventBroadcast(
                    id: "b1",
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
        )

        let premiumEvent = SportsEvent(
            id: "prem-1",
            title: "Premier League: Arsenal v Chelsea",
            subtitle: nil,
            description: nil,
            sportType: "Football",
            competition: "Premier League",
            startAt: now.addingTimeInterval(300),
            endAt: now.addingTimeInterval(7200),
            broadcasts: [
                EventBroadcast(
                    id: "b2",
                    country: "PT",
                    region: .pt,
                    channelID: "DAZN1.pt",
                    strippedChannelID: "DAZN1.pt",
                    channelName: "DAZN 1",
                    canonicalNetworkID: "dazn_1_pt",
                    sourceTitle: nil,
                    startAt: now,
                    endAt: now.addingTimeInterval(7200)
                )
            ]
        )

        let ppvEvent = SportsEvent(
            id: "ppv:arsenal_chelsea",
            title: "Arsenal vs Chelsea",
            subtitle: nil,
            description: nil,
            sportType: "Football",
            competition: "Live PPV",
            startAt: now.addingTimeInterval(600),
            endAt: now.addingTimeInterval(7200),
            broadcasts: [],
            isPPV: true
        )

        let aggregated = SportsEventAggregator.aggregate(
            editorsPicks: [picksEvent],
            premiumEvents: [premiumEvent],
            ppvEvents: [ppvEvent]
        )

        #expect(aggregated.count == 1)
        #expect(aggregated[0].broadcasts.count == 2)
        #expect(aggregated[0].isPPV)
    }

    @Test("Marks Editor's Picks and preserves isEditorsPick across merges without marking non-pick events")
    func marksEditorsPicksAndPreservesFlagAcrossMerges() {
        let now = Date.now
        let pickEvent = SportsEvent(
            id: "pick-main",
            title: "Premier League: Arsenal vs Chelsea",
            subtitle: nil,
            description: nil,
            sportType: "Football",
            competition: "Premier League",
            startAt: now,
            endAt: now.addingTimeInterval(7200),
            broadcasts: []
        )

        let matchingPremium = SportsEvent(
            id: "prem-match",
            title: "Premier League: Arsenal v Chelsea",
            subtitle: nil,
            description: nil,
            sportType: "Football",
            competition: "Premier League",
            startAt: now.addingTimeInterval(180),
            endAt: now.addingTimeInterval(7200),
            broadcasts: []
        )

        let unmatchedPremium = SportsEvent(
            id: "prem-other",
            title: "ATP Tennis: Rome Quarterfinal",
            subtitle: nil,
            description: nil,
            sportType: "Tennis",
            competition: "ATP 1000",
            startAt: now.addingTimeInterval(600),
            endAt: now.addingTimeInterval(7200),
            broadcasts: []
        )

        let unmatchedPPV = SportsEvent(
            id: "ppv-other",
            title: "Saturday Fight Night Main Card",
            subtitle: nil,
            description: nil,
            sportType: "MMA",
            competition: "UFC",
            startAt: now.addingTimeInterval(900),
            endAt: now.addingTimeInterval(7200),
            broadcasts: [],
            isPPV: true
        )

        let aggregated = SportsEventAggregator.aggregate(
            editorsPicks: [pickEvent],
            premiumEvents: [matchingPremium, unmatchedPremium],
            ppvEvents: [unmatchedPPV]
        )

        #expect(aggregated.count == 3)
        let byID = Dictionary(uniqueKeysWithValues: aggregated.map { ($0.id, $0) })
        #expect(byID["pick-main"]?.isEditorsPick == true)
        #expect(byID["prem-other"]?.isEditorsPick == false)
        #expect(byID["ppv-other"]?.isEditorsPick == false)
    }

    @Test("Matches Tier 2a live EPG program titles and penalizes conflicting EPG matchups")
    func matchesLiveEPGAndPenalizesConflicts() async throws {
        let serverID = UUID()
        let now = Date.now
        let serversByID: [UUID: ServerSummary] = [
            serverID: ServerSummary(
                id: serverID,
                name: "Primary",
                colorToken: .blue,
                preferredFormat: .ts,
                baseURL: "https://example.com",
                username: "u",
                password: "p",
                userAgent: "WhatsOnLive"
            )
        ]

        let genericPPV = makeChannel(
            serverID: serverID,
            streamID: 501,
            rawName: "US | PPV 04",
            category: "PPV Events",
            epgID: "ppv4.us"
        )
        let conflictingESPN = makeChannel(
            serverID: serverID,
            streamID: 502,
            rawName: "US | ESPN 4K",
            category: "US Sports",
            epgID: "espn.conflict.us"
        )
        let matchingESPN = makeChannel(
            serverID: serverID,
            streamID: 503,
            rawName: "US | ESPN HD",
            category: "US Sports",
            epgID: "espn.clean.us"
        )

        let event = SportsEvent(
            id: "nba-1",
            title: "Boston Celtics vs Los Angeles Lakers",
            subtitle: nil,
            description: nil,
            sportType: "Basketball",
            competition: "NBA",
            startAt: now.addingTimeInterval(-600),
            endAt: now.addingTimeInterval(5400),
            broadcasts: [
                EventBroadcast(
                    id: "b-espn",
                    country: "US",
                    region: .us,
                    channelID: "ESPN.us",
                    strippedChannelID: "ESPN.us",
                    channelName: "ESPN",
                    canonicalNetworkID: "espn_us",
                    sourceTitle: nil,
                    startAt: now,
                    endAt: now.addingTimeInterval(5400)
                )
            ]
        )

        let epgByKey: [String: [EPGProgramSnapshot]] = [
            "\(serverID.uuidString):ppv4.us": [
                EPGProgramSnapshot(
                    id: "e1",
                    serverID: serverID,
                    channelEPGID: "ppv4.us",
                    title: "Celtics vs Lakers",
                    subtitle: "NBA Live",
                    descriptionText: nil,
                    startAt: now.addingTimeInterval(-600),
                    endAt: now.addingTimeInterval(5400)
                )
            ],
            "\(serverID.uuidString):espn.conflict.us": [
                EPGProgramSnapshot(
                    id: "e2",
                    serverID: serverID,
                    channelEPGID: "espn.conflict.us",
                    title: "Liverpool vs Manchester City",
                    subtitle: nil,
                    descriptionText: nil,
                    startAt: now.addingTimeInterval(-600),
                    endAt: now.addingTimeInterval(5400)
                )
            ],
            "\(serverID.uuidString):espn.clean.us": [
                EPGProgramSnapshot(
                    id: "e3",
                    serverID: serverID,
                    channelEPGID: "espn.clean.us",
                    title: "SportsCenter Pre-Game",
                    subtitle: nil,
                    descriptionText: nil,
                    startAt: now.addingTimeInterval(-600),
                    endAt: now.addingTimeInterval(5400)
                )
            ]
        ]

        let matcher = EventChannelMatcher()
        let results = await matcher.match(
            events: [event],
            channels: [genericPPV, conflictingESPN, matchingESPN],
            serversByID: serversByID,
            preferredRegions: BroadcastRegion.priorityRegions,
            epgProgramsByKey: epgByKey
        )

        let matched = try #require(results[event.id])
        #expect(matched.count == 3)
        #expect(matched[0].channel.streamID == 501)
        #expect(matched[0].matchTier == .epgProgramMatch)
        #expect(matched[1].channel.streamID == 503)
        #expect(matched[2].channel.streamID == 502)
        #expect(matched[2].matchReason.contains("EPG: Liverpool vs Manchester City"))
    }
}
