import Foundation

enum PlaybackState: Equatable, Sendable {
    case idle
    case connecting
    case buffering
    case playing
    case paused
    case reconnecting(attempt: Int, maxAttempts: Int)
    case failed(String, kind: PlaybackFailureKind = .general)

    var isBusy: Bool {
        switch self {
        case .connecting, .buffering, .reconnecting:
            true
        default:
            false
        }
    }

    var isActiveSession: Bool {
        switch self {
        case .connecting, .buffering, .playing, .paused, .reconnecting:
            true
        case .idle, .failed:
            false
        }
    }
}
