import Foundation

struct FavoriteChange: Equatable, Sendable {
    let channelID: String
    let isFavorite: Bool
    let revision: Int
}
