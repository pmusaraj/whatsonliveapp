import Foundation

enum StreamOutputFormat: String, CaseIterable, Codable, Sendable, Identifiable {
    case auto
    case ts
    case m3u8

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .auto: "Auto (.ts / .m3u8)"
        case .ts: "MPEG-TS (.ts)"
        case .m3u8: "HLS (.m3u8)"
        }
    }

    var fileExtension: String {
        fileExtension(for: .vlc)
    }

    func fileExtension(for engineType: PlaybackEngineType) -> String {
        switch self {
        case .auto:
            engineType == .avPlayer ? "m3u8" : "ts"
        case .ts:
            "ts"
        case .m3u8:
            "m3u8"
        }
    }
}
