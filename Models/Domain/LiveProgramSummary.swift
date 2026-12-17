import Foundation

struct LiveProgramSummary: Hashable, Sendable {
    let title: String
    let startAt: Date
    let endAt: Date

    func isLive(at now: Date) -> Bool {
        startAt <= now && endAt > now
    }

    func progress(at now: Date) -> Double {
        let duration = endAt.timeIntervalSince(startAt)
        guard duration > 0 else { return 0 }
        return min(max(now.timeIntervalSince(startAt) / duration, 0), 1)
    }

    var timeRangeText: String {
        "\(startAt.formatted(.dateTime.hour().minute())) – \(endAt.formatted(.dateTime.hour().minute()))"
    }
}
