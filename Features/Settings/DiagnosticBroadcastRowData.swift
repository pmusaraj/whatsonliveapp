import Foundation

struct DiagnosticBroadcastRowData: Identifiable, Hashable, Sendable {
    let id: String
    let broadcast: EventBroadcast
    let matchedCount: Int
    let nearMisses: [ChannelDiagnosticCandidate]
}
