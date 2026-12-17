import Foundation
import Testing
@testable import WhatsOnLive

@Suite("LiveEPGResolver")
@MainActor
struct LiveEPGResolverTests {
    @Test("Resolves live programme with local EPG > HeyWhatsOn schedule > live SportsEvent priority and ignores expired/upcoming")
    func resolvesWithPriorityAndTimeBounds() {
        let serverID = UUID()
        let now = Date(timeIntervalSince1970: 1_760_000_000)

        let expiredLocal = EPGProgramSnapshot(
            id: "local-expired",
            serverID: serverID,
            channelEPGID: "sky.sports.1",
            title: "Earlier Match",
            subtitle: nil,
            descriptionText: nil,
            startAt: now.addingTimeInterval(-3600),
            endAt: now
        )
        let activeLocal = EPGProgramSnapshot(
            id: "local-active",
            serverID: serverID,
            channelEPGID: "sky.sports.1",
            title: "Arsenal vs Chelsea",
            subtitle: nil,
            descriptionText: nil,
            startAt: now.addingTimeInterval(-900),
            endAt: now.addingTimeInterval(2700)
        )
        let futureLocal = EPGProgramSnapshot(
            id: "local-future",
            serverID: serverID,
            channelEPGID: "sky.sports.1",
            title: "Late Highlights",
            subtitle: nil,
            descriptionText: nil,
            startAt: now.addingTimeInterval(3600),
            endAt: now.addingTimeInterval(5400)
        )

        let localEPGByKey: [String: [EPGProgramSnapshot]] = [
            "\(serverID.uuidString):sky.sports.1": [expiredLocal, activeLocal, futureLocal],
            "\(serverID.uuidString):future.only": [futureLocal]
        ]

        let hwoSchedules = [
            HeyWhatsOnChannelSchedule(
                id: "hwo:sky1",
                region: .uk,
                channelID: "sky.sports.1",
                strippedChannelID: "sky.sports.1",
                channelName: "Sky Sports 1",
                normalizedName: "sky sports 1",
                canonicalNetworkID: "sky-sports-1",
                programs: [
                    ScheduleProgram(
                        title: "HeyWhatsOn Fallback",
                        subtitle: nil,
                        descriptionText: nil,
                        startAt: now.addingTimeInterval(-600),
                        endAt: now.addingTimeInterval(1800)
                    )
                ]
            ),
            HeyWhatsOnChannelSchedule(
                id: "hwo:tnt1",
                region: .uk,
                channelID: "tnt.sports.1",
                strippedChannelID: "tnt.sports.1",
                channelName: "TNT Sports 1",
                normalizedName: "tnt sports 1",
                canonicalNetworkID: "tnt-sports-1",
                programs: [
                    ScheduleProgram(
                        title: "Expired TNT",
                        subtitle: nil,
                        descriptionText: nil,
                        startAt: now.addingTimeInterval(-1800),
                        endAt: now
                    ),
                    ScheduleProgram(
                        title: "Champions League Live",
                        subtitle: nil,
                        descriptionText: nil,
                        startAt: now.addingTimeInterval(-300),
                        endAt: now.addingTimeInterval(3300)
                    )
                ]
            )
        ]

        let ch1ID = "\(serverID.uuidString):101"
        let ch2ID = "\(serverID.uuidString):102"
        let ch3ID = "\(serverID.uuidString):103"
        let ch4ID = "\(serverID.uuidString):104"

        let snapshot1 = LiveChannelSnapshot(
            id: ch1ID,
            serverID: serverID,
            streamID: 101,
            name: "Sky Sports 1",
            normalizedName: "sky sports 1",
            canonicalNetworkID: "sky-sports-1",
            region: .uk,
            resolutionTier: .fhd,
            fpsHint: 50,
            isRaw: false,
            isBackup: false,
            isEventChannel: false,
            categoryID: "1",
            categoryName: "Sports",
            epgChannelID: "sky.sports.1",
            iconURL: "",
            isFavorite: false
        )
        let snapshot2 = LiveChannelSnapshot(
            id: ch2ID,
            serverID: serverID,
            streamID: 102,
            name: "TNT Sports 1",
            normalizedName: "tnt sports 1",
            canonicalNetworkID: "tnt-sports-1",
            region: .uk,
            resolutionTier: .fhd,
            fpsHint: 50,
            isRaw: false,
            isBackup: false,
            isEventChannel: false,
            categoryID: "1",
            categoryName: "Sports",
            epgChannelID: "tnt.sports.1",
            iconURL: "",
            isFavorite: false
        )
        let snapshot3 = LiveChannelSnapshot(
            id: ch3ID,
            serverID: serverID,
            streamID: 103,
            name: "ESPN Feed",
            normalizedName: "espn",
            canonicalNetworkID: nil,
            region: .us,
            resolutionTier: .hd,
            fpsHint: nil,
            isRaw: false,
            isBackup: false,
            isEventChannel: false,
            categoryID: "2",
            categoryName: "US Sports",
            epgChannelID: "espn.us",
            iconURL: "",
            isFavorite: false
        )
        let snapshot4 = LiveChannelSnapshot(
            id: ch4ID,
            serverID: serverID,
            streamID: 104,
            name: "Future Only Channel",
            normalizedName: "future only",
            canonicalNetworkID: nil,
            region: .other,
            resolutionTier: .hd,
            fpsHint: nil,
            isRaw: false,
            isBackup: false,
            isEventChannel: false,
            categoryID: "3",
            categoryName: "Other",
            epgChannelID: "future.only",
            iconURL: "",
            isFavorite: false
        )

        let matchedDirect1 = MatchedChannel(
            id: "direct:\(ch1ID)",
            channel: snapshot1,
            serverName: "Main",
            serverColorToken: .blue,
            preferredFormat: .ts,
            matchTier: .networkMatch,
            matchReason: "Sports",
            score: 80
        )
        let matchedDirect2 = MatchedChannel(
            id: "direct:\(ch2ID)",
            channel: snapshot2,
            serverName: "Main",
            serverColorToken: .blue,
            preferredFormat: .ts,
            matchTier: .networkMatch,
            matchReason: "Sports",
            score: 80
        )
        let matchedDirect3 = MatchedChannel(
            id: "direct:\(ch3ID)",
            channel: snapshot3,
            serverName: "Main",
            serverColorToken: .blue,
            preferredFormat: .ts,
            matchTier: .networkMatch,
            matchReason: "US Sports",
            score: 80
        )
        let matchedDirect4 = MatchedChannel(
            id: "direct:\(ch4ID)",
            channel: snapshot4,
            serverName: "Main",
            serverColorToken: .blue,
            preferredFormat: .ts,
            matchTier: .networkMatch,
            matchReason: "Other",
            score: 80
        )

        let liveSportEvent = SportsEvent(
            id: "ev-live",
            title: "NBA: Celtics vs Knicks",
            subtitle: nil,
            description: nil,
            sportType: "Basketball",
            competition: "NBA",
            startAt: now.addingTimeInterval(-1200),
            endAt: now.addingTimeInterval(2400),
            broadcasts: []
        )
        let liveEventsByChannelID = LiveEPGResolver.liveSportsEventsByChannelID(
            events: [liveSportEvent],
            matchedChannelsByEventID: ["ev-live": [matchedDirect1, matchedDirect3]],
            at: now
        )

        let resolved = LiveEPGResolver.resolveCurrentPrograms(
            for: [matchedDirect1, matchedDirect2, matchedDirect3, matchedDirect4],
            localEPGByKey: localEPGByKey,
            heyWhatsOnSchedules: hwoSchedules,
            liveEventsByChannelID: liveEventsByChannelID,
            at: now
        )

        // Keyed by matched.channel.id (not "direct:...")
        #expect(resolved[matchedDirect1.id] == nil)
        // Priority: local EPG beats HeyWhatsOn & SportsEvent
        #expect(resolved[ch1ID]?.title == "Arsenal vs Chelsea")
        // Priority: HeyWhatsOn live programme beats expired entries
        #expect(resolved[ch2ID]?.title == "Champions League Live")
        // Priority: falls back to live matched SportsEvent displayTitle
        #expect(resolved[ch3ID]?.title == "Celtics vs Knicks")
        // Future/expired programmes do not match
        #expect(resolved[ch4ID] == nil)
    }

    @Test("Resolves browser items and clamps LiveProgramSummary progress and bounds")
    func resolvesBrowserItemsAndClampsProgress() {
        let serverID = UUID()
        let start = Date(timeIntervalSince1970: 1_760_000_000)
        let end = start.addingTimeInterval(3600)
        let summary = LiveProgramSummary(title: "Live Show", startAt: start, endAt: end)

        #expect(!summary.isLive(at: start.addingTimeInterval(-1)))
        #expect(summary.isLive(at: start))
        #expect(summary.isLive(at: start.addingTimeInterval(1800)))
        #expect(!summary.isLive(at: end))

        #expect(summary.progress(at: start.addingTimeInterval(-600)) == 0)
        #expect(summary.progress(at: start) == 0)
        #expect(summary.progress(at: start.addingTimeInterval(1800)) == 0.5)
        #expect(summary.progress(at: end) == 1)
        #expect(summary.progress(at: end.addingTimeInterval(600)) == 1)

        let item = ChannelBrowserItem(
            id: "\(serverID.uuidString):201",
            serverID: serverID,
            serverName: "Main IPTV",
            serverColorToken: .blue,
            name: "UK: TNT Sports 1 HD",
            categoryID: "1",
            categoryKey: "\(serverID.uuidString):1",
            categoryName: "Sports",
            epgChannelID: "",
            iconURL: "",
            region: .uk,
            resolutionLabel: "HD",
            fpsLabel: nil,
            isAdult: false,
            isFavorite: false,
            searchableText: ""
        )

        let schedule = HeyWhatsOnChannelSchedule(
            id: "hwo:tnt",
            region: .uk,
            channelID: "tnt1.uk",
            strippedChannelID: "tnt1.uk",
            channelName: "TNT Sports 1",
            normalizedName: "tnt sports 1",
            canonicalNetworkID: nil,
            programs: [
                ScheduleProgram(
                    title: "Pre-Match",
                    subtitle: nil,
                    descriptionText: nil,
                    startAt: start,
                    endAt: end
                )
            ]
        )

        let resolved = LiveEPGResolver.resolveCurrentPrograms(
            for: [item],
            localEPGByKey: [:],
            heyWhatsOnSchedules: [schedule],
            liveEventsByChannelID: [:],
            at: start.addingTimeInterval(600)
        )
        #expect(resolved[item.id]?.title == "Pre-Match")
    }

    @Test("Indexed EPG resolver handles exact ID, canonical network, compact match, token fuzzy match, and async execution")
    func indexedEPGMatchingAndAsyncExecution() async {
        let serverID = UUID()
        let start = Date(timeIntervalSince1970: 1_760_000_000)
        let end = start.addingTimeInterval(3600)
        let now = start.addingTimeInterval(900)

        let schedules = [
            HeyWhatsOnChannelSchedule(
                id: "hwo:exact",
                region: .uk,
                channelID: "exact.epg",
                strippedChannelID: "exact.epg",
                channelName: "Exact Channel",
                normalizedName: "exact channel",
                canonicalNetworkID: nil,
                programs: [ScheduleProgram(title: "Exact Show", subtitle: nil, descriptionText: nil, startAt: start, endAt: end)]
            ),
            HeyWhatsOnChannelSchedule(
                id: "hwo:canon",
                region: .uk,
                channelID: "f1.epg",
                strippedChannelID: "f1.epg",
                channelName: "Sky Sports F1",
                normalizedName: "sky sports f1",
                canonicalNetworkID: "sky-f1",
                programs: [ScheduleProgram(title: "Qualifying Live", subtitle: nil, descriptionText: nil, startAt: start, endAt: end)]
            ),
            HeyWhatsOnChannelSchedule(
                id: "hwo:compact",
                region: .uk,
                channelID: "skysport1.epg",
                strippedChannelID: "skysport1.epg",
                channelName: "SkySport 1",
                normalizedName: "skysport 1",
                canonicalNetworkID: nil,
                programs: [ScheduleProgram(title: "Compact Match Show", subtitle: nil, descriptionText: nil, startAt: start, endAt: end)]
            ),
            HeyWhatsOnChannelSchedule(
                id: "hwo:token",
                region: .uk,
                channelID: "ireland.epg",
                strippedChannelID: "ireland.epg",
                channelName: "TNT Sports Ireland Replay",
                normalizedName: "tnt sports ireland replay",
                canonicalNetworkID: nil,
                programs: [ScheduleProgram(title: "Token Fuzzy Show", subtitle: nil, descriptionText: nil, startAt: start, endAt: end)]
            )
        ]

        let exactItem = ChannelBrowserItem(
            id: "\(serverID.uuidString):1",
            serverID: serverID,
            serverName: "Main",
            serverColorToken: .blue,
            name: "Unrelated Name",
            categoryID: "1",
            categoryKey: "\(serverID.uuidString):1",
            categoryName: "Sports",
            epgChannelID: "exact.epg",
            iconURL: "",
            region: .uk,
            resolutionLabel: "HD",
            fpsLabel: nil,
            isAdult: false,
            isFavorite: false,
            searchableText: ""
        )
        let canonicalItem = ChannelBrowserItem(
            id: "\(serverID.uuidString):2",
            serverID: serverID,
            serverName: "Main",
            serverColorToken: .blue,
            name: "Custom Formula Feed",
            categoryID: "1",
            categoryKey: "\(serverID.uuidString):1",
            categoryName: "Sports",
            epgChannelID: "",
            iconURL: "",
            region: .uk,
            resolutionLabel: "HD",
            fpsLabel: nil,
            isAdult: false,
            isFavorite: false,
            searchableText: "",
            normalizedName: "custom formula feed",
            canonicalNetworkID: "sky-f1"
        )
        let compactItem = ChannelBrowserItem(
            id: "\(serverID.uuidString):3",
            serverID: serverID,
            serverName: "Main",
            serverColorToken: .blue,
            name: "Sky Sport 1",
            categoryID: "1",
            categoryKey: "\(serverID.uuidString):1",
            categoryName: "Sports",
            epgChannelID: "",
            iconURL: "",
            region: .uk,
            resolutionLabel: "HD",
            fpsLabel: nil,
            isAdult: false,
            isFavorite: false,
            searchableText: "",
            normalizedName: "sky sport 1"
        )
        let tokenItem = ChannelBrowserItem(
            id: "\(serverID.uuidString):4",
            serverID: serverID,
            serverName: "Main",
            serverColorToken: .blue,
            name: "TNT Sports Ireland",
            categoryID: "1",
            categoryKey: "\(serverID.uuidString):1",
            categoryName: "Sports",
            epgChannelID: "",
            iconURL: "",
            region: .uk,
            resolutionLabel: "HD",
            fpsLabel: nil,
            isAdult: false,
            isFavorite: false,
            searchableText: "",
            normalizedName: "tnt sports ireland"
        )

        let asyncItemsResult = await LiveEPGResolver.resolveCurrentProgramsAsync(
            for: [exactItem, canonicalItem, compactItem, tokenItem],
            localEPGByKey: [:],
            heyWhatsOnSchedules: schedules,
            liveEventsByChannelID: [:],
            at: now
        )
        #expect(asyncItemsResult[exactItem.id]?.title == "Exact Show")
        #expect(asyncItemsResult[canonicalItem.id]?.title == "Qualifying Live")
        #expect(asyncItemsResult[compactItem.id]?.title == "Compact Match Show")
        #expect(asyncItemsResult[tokenItem.id]?.title == "Token Fuzzy Show")

        let matchedCompact = MatchedChannel(
            id: "direct:\(compactItem.id)",
            channel: LiveChannelSnapshot(
                id: compactItem.id,
                serverID: serverID,
                streamID: 3,
                name: compactItem.name,
                normalizedName: "sky sport 1",
                canonicalNetworkID: nil,
                region: .uk,
                resolutionTier: .hd,
                fpsHint: nil,
                isRaw: false,
                isBackup: false,
                isEventChannel: false,
                categoryID: "1",
                categoryName: "Sports",
                epgChannelID: "",
                iconURL: "",
                isFavorite: false
            ),
            serverName: "Main",
            serverColorToken: .blue,
            preferredFormat: .ts,
            matchTier: .networkMatch,
            matchReason: "Sports",
            score: 80
        )
        let asyncChannelsResult = await LiveEPGResolver.resolveCurrentProgramsAsync(
            for: [matchedCompact],
            localEPGByKey: [:],
            heyWhatsOnSchedules: schedules,
            liveEventsByChannelID: [:],
            at: now
        )
        #expect(asyncChannelsResult[compactItem.id]?.title == "Compact Match Show")
    }
}
