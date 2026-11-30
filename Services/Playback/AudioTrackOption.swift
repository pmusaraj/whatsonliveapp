import Foundation

struct AudioTrackOption: Identifiable, Hashable, Sendable {
    let id: String
    let displayName: String
    let languageCode: String?
    let isSelected: Bool
}
