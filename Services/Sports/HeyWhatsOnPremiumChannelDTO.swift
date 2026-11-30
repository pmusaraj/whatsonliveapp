import Foundation

struct HeyWhatsOnPremiumChannelDTO: Decodable, Sendable {
    let id: String
    let name: String
    let canonicalNetworkId: String?
    let logoUrl: String?
    let programs: [HeyWhatsOnPremiumProgramDTO]?
}
