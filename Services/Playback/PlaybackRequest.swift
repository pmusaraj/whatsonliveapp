import Foundation

struct PlaybackRequest: Equatable, Sendable {
    let url: URL
    let userAgent: String
    let autoDeinterlace: Bool
    let allowsPiP: Bool
    let serverID: UUID
    let channelID: String
}
