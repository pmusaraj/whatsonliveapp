import Foundation

struct FavoriteGuideRowData: Identifiable, Hashable, Sendable {
    let id: String
    let channel: ChannelBrowserItem
    let streamID: Int
    let programs: [GuideProgram]
}
