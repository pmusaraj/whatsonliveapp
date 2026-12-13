import Foundation
import SwiftData

@Model
final class LiveCategory {
    #Index<LiveCategory>([\.serverID], [\.isEnabled])

    @Attribute(.unique) var id: String
    var serverID: UUID
    var categoryID: String
    var name: String
    var isSportsDetected: Bool
    var isEnabled: Bool
    var isRadioDetected: Bool = false

    init(
        serverID: UUID,
        categoryID: String,
        name: String,
        isSportsDetected: Bool,
        isEnabled: Bool,
        isRadioDetected: Bool = false
    ) {
        self.id = "\(serverID.uuidString):\(categoryID)"
        self.serverID = serverID
        self.categoryID = categoryID
        self.name = name
        self.isSportsDetected = isSportsDetected
        self.isEnabled = isEnabled
        self.isRadioDetected = isRadioDetected
    }
}
