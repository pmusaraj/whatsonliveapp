import Foundation

struct HeyWhatsOnChannelAliasDTO: Decodable, Sendable {
    let alias: String
    let normalizedAlias: String?
    let country: String
    let targetXmltvId: String
    let targetName: String
    let canonicalNetworkId: String?
    let isSports: Bool?

    init(
        alias: String,
        normalizedAlias: String? = nil,
        country: String,
        targetXmltvId: String,
        targetName: String,
        canonicalNetworkId: String? = nil,
        isSports: Bool? = nil
    ) {
        self.alias = alias
        self.normalizedAlias = normalizedAlias
        self.country = country
        self.targetXmltvId = targetXmltvId
        self.targetName = targetName
        self.canonicalNetworkId = canonicalNetworkId
        self.isSports = isSports
    }
}
