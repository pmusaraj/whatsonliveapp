import Foundation

struct SoccerRadioEvent: Identifiable, Hashable, Sendable {
    let id: String
    let matchupKey: String
    let title: String
    let competition: String
    let startAt: Date
    let endAt: Date
    let radioStationIDs: [String]

    func isLive(at now: Date) -> Bool {
        startAt <= now && endAt > now
    }

    func isStartingSoon(at now: Date, withinHours hours: Double = 3) -> Bool {
        startAt > now && startAt <= now.addingTimeInterval(hours * 3600)
    }

    func isUpcoming(at now: Date) -> Bool {
        startAt > now
    }
}
