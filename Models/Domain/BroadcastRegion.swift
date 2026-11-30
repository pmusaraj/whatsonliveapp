import Foundation

enum BroadcastRegion: String, CaseIterable, Codable, Sendable, Identifiable {
    case us = "US"
    case uk = "UK"
    case ca = "CA"
    case fr = "FR"
    case es = "ES"
    case pt = "PT"
    case de = "DE"
    case other = "OTHER"

    var id: String { rawValue }

    static let priorityRegions: [BroadcastRegion] = [.us, .uk, .ca, .fr, .es, .pt, .de]

    var shortLabel: String {
        switch self {
        case .other: "INTL"
        default: rawValue
        }
    }

    var displayName: String {
        switch self {
        case .us: "United States"
        case .uk: "United Kingdom"
        case .ca: "Canada"
        case .fr: "France"
        case .es: "Spain"
        case .pt: "Portugal"
        case .de: "Germany"
        case .other: "Other"
        }
    }

    init(countryCode: String) {
        let normalized = countryCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        switch normalized {
        case "US", "USA", "UNITED STATES":
            self = .us
        case "UK", "GB", "GBR", "UNITED KINGDOM", "ENG", "ENGLAND":
            self = .uk
        case "CA", "CAN", "CANADA":
            self = .ca
        case "FR", "FRA", "FRANCE":
            self = .fr
        case "ES", "ESP", "SP", "SPAIN", "ESPAÑA", "ESPANA":
            self = .es
        case "PT", "PRT", "PORTUGAL":
            self = .pt
        case "DE", "DEU", "GER", "GERMANY", "DEUTSCHLAND":
            self = .de
        default:
            self = .other
        }
    }
}
