import Foundation

struct HeyWhatsOnChannelDTO: Decodable, Sendable {
    let country: String
    let countryName: String?
    let channelId: String
    let channelName: String
    let canonicalNetworkId: String?
    let sourceTitle: String?
    let startAt: String?
    let endAt: String?

    init(
        country: String,
        countryName: String?,
        channelId: String,
        channelName: String,
        canonicalNetworkId: String? = nil,
        sourceTitle: String?,
        startAt: String?,
        endAt: String?
    ) {
        self.country = country
        self.countryName = countryName
        self.channelId = channelId
        self.channelName = channelName
        self.canonicalNetworkId = canonicalNetworkId
        self.sourceTitle = sourceTitle
        self.startAt = startAt
        self.endAt = endAt
    }
}
