import Foundation

enum AppTab: Hashable, Sendable {
    case live
    case recent
    case favorites
    case channels
    case settings
    case search

    static let iOSOrderedTabs: [AppTab] = [.live, .recent, .favorites, .channels, .settings]

    var title: String {
        switch self {
        case .live: "Live"
        case .recent: "Recent"
        case .favorites: "Favorites"
        case .channels: "Channels"
        case .settings: "Settings"
        case .search: "Search"
        }
    }

    var systemImage: String {
        switch self {
        case .live: "dot.radiowaves.left.and.right"
        case .recent: "clock"
        case .favorites: "star.fill"
        case .channels: "tv"
        case .settings: "gearshape"
        case .search: "magnifyingglass"
        }
    }

    var pageIndex: Int? {
        Self.iOSOrderedTabs.firstIndex(of: self)
    }

    func adjacentTab(offset: Int) -> AppTab? {
        guard offset != 0,
              let index = Self.iOSOrderedTabs.firstIndex(of: self) else {
            return nil
        }
        let targetIndex = index + offset
        guard Self.iOSOrderedTabs.indices.contains(targetIndex) else {
            return nil
        }
        return Self.iOSOrderedTabs[targetIndex]
    }
}
