import Foundation
import SwiftData

@Model
final class LiveCategory {
    @Attribute(.unique) var id: String
    var serverID: UUID
    var categoryID: String
    var name: String
    var isSportsDetected: Bool
    var isEnabled: Bool

    init(
        serverID: UUID,
        categoryID: String,
        name: String,
        isSportsDetected: Bool,
        isEnabled: Bool
    ) {
        self.id = "\(serverID.uuidString):\(categoryID)"
        self.serverID = serverID
        self.categoryID = categoryID
        self.name = name
        self.isSportsDetected = isSportsDetected
        self.isEnabled = isEnabled
    }
}
