import Foundation

struct XMLTVChannelTarget: Hashable, Sendable {
    let channelID: String
    let normalizedName: String
    let canonicalNetworkID: String?
    let region: BroadcastRegion
    let strippedEPGID: String
    let aliasXMLTVID: String?
}
