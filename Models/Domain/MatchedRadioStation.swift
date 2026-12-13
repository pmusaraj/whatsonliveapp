import Foundation

struct MatchedRadioStation: Identifiable, Hashable, Sendable {
    let id: String
    let station: RadioStation
    let channel: LiveChannelSnapshot
    let server: ServerSummary
    let matchReason: String
    let score: Int

    var isAudioOnlyStream: Bool {
        if channel.isRadio {
            return true
        }
        guard let url = server.resolvedStreamURL(for: channel, engineType: .avPlayer) else {
            return station.mediaKind == .radioOnly
        }
        let ext = url.pathExtension.lowercased()
        if ["mp3", "aac", "ogg", "opus", "flac", "m4a", "pls"].contains(ext) {
            return true
        }
        return false
    }

    var resolvedStreamURL: URL? {
        server.resolvedStreamURL(for: channel, engineType: .avPlayer)
    }
}
