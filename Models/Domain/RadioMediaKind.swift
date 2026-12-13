import Foundation

enum RadioMediaKind: String, Codable, Sendable, Hashable {
    case radioOnly = "radio_only"
    case visualRadio = "visual_radio"
    case tvMultiplex = "tv_multiplex"

    var badgeLabel: String {
        switch self {
        case .radioOnly: "Radio"
        case .visualRadio: "Visual Radio"
        case .tvMultiplex: "TV Multiplex"
        }
    }

    var isAudioFirst: Bool {
        self == .radioOnly
    }
}
