import Foundation
import SwiftData

@Model
final class LiveChannel {
    #Index<LiveChannel>([\.serverID], [\.isFavorite], [\.lastWatchedAt], [\.serverID, \.categoryID])

    @Attribute(.unique) var id: String
    var serverID: UUID
    var streamID: Int
    var name: String
    var normalizedName: String
    var canonicalNetworkID: String?
    var regionRaw: String
    var resolutionTierRaw: Int
    var fpsHint: Int?
    var isRaw: Bool
    var isBackup: Bool
    var isEventChannel: Bool
    var categoryID: String
    var categoryName: String
    var epgChannelID: String
    var iconURL: String
    var isFavorite: Bool
    var directStreamURL: String = ""
    var streamUserAgent: String = ""
    var resolvedEPGChannelID: String = ""
    var lastWatchedAt: Date? = nil
    var isRadio: Bool = false
    var languageHint: String = ""

    init(
        serverID: UUID,
        streamID: Int,
        name: String,
        normalizedName: String,
        canonicalNetworkID: String?,
        region: BroadcastRegion,
        resolutionTier: ResolutionTier,
        fpsHint: Int?,
        isRaw: Bool,
        isBackup: Bool,
        isEventChannel: Bool,
        categoryID: String,
        categoryName: String,
        epgChannelID: String,
        iconURL: String,
        isFavorite: Bool = false,
        directStreamURL: String = "",
        streamUserAgent: String = "",
        resolvedEPGChannelID: String = "",
        lastWatchedAt: Date? = nil,
        isRadio: Bool = false,
        languageHint: String = ""
    ) {
        self.id = "\(serverID.uuidString):\(streamID)"
        self.serverID = serverID
        self.streamID = streamID
        self.name = name
        self.normalizedName = normalizedName
        self.canonicalNetworkID = canonicalNetworkID
        self.regionRaw = region.rawValue
        self.resolutionTierRaw = resolutionTier.rawValue
        self.fpsHint = fpsHint
        self.isRaw = isRaw
        self.isBackup = isBackup
        self.isEventChannel = isEventChannel
        self.categoryID = categoryID
        self.categoryName = categoryName
        self.epgChannelID = epgChannelID
        self.iconURL = iconURL
        self.isFavorite = isFavorite
        self.directStreamURL = directStreamURL
        self.streamUserAgent = streamUserAgent
        self.resolvedEPGChannelID = resolvedEPGChannelID
        self.lastWatchedAt = lastWatchedAt
        self.isRadio = isRadio
        self.languageHint = languageHint
    }

    var region: BroadcastRegion {
        BroadcastRegion(rawValue: regionRaw) ?? .other
    }

    var resolutionTier: ResolutionTier {
        ResolutionTier(rawValue: resolutionTierRaw) ?? .unknown
    }

    func toSnapshot(override: ChannelOverride? = nil) -> LiveChannelSnapshot {
        let effectiveRegion: BroadcastRegion = if let overrideRegion = override?.mappedRegionRaw,
                                                  let parsed = BroadcastRegion(rawValue: overrideRegion) {
            parsed
        } else {
            region
        }

        let effectiveNetworkID = override?.mappedNetworkID ?? canonicalNetworkID

        return LiveChannelSnapshot(
            id: id,
            serverID: serverID,
            streamID: streamID,
            name: name,
            normalizedName: normalizedName,
            canonicalNetworkID: effectiveNetworkID,
            region: effectiveRegion,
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
