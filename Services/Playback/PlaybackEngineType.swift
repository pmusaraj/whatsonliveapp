import Foundation

enum PlaybackEngineType: String, CaseIterable, Codable, Sendable, Identifiable {
    case vlc
    case avPlayer

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .vlc: "VLC (MPEG-TS & HLS)"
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
