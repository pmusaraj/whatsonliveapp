import Foundation

struct ChannelBrowserItem: Identifiable, Hashable, Sendable {
    let id: String
    let serverID: UUID
    let serverName: String
    let serverColorToken: ServerColorToken
    let name: String
    let categoryID: String
    let categoryKey: String
    let categoryName: String
    let epgChannelID: String
    let iconURL: String
    let region: BroadcastRegion
    let resolutionLabel: String?
    let fpsLabel: String?
    let isAdult: Bool
    var isFavorite: Bool
    let searchableText: String
    var normalizedName: String = ""
    var resolvedEPGChannelID: String = ""
    var canonicalNetworkID: String? = nil
}
