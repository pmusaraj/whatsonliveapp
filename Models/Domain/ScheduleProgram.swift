import Foundation

struct ScheduleProgram: Hashable, Sendable {
    let title: String
    let subtitle: String?
    let descriptionText: String?
    let startAt: Date
    let endAt: Date

    func isLive(at now: Date) -> Bool {
        startAt <= now && endAt > now
    }

    func overlaps(start: Date, end: Date) -> Bool {
        endAt > start && startAt < end
    }

    func toGuideProgram(channelID: String, sourcePrefix: String) -> GuideProgram {
        GuideProgram(
            id: "\(channelID):\(sourcePrefix):\(Int(startAt.timeIntervalSince1970)):\(title)",
            channelID: channelID,
            title: title,
            subtitle: subtitle,
            descriptionText: descriptionText,
            startAt: startAt,
            endAt: endAt,
            isFromSportsFeed: false
        )
    }
}
