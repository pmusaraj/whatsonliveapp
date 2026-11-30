import Foundation

enum ResolutionTier: Int, Codable, Sendable, Comparable {
    case unknown = 0
    case sd = 1
    case hd = 2
    case fhd = 3
    case uhd4K = 4

    static func < (lhs: ResolutionTier, rhs: ResolutionTier) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    var badgeLabel: String? {
        switch self {
        case .uhd4K: "4K"
        case .fhd: "FHD"
        case .hd: "HD"
        case .sd: "SD"
        case .unknown: nil
        }
    }
}
