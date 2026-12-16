import Foundation

enum SportsRadio {
    static let title = "Sports Radio"

    // Public, audio-only sources from public-tv-m3u. Keep these separate from
    // playlist matching so they never imply rights to a particular game.
    static let stations = [
        stream(1, "talkSPORT", .en, "UK", "https://radio.talksport.com/stream"),
        stream(2, "talkSPORT 2", .en, "UK", "https://radio.talksport.com/stream2"),
        stream(3, "RMC", .fr, "FR", "https://audio.bfmtv.com/rmcradio_128.mp3"),
        stream(4, "Radio MARCA", .es, "ES", "https://playerservices.streamtheworld.com/api/livestream-redirect/RADIOMARCA_NACIONAL.mp3"),
        stream(5, "Radio Sportiva", .it, "IT", "https://sportiva.inmystream.it/stream/sportiva")
    ]

    private static let source = ServerSummary(
        id: UUID(uuidString: "4198805A-8658-43BA-9ED2-920A5313FDEC")!,
        name: title, colorToken: .blue, preferredFormat: .auto,
        baseURL: "", username: "", password: "", userAgent: "", sourceKind: .m3u
    )

    private static func stream(
        _ number: Int, _ name: String, _ language: BroadcastLanguage, _ country: String, _ url: String
    ) -> MatchedRadioStation {
        let id = "sports-radio-\(number)"
        let station = RadioStation(
            id: id, name: name, shortName: name, showName: title, language: language,
            country: country, mediaKind: .radioOnly, aliases: [], tvgIDs: [], competitions: []
        )
        let channel = LiveChannelSnapshot(
            id: id, serverID: source.id, streamID: number, name: name, normalizedName: name.lowercased(),
            canonicalNetworkID: nil, region: BroadcastRegion(rawValue: country) ?? .other,
            resolutionTier: .unknown, fpsHint: nil, isRaw: false, isBackup: false, isEventChannel: false,
            categoryID: "sports-radio", categoryName: title, epgChannelID: "", iconURL: "",
            isFavorite: false, directStreamURL: url, isRadio: true, languageHint: language.rawValue
        )
        return MatchedRadioStation(
            id: id, station: station, channel: channel, server: source, matchReason: title, score: 100
        )
    }
}
