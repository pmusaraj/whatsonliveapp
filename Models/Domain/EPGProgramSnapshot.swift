import Foundation

struct EPGProgramSnapshot: Identifiable, Hashable, Sendable {
    let id: String
    let serverID: UUID
    let channelEPGID: String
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

    func toGuideProgram(channelID: String) -> GuideProgram {
        GuideProgram(
            id: "\(channelID):epg:\(id)",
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
