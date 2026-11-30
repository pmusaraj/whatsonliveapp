import SwiftUI

enum ServerColorToken: String, CaseIterable, Codable, Sendable, Identifiable {
    case blue
    case purple
    case green
    case orange
    case red

    var id: String { rawValue }

    var displayName: String {
        rawValue.capitalized
    }

    var color: Color {
        switch self {
        case .blue: Color(red: 0.231, green: 0.510, blue: 0.965)
        case .purple: Color(red: 0.545, green: 0.361, blue: 0.965)
        case .green: Color(red: 0.188, green: 0.643, blue: 0.424)
        case .orange: Color(red: 0.937, green: 0.498, blue: 0.204)
        case .red: Color(red: 0.898, green: 0.282, blue: 0.302)
        }
    }
}
