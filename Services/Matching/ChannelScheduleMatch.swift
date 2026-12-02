import Foundation

struct ChannelScheduleMatch: Hashable, Sendable {
    let schedule: HeyWhatsOnChannelSchedule
    let kind: ChannelScheduleMatchKind
    let score: Int
}
