import Foundation

struct MatchedChannel: Identifiable, Hashable, Sendable {
    let id: String
    let channel: LiveChannelSnapshot
    let serverName: String
    let serverColorToken: ServerColorToken
    let preferredFormat: StreamOutputFormat
    let matchTier: MatchTier
    let matchReason: String
    let score: Int

    func withFavorite(_ isFavorite: Bool) -> MatchedChannel {
        MatchedChannel(
            id: id,
            channel: channel.withFavorite(isFavorite),
            serverName: serverName,
            serverColorToken: serverColorToken,
            preferredFormat: preferredFormat,
            matchTier: matchTier,
            matchReason: matchReason,
            score: score
        )
    }
}
