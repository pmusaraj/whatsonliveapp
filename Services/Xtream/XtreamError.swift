import Foundation

enum XtreamError: LocalizedError, Sendable, Equatable {
    case invalidURL
    case missingEPGURL
    case authenticationFailed
    case inactiveAccount(String)
    case httpError(Int)
    case decodingFailed(String)
    case networkError(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            "Enter a valid server or playlist URL (for example, http://panel.example.com:8080)."
        case .missingEPGURL:
            "No EPG URL is configured for this playlist. Add a Custom EPG URL in server settings."
        case .authenticationFailed:
            "Invalid Xtream username or password."
        case .inactiveAccount(let status):
            "Xtream account is not active (status: \(status))."
        case .httpError(let code):
            "Server returned HTTP \(code)."
        case .decodingFailed(let detail):
            "Unexpected server response format (\(detail))."
        case .networkError(let detail):
            "Could not reach server: \(detail)"
        }
    }
}
