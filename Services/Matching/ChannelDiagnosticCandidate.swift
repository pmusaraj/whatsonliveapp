import Foundation

struct ChannelDiagnosticCandidate: Identifiable, Hashable, Sendable {
    let id: String
    let rawName: String
    let categoryName: String
    let region: BroadcastRegion
    let isCategoryEnabled: Bool
    let score: Int
}
