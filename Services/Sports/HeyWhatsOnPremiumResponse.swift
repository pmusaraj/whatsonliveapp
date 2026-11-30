import Foundation

struct HeyWhatsOnPremiumResponse: Decodable, Sendable {
    let country: String
    let countryName: String?
    let generatedAt: String
    let channels: [HeyWhatsOnPremiumChannelDTO]
}
