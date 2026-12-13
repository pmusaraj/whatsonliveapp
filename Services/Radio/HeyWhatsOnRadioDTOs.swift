import Foundation

struct HeyWhatsOnSoccerRadioResponse: Decodable, Sendable {
    let generatedAt: String
    let sport: String?
    let languages: [String]?
    let stations: [HeyWhatsOnRadioStationDTO]?
    let activeMultiplexes: [HeyWhatsOnRadioMultiplexDTO]?
    let events: [HeyWhatsOnSoccerRadioEventDTO]?
}

struct HeyWhatsOnRadioStationDTO: Decodable, Sendable {
    let stationId: String
    let name: String
    let shortName: String
    let showName: String
    let language: String
    let country: String
    let mediaKind: String
    let aliases: [String]?
    let tvgIds: [String]?
    let competitions: [String]?
}

struct HeyWhatsOnRadioMultiplexDTO: Decodable, Sendable {
    let id: String
    let stationId: String
    let stationName: String
    let shortName: String
    let showName: String
    let language: String
    let country: String
    let mediaKind: String
    let competitions: [String]?
    let eventIds: [String]?
    let eventCount: Int
    let summaryTitle: String
    let startAt: String
    let endAt: String
}

struct HeyWhatsOnSoccerRadioEventDTO: Decodable, Sendable {
    let id: String
    let matchupKey: String
    let title: String
    let competition: String
    let startAt: String
    let endAt: String
    let radioStationIds: [String]
}
