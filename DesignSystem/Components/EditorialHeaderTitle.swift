import Foundation

enum EditorialHeaderTitle: Equatable {
    case masthead(hasLiveEvents: Bool)
    case screen(String)
}
