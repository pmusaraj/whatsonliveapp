import Foundation

enum ServerSourceKind: String, CaseIterable, Identifiable, Codable, Sendable {
    case xtream
    case m3u

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .xtream: "Xtream Codes"
        case .m3u: "M3U Playlist"
        }
    }
}
