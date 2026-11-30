import Foundation

struct SportsFeedResult: Sendable {
    let generatedAt: Date?
    let events: [SportsEvent]
}
