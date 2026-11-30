import Foundation

struct HeyWhatsOnPremiumProgramDTO: Decodable, Sendable {
    let title: String
    let subtitle: String?
    let description: String?
    let categories: [String]?
    let sportType: String?
    let competition: String?
    let isLive: Bool?
    let isReplay: Bool?
    let isPPV: Bool?
    let matchupKey: String?
    let startAt: String
    let endAt: String
}
