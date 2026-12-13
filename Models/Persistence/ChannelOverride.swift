import Foundation
import SwiftData

@Model
final class ChannelOverride {
    #Index<ChannelOverride>([\.serverID])

    @Attribute(.unique) var id: String
    var serverID: UUID
    var streamID: Int
    var mappedNetworkID: String?
    var mappedRegionRaw: String?
    var isHidden: Bool

    init(
        serverID: UUID,
        streamID: Int,
        mappedNetworkID: String? = nil,
        mappedRegionRaw: String? = nil,
        isHidden: Bool = false
    ) {
        self.id = "\(serverID.uuidString):\(streamID)"
        self.serverID = serverID
        self.streamID = streamID
        self.mappedNetworkID = mappedNetworkID
        self.mappedRegionRaw = mappedRegionRaw
        self.isHidden = isHidden
    }
}
