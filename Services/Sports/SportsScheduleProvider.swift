import Foundation

protocol SportsScheduleProvider: Sendable {
    func fetchSportsFeed(forceRefresh: Bool) async throws -> SportsFeedResult
}
