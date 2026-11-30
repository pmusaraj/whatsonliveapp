import Foundation

enum HomeFeedFilter: Hashable, Sendable {
    case editorsPicks
    case all
    case sport(String)
}
