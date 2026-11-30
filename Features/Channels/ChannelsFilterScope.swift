import Foundation

enum ChannelsFilterScope: Hashable, Identifiable {
    case all
    case favorites
    case category(String)

    var id: String {
        switch self {
        case .all: "all"
        case .favorites: "favorites"
        case .category(let key): "category_\(key)"
        }
    }
}
