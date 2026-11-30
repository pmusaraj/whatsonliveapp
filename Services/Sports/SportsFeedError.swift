import Foundation

enum SportsFeedError: LocalizedError, Sendable {
    case invalidEndpoint
    case httpError(Int)
    case decodingFailed
    case networkError(String)

    var errorDescription: String? {
        switch self {
        case .invalidEndpoint:
            "Sports feed URL is invalid."
        case .httpError(let code):
            "Sports feed returned HTTP \(code)."
        case .decodingFailed:
            "Could not parse sports schedule feed."
        case .networkError(let message):
            "Unable to load sports schedule: \(message)"
        }
    }
}
