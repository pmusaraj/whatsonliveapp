import Foundation

enum ChannelScheduleMatchKind: Int, Codable, Sendable, Comparable {
    case fuzzyName = 0
    case canonicalNetwork = 1
    case aliasXMLTV = 2
    case exactEPGID = 3

    static func < (lhs: ChannelScheduleMatchKind, rhs: ChannelScheduleMatchKind) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}
