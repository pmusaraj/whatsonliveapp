import Foundation

enum BroadcastLanguage: String, CaseIterable, Codable, Sendable, Identifiable {
    case en
    case fr
    case es
    case it
    case pt

    var id: String { rawValue }

    static let defaultLanguages: [BroadcastLanguage] = [.en, .fr, .es, .it, .pt]

    var shortLabel: String {
        rawValue.uppercased()
    }

    var displayName: String {
        switch self {
        case .en: "English"
        case .fr: "French"
        case .es: "Spanish"
        case .it: "Italian"
        case .pt: "Portuguese"
        }
    }

    init?(languageCode: String) {
        let normalized = languageCode
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        guard !normalized.isEmpty else { return nil }

        let primaryToken = normalized
            .split(whereSeparator: { $0 == "-" || $0 == "_" || $0 == " " })
            .first
            .map(String.init) ?? normalized

        switch primaryToken {
        case "en", "eng", "english", "anglais", "ingles":
            self = .en
        case "fr", "fra", "fre", "french", "francais", "frances":
            self = .fr
        case "es", "spa", "esp", "spanish", "espanol", "castellano":
            self = .es
        case "it", "ita", "italian", "italiano", "italien":
            self = .it
        case "pt", "por", "portuguese", "portugues", "portugais", "br":
            self = .pt
        default:
            return nil
        }
    }
}
