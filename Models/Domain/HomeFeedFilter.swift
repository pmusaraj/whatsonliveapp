import Foundation

enum HomeFeedFilter: Hashable, Sendable {
    case editorsPicks
    case sportsRadio
    case all
    case sport(String)
}
