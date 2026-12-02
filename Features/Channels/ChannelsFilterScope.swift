import Foundation

enum ChannelsFilterScope: Hashable, Identifiable {
    case all
    case category(String)

    var id: String {
        switch self {
        case .all: "all"
        case .category(let key): "category_\(key)"
        }
    }
}
