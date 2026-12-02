import Foundation

struct XMLTVParseResult: Sendable {
    let programs: [EPGProgramSnapshot]
    let matchedEPGIDByChannelID: [String: String]
}
