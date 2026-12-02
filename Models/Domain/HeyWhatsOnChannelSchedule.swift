import Foundation

struct HeyWhatsOnChannelSchedule: Identifiable, Hashable, Sendable {
    let id: String
    let region: BroadcastRegion
    let channelID: String
    let strippedChannelID: String
    let channelName: String
    let normalizedName: String
    let canonicalNetworkID: String?
    let programs: [ScheduleProgram]
}
