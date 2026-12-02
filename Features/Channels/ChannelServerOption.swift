import Foundation

struct ChannelServerOption: Identifiable, Hashable, Sendable {
    let id: UUID
    let name: String
    let colorToken: ServerColorToken
    let count: Int
}
