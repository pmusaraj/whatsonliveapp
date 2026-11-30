import Foundation

struct EventBroadcast: Identifiable, Hashable, Sendable {
    let id: String
    let country: String
    let region: BroadcastRegion
    let channelID: String
    let strippedChannelID: String
    let channelName: String
    let canonicalNetworkID: String?
    let sourceTitle: String?
    let startAt: Date?
    let endAt: Date?
}
