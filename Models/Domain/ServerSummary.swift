import Foundation

struct ServerSummary: Identifiable, Hashable, Sendable {
    let id: UUID
    let name: String
    let colorToken: ServerColorToken
    let preferredFormat: StreamOutputFormat
    let baseURL: String
    let username: String
    let password: String
    let userAgent: String
    var sourceKind: ServerSourceKind = .xtream
    var customEPGURL: String = ""
    var epgOffsetMinutes: Int = 0

    func streamURL(for streamID: Int, engineType: PlaybackEngineType = .vlc) -> URL? {
        XtreamClient.buildStreamURL(
            baseURL: baseURL,
            username: username,
            password: password,
            streamID: streamID,
            format: preferredFormat,
            engineType: engineType
        )
    }

    func resolvedStreamURL(for channel: LiveChannelSnapshot, engineType: PlaybackEngineType = .vlc) -> URL? {
        let direct = channel.directStreamURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if !direct.isEmpty, let url = URL(string: direct) {
            return url
        }
        guard sourceKind == .xtream else { return nil }
        return streamURL(for: channel.streamID, engineType: engineType)
    }

    func resolvedUserAgent(for channel: LiveChannelSnapshot) -> String {
        let channelUA = channel.streamUserAgent.trimmingCharacters(in: .whitespacesAndNewlines)
        if !channelUA.isEmpty {
            return channelUA
        }
        let serverUA = userAgent.trimmingCharacters(in: .whitespacesAndNewlines)
        if !serverUA.isEmpty {
            return serverUA
        }
        return XtreamClient.defaultUserAgent
    }
}
