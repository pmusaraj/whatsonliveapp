import Foundation

struct XtreamLiveStreamDTO: Decodable, Sendable {
    let streamID: FlexibleInt
    let name: String
    let streamIcon: FlexibleString?
    let epgChannelID: FlexibleString?
    let categoryID: FlexibleString?
    let tvArchive: FlexibleInt?

    enum CodingKeys: String, CodingKey {
        case streamID = "stream_id"
        case name
        case streamIcon = "stream_icon"
        case epgChannelID = "epg_channel_id"
        case categoryID = "category_id"
        case tvArchive = "tv_archive"
    }
}
