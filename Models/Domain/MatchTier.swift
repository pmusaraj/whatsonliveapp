import Foundation

enum MatchTier: Int, Codable, Sendable, Comparable {
    case fuzzyNameMatch = 0
    case networkMatch = 1
    case epgIDMatch = 2
    case epgProgramMatch = 3
    case eventNameMatch = 4

    static func < (lhs: MatchTier, rhs: MatchTier) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    var displayLabel: String {
        switch self {
        case .eventNameMatch: "Event Feed"
        case .epgProgramMatch: "Live EPG"
        case .epgIDMatch: "EPG ID Match"
        case .networkMatch: "Network Match"
        case .fuzzyNameMatch: "Fuzzy Match"
        }
    }

    var baseScore: Int {
        switch self {
        case .eventNameMatch: 100
        case .epgProgramMatch: 90
        case .epgIDMatch: 80
        case .networkMatch: 65
        case .fuzzyNameMatch: 50
        }
    }
}
