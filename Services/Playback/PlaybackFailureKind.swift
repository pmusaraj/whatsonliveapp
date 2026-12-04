import Foundation

enum PlaybackFailureKind: Equatable, Sendable {
    case general
    case geoBlocked
    case unavailable
    case timedOut

    var alertTitle: String {
        switch self {
        case .geoBlocked:
            "Geo-Blocked Channel"
        case .timedOut:
            "Connection Timed Out"
        case .general, .unavailable:
            "Stream Unavailable"
        }
    }

    var symbolName: String {
        switch self {
        case .geoBlocked:
            "globe"
        case .timedOut:
            "clock.badge.exclamationmark"
        case .general, .unavailable:
            "exclamationmark.triangle.fill"
        }
    }
}
