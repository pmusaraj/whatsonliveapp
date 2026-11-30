import Foundation

struct GuideProgram: Identifiable, Hashable, Sendable {
    let id: String
    let channelID: String
    let title: String
    let subtitle: String?
    let descriptionText: String?
    let startAt: Date
    let endAt: Date
    let isFromSportsFeed: Bool

    func isLive(at now: Date) -> Bool {
        startAt <= now && endAt > now
    }

    func progress(at now: Date) -> Double {
        let duration = endAt.timeIntervalSince(startAt)
        guard duration > 0 else { return 0 }
        let elapsed = now.timeIntervalSince(startAt)
        return min(max(elapsed / duration, 0), 1)
    }
}
