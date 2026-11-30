import Foundation

struct XtreamShortEPGResponse: Decodable, Sendable {
    let epgListings: [XtreamShortEPGListingDTO]?

    enum CodingKeys: String, CodingKey {
        case epgListings = "epg_listings"
    }
}
