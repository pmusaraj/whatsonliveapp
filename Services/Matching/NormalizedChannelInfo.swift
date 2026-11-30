import Foundation

struct NormalizedChannelInfo: Sendable, Equatable {
    let cleanedName: String
    let region: BroadcastRegion
    let resolutionTier: ResolutionTier
    let fpsHint: Int?
    let isRaw: Bool
    let isBackup: Bool
    let isEventChannel: Bool
    let canonicalNetworkID: String?
}
