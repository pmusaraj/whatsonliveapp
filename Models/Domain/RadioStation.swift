import Foundation

struct RadioStation: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let shortName: String
    let showName: String
    let language: BroadcastLanguage
    let country: String
    let mediaKind: RadioMediaKind
    let aliases: [String]
    let tvgIDs: [String]
    let competitions: [String]
}
