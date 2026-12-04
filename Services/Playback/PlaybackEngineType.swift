import Foundation

enum PlaybackEngineType: String, CaseIterable, Codable, Sendable, Identifiable {
    case vlc
    case avPlayer

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .vlc: "VLC 4 (MPEG-TS, HLS & PiP)"
        case .avPlayer: "Native AVPlayer (HLS & PiP)"
        }
    }

    var shortName: String {
        switch self {
        case .vlc: "VLC"
        case .avPlayer: "AVPlayer"
        }
    }
}
