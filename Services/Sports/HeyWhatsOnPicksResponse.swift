import Foundation

struct HeyWhatsOnPicksResponse: Decodable, Sendable {
    let generatedAt: String
    let picks: [HeyWhatsOnPickDTO]
}
