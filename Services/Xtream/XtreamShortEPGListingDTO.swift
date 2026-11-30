import Foundation

struct XtreamShortEPGListingDTO: Decodable, Sendable {
    let id: FlexibleString?
    let title: FlexibleString?
    let description: FlexibleString?
    let start: FlexibleString?
    let end: FlexibleString?
    let startTimestamp: FlexibleString?
    let stopTimestamp: FlexibleString?

    enum CodingKeys: String, CodingKey {
        case id
        case title
        case description
        case start
        case end
        case startTimestamp = "start_timestamp"
        case stopTimestamp = "stop_timestamp"
    }
}
