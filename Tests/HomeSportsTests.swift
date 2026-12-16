import Foundation
import Testing
@testable import WhatsOnLive

struct HomeSportsTests {
    private func event(_ sport: String?, featured: Bool = false) -> SportsEvent {
        SportsEvent(
            id: UUID().uuidString, title: "Match", subtitle: nil, description: nil,
            sportType: sport, competition: "Football", startAt: .now, endAt: .distantFuture,
            broadcasts: [], isEditorsPick: featured
        )
    }

    @Test func stableTabsAndOverflow() {
        var sports = HomeSports()
        for sport in ["Hockey", "Hockey", "Golf", "Football", "Cycling", "Sports", "PPV", "Unknown", nil] {
            sports.include(event(sport))
        }
        #expect(sports.tabs.map(\.sport) == ["Football", "Hockey"])
        #expect(sports.tabs.map(\.count) == [1, 2])
        #expect(sports.more.map(\.sport) == ["Cycling", "Golf"])
    }

    @Test func seasonalPromotionRequiresAPick() {
        var sports = HomeSports()
        sports.include(event("Formula 1"))
        #expect(sports.tabs.isEmpty)
        #expect(sports.more.map(\.sport) == ["Formula 1"])
        sports.include(event("Formula 1", featured: true))
        sports.include(event("Golf", featured: true))
        #expect(sports.tabs.map(\.sport) == ["Formula 1"])
        #expect(sports.tabs.first?.count == 2)
        #expect(sports.more.map(\.sport) == ["Golf"])
    }

    @Test func radioWorksWithoutPlaylistOrEvents() {
        let stations = SportsRadio.stations
        #expect(!stations.isEmpty)
        #expect(Set(stations.map(\.id)).count == stations.count)
        for match in stations {
            #expect(match.isAudioOnlyStream)
            #expect(match.resolvedStreamURL?.scheme == "https")
            #expect(match.resolvedStreamURL?.host != nil)
            #expect(match.station.competitions.isEmpty)
        }
    }
}
