import Foundation

struct LiveChannelSnapshot: Identifiable, Hashable, Sendable {
    let id: String
    let serverID: UUID
    let streamID: Int
    let name: String
    let normalizedName: String
    let canonicalNetworkID: String?
    let region: BroadcastRegion
    let resolutionTier: ResolutionTier
    let fpsHint: Int?
    let isRaw: Bool
    let isBackup: Bool
    let isEventChannel: Bool
    let categoryID: String
    let categoryName: String
    let epgChannelID: String
    let iconURL: String
    let isFavorite: Bool
    var directStreamURL: String = ""
    var streamUserAgent: String = ""
    var resolvedEPGChannelID: String = ""
    var isRadio: Bool = false
    var languageHint: String = ""

    func withFavorite(_ isFavorite: Bool) -> LiveChannelSnapshot {
        LiveChannelSnapshot(
            id: id,
            serverID: serverID,
            streamID: streamID,
            name: name,
            normalizedName: normalizedName,
            canonicalNetworkID: canonicalNetworkID,
            region: region,
            resolutionTier: resolutionTier,
            fpsHint: fpsHint,
            isRaw: isRaw,
            isBackup: isBackup,
            isEventChannel: isEventChannel,
            categoryID: categoryID,
            categoryName: categoryName,
            epgChannelID: epgChannelID,
            iconURL: iconURL,
            isFavorite: isFavorite,
            directStreamURL: directStreamURL,
            streamUserAgent: streamUserAgent,
            resolvedEPGChannelID: resolvedEPGChannelID,
            isRadio: isRadio,
            languageHint: languageHint
        )
    }
}
