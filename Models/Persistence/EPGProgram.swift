import Foundation
import SwiftData

@Model
final class EPGProgram {
    #Index<EPGProgram>([\.serverID], [\.channelEPGID], [\.startAt, \.endAt])

    @Attribute(.unique) var id: String
    var serverID: UUID
    var channelEPGID: String
    var title: String
    var subtitle: String?
    var descriptionText: String?
    var startAt: Date
    var endAt: Date

    init(
        id: String,
        serverID: UUID,
        channelEPGID: String,
        title: String,
        subtitle: String? = nil,
        descriptionText: String? = nil,
        startAt: Date,
        endAt: Date
    ) {
        self.id = id
        self.serverID = serverID
        self.channelEPGID = channelEPGID
        self.title = title
        self.subtitle = subtitle
        self.descriptionText = descriptionText
        self.startAt = startAt
        self.endAt = endAt
    }

    func toSnapshot() -> EPGProgramSnapshot {
        EPGProgramSnapshot(
            id: id,
            serverID: serverID,
            channelEPGID: channelEPGID,
            title: title,
            subtitle: subtitle,
            descriptionText: descriptionText,
            startAt: startAt,
            endAt: endAt
        )
    }
}
