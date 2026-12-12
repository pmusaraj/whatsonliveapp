import Foundation

enum PlaybackRestoreDestination: Equatable, Sendable {
    case event(SportsEvent)
    case channel(channelID: String)
    case channels(channelID: String)
    case favorites(channelID: String)
    case recent(channelID: String)
}
