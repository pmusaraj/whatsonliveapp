import Foundation

struct RadioMultiplexShow: Identifiable, Hashable, Sendable {
    let id: String
    let stationID: String
    let stationName: String
    let shortName: String
    let showName: String
    let language: BroadcastLanguage
    let country: String
    let mediaKind: RadioMediaKind
    let competitions: [String]
    let eventIDs: [String]
    let eventCount: Int
    let summaryTitle: String
    let startAt: Date
    let endAt: Date

    func isLive(at now: Date) -> Bool {
        startAt <= now && endAt > now
    }

    func isUpcoming(at now: Date) -> Bool {
        startAt > now
    }
}
