import Foundation

enum ChannelGuideMode: Equatable, Sendable {
    case favorites
    case recent

    var tab: AppTab {
        switch self {
        case .favorites: .favorites
        case .recent: .recent
        }
    }

    var contextTitle: String {
        switch self {
        case .favorites: "Favorites"
        case .recent: "Recent"
        }
    }

    func restoreDestination(channelID: String) -> PlaybackRestoreDestination {
        switch self {
        case .favorites: .favorites(channelID: channelID)
        case .recent: .recent(channelID: channelID)
        }
    }

    func restoredChannelID(from destination: PlaybackRestoreDestination?) -> String? {
        switch (self, destination) {
        case (.favorites, .favorites(let channelID)):
            channelID
        case (.recent, .recent(let channelID)):
            channelID
        default:
            nil
        }
    }
}
