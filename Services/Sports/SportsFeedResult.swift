import Foundation

struct SportsFeedResult: Sendable {
    let generatedAt: Date?
    let events: [SportsEvent]
    let fetchedAt: Date

    init(generatedAt: Date?, events: [SportsEvent], fetchedAt: Date = .now) {
        self.generatedAt = generatedAt
        self.events = events
        self.fetchedAt = fetchedAt
    }
}
