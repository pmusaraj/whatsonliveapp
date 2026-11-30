import Foundation

struct HeyWhatsOnChannelAliasesResponse: Decodable, Sendable {
    let generatedAt: String?
    let version: Int?
    let entryCount: Int?
    let aliases: [HeyWhatsOnChannelAliasDTO]
}
