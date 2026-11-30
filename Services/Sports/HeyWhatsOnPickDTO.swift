import Foundation

struct HeyWhatsOnPickDTO: Decodable, Sendable {
    let id: String
    let country: String?
    let countryName: String?
    let channelId: String?
    let channelName: String?
    let title: String
    let subtitle: String?
    let description: String?
    let sportType: String?
    let competition: String?
    let highlightType: String?
    let isLive: Bool?
    let isPPV: Bool?
    let matchupKey: String?
    let startAt: String
    let endAt: String
    let channels: [HeyWhatsOnChannelDTO]?
}
