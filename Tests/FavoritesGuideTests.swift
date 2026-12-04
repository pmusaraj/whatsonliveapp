import Foundation
import Testing
@testable import WhatsOnLive

@Suite("FavoritesGuide")
@MainActor
struct FavoritesGuideTests {
    @Test("Computes 30-minute timeline boundaries, offsets, and clamped program frames")
    func computesTimelineMetricsCorrectly() {
        var calendar = Calendar.current
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        let components = DateComponents(year: 2026, month: 11, day: 28, hour: 14, minute: 47, second: 22)
        let reference = calendar.date(from: components) ?? .now

        let metrics = GuideTimelineMetrics(referenceDate: reference, isRegularWidth: false)
        let flooredComponents = Calendar.current.dateComponents([.minute, .second], from: metrics.windowStart)
        #expect(flooredComponents.minute == 30)
        #expect(flooredComponents.second == 0)

        let thirtyMinutesLater = metrics.windowStart.addingTimeInterval(1800)
        #expect(metrics.xOffset(for: thirtyMinutesLater) == metrics.slotWidth)

        let earlyProgram = GuideProgram(
            id: "early",
            channelID: "ch1",
            title: "Pre-Show",
            subtitle: nil,
            descriptionText: nil,
            startAt: metrics.windowStart.addingTimeInterval(-1800),
            endAt: thirtyMinutesLater,
            isFromSportsFeed: false
        )
        let frame = metrics.frame(for: earlyProgram)
        #expect(frame?.x == 0)
        #expect(frame?.width == metrics.slotWidth)

        let outsideProgram = GuideProgram(
            id: "past",
            channelID: "ch1",
            title: "Ended",
            subtitle: nil,
            descriptionText: nil,
            startAt: metrics.windowStart.addingTimeInterval(-3600),
            endAt: metrics.windowStart.addingTimeInterval(-1800),
            isFromSportsFeed: false
        )
        #expect(metrics.frame(for: outsideProgram) == nil)
    }

    @Test("Prefers non-overlapping EPG programs and falls back to matched sports events")
    func mergesEPGAndSportsEventsCleanly() {
        let base = GuideTimelineMetrics.floorToHalfHour(.now)
        let windowEnd = base.addingTimeInterval(16 * 1800)

        let epg1 = GuideProgram(
            id: "epg1",
            channelID: "ch1",
            title: "Live Match",
            subtitle: nil,
            descriptionText: nil,
            startAt: base,
            endAt: base.addingTimeInterval(5400),
            isFromSportsFeed: false
        )
        let overlappingEPG2 = GuideProgram(
            id: "epg2",
            channelID: "ch1",
            title: "Post Match",
            subtitle: nil,
            descriptionText: nil,
            startAt: base.addingTimeInterval(3600),
            endAt: base.addingTimeInterval(7200),
            isFromSportsFeed: false
        )

        let sportsEvent = SportsEvent(
            id: "evt1",
            title: "Real Madrid vs Barcelona",
            subtitle: nil,
            description: nil,
            sportType: "Football",
            competition: "La Liga",
            startAt: base,
            endAt: base.addingTimeInterval(7200),
            broadcasts: []
        )

        let mergedWithEPG = FavoritesGuideViewModel.mergePrograms(
            epgPrograms: [epg1, overlappingEPG2],
            matchedEvents: [sportsEvent],
            channelID: "ch1",
            windowStart: base,
            windowEnd: windowEnd
        )
        #expect(mergedWithEPG.count == 2)
        #expect(mergedWithEPG[0].title == "Live Match")
        #expect(mergedWithEPG[1].startAt == mergedWithEPG[0].endAt)
        #expect(!mergedWithEPG[0].isFromSportsFeed)

        let fallbackPrograms = FavoritesGuideViewModel.mergePrograms(
            epgPrograms: [],
            matchedEvents: [sportsEvent, sportsEvent],
            channelID: "ch1",
            windowStart: base,
            windowEnd: windowEnd
        )
        #expect(fallbackPrograms.count == 1)
        #expect(fallbackPrograms[0].title == "Real Madrid vs Barcelona")
        #expect(fallbackPrograms[0].subtitle == "La Liga")
        #expect(fallbackPrograms[0].isFromSportsFeed)
    }

    @Test("Positions No data placeholder at start of first time slot regardless of mid-slot reference time")
    func positionsNoDataPlaceholderAtStartOfTimeSlot() {
        var calendar = Calendar.current
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        let components = DateComponents(year: 2026, month: 12, day: 3, hour: 19, minute: 18, second: 0)
        let midSlotReference = calendar.date(from: components) ?? .now

        let metrics = GuideTimelineMetrics(referenceDate: midSlotReference, isRegularWidth: false)
        let noDataFrame = metrics.noDataFrame

        #expect(noDataFrame.x == 0)
        #expect(noDataFrame.width == min(metrics.slotWidth * 4, metrics.totalWidth))
        #expect(metrics.xOffset(for: midSlotReference) > 0)
    }
}
