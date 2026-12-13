import Foundation

struct SoccerRadioFeedResult: Sendable {
    let generatedAt: Date?
    let stations: [RadioStation]
    let multiplexes: [RadioMultiplexShow]
    let events: [SoccerRadioEvent]
    let fetchedAt: Date

    init(
        generatedAt: Date?,
        stations: [RadioStation],
        multiplexes: [RadioMultiplexShow],
        events: [SoccerRadioEvent],
        fetchedAt: Date = .now
    ) {
        self.generatedAt = generatedAt
        self.stations = stations
        self.multiplexes = multiplexes
        self.events = events
        self.fetchedAt = fetchedAt
    }
}
