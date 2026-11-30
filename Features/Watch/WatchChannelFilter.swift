import Foundation

enum WatchChannelFilter: Hashable, Identifiable {
    case all
    case uhd4K
    case highFPS
    case eventFeeds

    var id: String {
        switch self {
        case .all: "all"
        case .uhd4K: "4k"
        case .highFPS: "highfps"
        case .eventFeeds: "events"
        }
    }

    var title: String {
        switch self {
        case .all: "All"
        case .uhd4K: "4K"
        case .highFPS: "50/60fps"
        case .eventFeeds: "Event Feeds"
        }
    }

    func matches(_ item: MatchedChannel) -> Bool {
        switch self {
        case .all:
            true
        case .uhd4K:
            item.channel.resolutionTier == .uhd4K
        case .highFPS:
            (item.channel.fpsHint ?? 0) >= 50
        case .eventFeeds:
            item.matchTier == .eventNameMatch || item.channel.isEventChannel
        }
    }
}
