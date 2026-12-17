import Foundation
import MediaPlayer
import Testing
import UIKit
@testable import WhatsOnLive

private final class RadioMockURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var handler: (@Sendable (URLRequest) throws -> (HTTPURLResponse, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

@Suite("RadioStationMatcher & CarPlay Radio", .serialized)
struct RadioStationMatcherTests {
    private func makeServer(id: UUID = UUID(), name: String = "Radio M3U", sourceKind: ServerSourceKind = .m3u) -> ServerSummary {
        ServerSummary(
            id: id,
            name: name,
            colorToken: .blue,
            preferredFormat: .auto,
            baseURL: "https://example.com/playlist.m3u",
            username: "",
            password: "",
            userAgent: "",
            sourceKind: sourceKind
        )
    }

    private func makeChannel(
        serverID: UUID,
        streamID: Int,
        name: String,
        categoryName: String = "General",
        epgChannelID: String = "",
        directStreamURL: String = "https://cdn.example.com/live/stream.m3u8",
        isFavorite: Bool = false,
        isRadio: Bool = false,
        languageHint: String = ""
    ) -> LiveChannelSnapshot {
        let normalized = ChannelNormalizer.normalize(name: name, categoryName: categoryName)
        return LiveChannelSnapshot(
            id: "\(serverID.uuidString):\(streamID)",
            serverID: serverID,
            streamID: streamID,
            name: name,
            normalizedName: normalized.cleanedName,
            canonicalNetworkID: normalized.canonicalNetworkID,
            region: normalized.region,
            resolutionTier: normalized.resolutionTier,
            fpsHint: normalized.fpsHint,
            isRaw: normalized.isRaw,
            isBackup: normalized.isBackup,
            isEventChannel: normalized.isEventChannel,
            categoryID: categoryName,
            categoryName: categoryName,
            epgChannelID: epgChannelID,
            iconURL: "",
            isFavorite: isFavorite,
            directStreamURL: directStreamURL,
            streamUserAgent: "",
            resolvedEPGChannelID: "",
            isRadio: isRadio,
            languageHint: languageHint
        )
    }

    @Test("Matches public-tv.m3u and UHF TV-multiplex channels by tvg-id and name aliases")
    func matchesExistingTVMultiplexChannels() {
        let serverID = UUID()
        let server = makeServer(id: serverID, name: "Public TV", sourceKind: .m3u)

        let channels = [
            makeChannel(serverID: serverID, streamID: 1, name: "RNE para todos", categoryName: "Spain", epgChannelID: "RNEparatodos.es"),
            makeChannel(serverID: serverID, streamID: 2, name: "7 Gold", categoryName: "Italy", epgChannelID: "7Gold.it"),
            makeChannel(serverID: serverID, streamID: 3, name: "talkSPORT", categoryName: "UK", epgChannelID: "talkSPORT.uk"),
            makeChannel(serverID: serverID, streamID: 4, name: "UK-Sky Sports News", categoryName: "UK", epgChannelID: "SkySportsNews.uk"),
            makeChannel(serverID: serverID, streamID: 5, name: "RMC TALK SPORT", categoryName: "French-HD", epgChannelID: "")
        ]

        let matches = RadioStationMatcher.match(
            stations: BuiltInRadioStations.all,
            channels: channels,
            serversByID: [serverID: server]
        )

        #expect(matches["radio:es:rne-nacional"]?.first?.channel.id == "\(serverID.uuidString):1")
        #expect(matches["radio:it:7-gold"]?.first?.channel.id == "\(serverID.uuidString):2")
        #expect(matches["radio:uk:talksport"]?.first?.channel.id == "\(serverID.uuidString):3")
        #expect(matches["radio:uk:sky-sports-news"]?.first?.channel.id == "\(serverID.uuidString):4")
        #expect(matches["radio:fr:rmc-talk-sport"]?.first?.channel.id == "\(serverID.uuidString):5")
    }

    @Test("Matches pure radio-only M3U stations across all 5 languages and prefers audio-only streams")
    func matchesPureRadioAndRanksAudioFirst() {
        let serverID = UUID()
        let server = makeServer(id: serverID)

        let channels = [
            makeChannel(serverID: serverID, streamID: 10, name: "Cadena SER", categoryName: "Radio ES", directStreamURL: "https://ice.example.com/ser.mp3", isRadio: true, languageHint: "es"),
            makeChannel(serverID: serverID, streamID: 11, name: "Tiempo de Juego - Cadena COPE", categoryName: "Radio ES", directStreamURL: "https://ice.example.com/cope.aac", isRadio: true, languageHint: "es"),
            makeChannel(serverID: serverID, streamID: 12, name: "Radio MARCA", categoryName: "Radio ES", directStreamURL: "https://ice.example.com/marca.mp3", isRadio: true, languageHint: "es"),
            makeChannel(serverID: serverID, streamID: 13, name: "RTP Antena 1", categoryName: "Radio PT", directStreamURL: "https://ice.example.com/antena1.mp3", isRadio: true, languageHint: "pt"),
            makeChannel(serverID: serverID, streamID: 14, name: "Bola Branca - Rádio Renascença", categoryName: "Radio PT", directStreamURL: "https://ice.example.com/rr.mp3", isRadio: true, languageHint: "pt"),
            makeChannel(serverID: serverID, streamID: 15, name: "Radio Sportiva", categoryName: "Radio IT", directStreamURL: "https://ice.example.com/sportiva.mp3", isRadio: true, languageHint: "it"),
            makeChannel(serverID: serverID, streamID: 16, name: "RTL Foot", categoryName: "Radio FR", directStreamURL: "https://ice.example.com/rtl.mp3", isRadio: true, languageHint: "fr"),
            // Both visual HLS and pure radio for Jovem Pan
            makeChannel(serverID: serverID, streamID: 17, name: "Jovem Pan Esportes", categoryName: "Brazil", epgChannelID: "JovemPanNews.br", directStreamURL: "https://cdn.example.com/jp.m3u8", isRadio: false),
            makeChannel(serverID: serverID, streamID: 18, name: "Jovem Pan Esportes", categoryName: "Radio BR", epgChannelID: "JovemPanNews.br", directStreamURL: "https://ice.example.com/jp.mp3", isRadio: true, languageHint: "pt")
        ]

        let matches = RadioStationMatcher.match(
            stations: BuiltInRadioStations.all,
            channels: channels,
            serversByID: [serverID: server]
        )

        #expect(matches["radio:es:cadena-ser"]?.count == 1)
        #expect(matches["radio:es:cadena-cope"]?.count == 1)
        #expect(matches["radio:es:radio-marca"]?.count == 1)
        #expect(matches["radio:pt:rtp-antena1"]?.count == 1)
        #expect(matches["radio:pt:radio-renascenca"]?.count == 1)
        #expect(matches["radio:it:radio-sportiva"]?.count == 1)
        #expect(matches["radio:fr:rtl"]?.count == 1)

        let jpMatches = matches["radio:br:jovem-pan"] ?? []
        #expect(jpMatches.count == 2)
        #expect(jpMatches.first?.channel.streamID == 18)
        #expect(jpMatches.first?.isAudioOnlyStream == true)
    }

    @Test("Rejects false positives such as TV Series, RTL9, RMC Sport 1, and BBC News")
    func rejectsFalsePositives() {
        let serverID = UUID()
        let server = makeServer(id: serverID)

        let channels = [
            makeChannel(serverID: serverID, streamID: 101, name: "TV Series HD", categoryName: "Entertainment"),
            makeChannel(serverID: serverID, streamID: 102, name: "FR-RTL9", categoryName: "French-HD", epgChannelID: "RTL9.fr"),
            makeChannel(serverID: serverID, streamID: 103, name: "RTL9-FHD", categoryName: "French-FHD", epgChannelID: "RTL9.fr"),
            makeChannel(serverID: serverID, streamID: 104, name: "FR-SP:RMC-SPORT1_HD", categoryName: "French Sports", epgChannelID: "RMCSport1.fr"),
            makeChannel(serverID: serverID, streamID: 105, name: "BBC News", categoryName: "UK", epgChannelID: "BBCNews.uk")
        ]

        let matches = RadioStationMatcher.match(
            stations: BuiltInRadioStations.all,
            channels: channels,
            serversByID: [serverID: server]
        )

        #expect(matches["radio:es:cadena-ser"] == nil)
        #expect(matches["radio:fr:rtl"] == nil)
        #expect(matches["radio:fr:rmc-talk-sport"] == nil)
        #expect(matches["radio:uk:sky-sports-news"] == nil)
    }

    @Test("M3UParser detects radio=\"true\", tvg-language, radio categories, and audio file extensions")
    func parsesRadioM3UAttributes() {
        let m3u = [
            "#EXTM3U",
            #"#EXTINF:-1 tvg-id="CadenaSER.es" tvg-language="es" radio="true" group-title="Spanish Radio",Cadena SER"#,
            "https://stream.example.com/cadenaser.aac",
            #"#EXTINF:-1 tvg-id="Antena1.pt" group-title="Portugal FM",RTP Antena 1"#,
            "https://radiocast.example.com/antena1.mp3",
            #"#EXTINF:-1 tvg-id="RNEparatodos.es" group-title="Spain TV",RNE para todos"#,
            "https://rtve.example.com/rne_para_todos.m3u8"
        ].joined(separator: "\n")

        let playlist = M3UParser.parse(m3u)
        #expect(playlist.entries.count == 3)

        #expect(playlist.entries[0].isRadio == true)
        #expect(playlist.entries[0].language == "es")

        #expect(playlist.entries[1].isRadio == true)
        #expect(playlist.entries[1].language == "")

        #expect(playlist.entries[2].isRadio == false)
    }

    @Test("HeyWhatsOnClient maps live-soccer-radio.json and RadioGridStore filters by language")
    func mapsFeedAndFiltersByLanguage() throws {
        let json = """
        {
          "generatedAt": "2026-12-12T18:00:00Z",
          "sport": "Football",
          "languages": ["en", "fr", "es", "it", "pt"],
          "stations": [
            {
              "stationId": "radio:es:cadena-ser",
              "name": "Cadena SER",
              "shortName": "SER",
              "showName": "Carrusel Deportivo",
              "language": "es",
              "country": "ES",
              "mediaKind": "radio_only",
              "aliases": ["Cadena SER"],
              "tvgIds": ["CadenaSER.es"],
              "competitions": ["LaLiga"]
            },
            {
              "stationId": "radio:pt:rtp-antena1",
              "name": "RTP Antena 1",
              "shortName": "Antena 1",
              "showName": "Antena 1 Desporto",
              "language": "pt",
              "country": "PT",
              "mediaKind": "radio_only",
              "aliases": ["RTP Antena 1"],
              "tvgIds": ["RTPAntena1.pt"],
              "competitions": ["Primeira Liga"]
            }
          ],
          "activeMultiplexes": [
            {
              "id": "radio:es:cadena-ser:2026-12-12T18:00:00Z",
              "stationId": "radio:es:cadena-ser",
              "stationName": "Cadena SER",
              "shortName": "SER",
              "showName": "Carrusel Deportivo",
              "language": "es",
              "country": "ES",
              "mediaKind": "radio_only",
              "competitions": ["LaLiga"],
              "eventIds": ["soccer-1"],
              "eventCount": 1,
              "summaryTitle": "Real Madrid vs Barcelona",
              "startAt": "2026-12-12T18:00:00Z",
              "endAt": "2026-12-12T20:00:00Z"
            }
          ],
          "events": [
            {
              "id": "soccer-1",
              "matchupKey": "barcelona|real madrid",
              "title": "Real Madrid vs Barcelona",
              "competition": "LaLiga",
              "startAt": "2026-12-12T18:00:00Z",
              "endAt": "2026-12-12T20:00:00Z",
              "radioStationIds": ["radio:es:cadena-ser"]
            },
            {
              "id": "soccer-2",
              "matchupKey": "benfica|porto",
              "title": "Benfica vs FC Porto",
              "competition": "Primeira Liga",
              "startAt": "2026-12-12T20:30:00Z",
              "endAt": "2026-12-12T22:30:00Z",
              "radioStationIds": ["radio:pt:rtp-antena1"]
            }
          ]
        }
        """.data(using: .utf8) ?? Data()

        let dto = try JSONDecoder().decode(HeyWhatsOnSoccerRadioResponse.self, from: json)
        let mapped = HeyWhatsOnClient.mapSoccerRadioResponse(dto)

        #expect(mapped.stations.count == 2)
        #expect(mapped.multiplexes.count == 1)
        #expect(mapped.events.count == 2)
        #expect(mapped.events[0].radioStationIDs == ["radio:es:cadena-ser"])
    }

    @Test("RadioGridStore filters live and upcoming events by language and playable channels")
    @MainActor
    func radioGridStoreFiltersCorrectly() async throws {
        let serverID = UUID()
        let server = makeServer(id: serverID)
        let serChannel = makeChannel(
            serverID: serverID,
            streamID: 1,
            name: "Cadena SER",
            categoryName: "Radio ES",
            epgChannelID: "CadenaSER.es",
            directStreamURL: "https://stream.example.com/ser.mp3",
            isRadio: true,
            languageHint: "es"
        )

        let json = """
        {
          "generatedAt": "2026-12-12T18:00:00Z",
          "stations": [
            {
              "stationId": "radio:es:cadena-ser",
              "name": "Cadena SER",
              "shortName": "SER",
              "showName": "Carrusel Deportivo",
              "language": "es",
              "country": "ES",
              "mediaKind": "radio_only",
              "aliases": ["Cadena SER"],
              "tvgIds": ["CadenaSER.es"],
              "competitions": ["LaLiga"]
            },
            {
              "stationId": "radio:pt:rtp-antena1",
              "name": "RTP Antena 1",
              "shortName": "Antena 1",
              "showName": "Antena 1 Desporto",
              "language": "pt",
              "country": "PT",
              "mediaKind": "radio_only",
              "aliases": ["RTP Antena 1"],
              "tvgIds": ["RTPAntena1.pt"],
              "competitions": ["Primeira Liga"]
            }
          ],
          "activeMultiplexes": [
            {
              "id": "m1",
              "stationId": "radio:es:cadena-ser",
              "stationName": "Cadena SER",
              "shortName": "SER",
              "showName": "Carrusel Deportivo",
              "language": "es",
              "country": "ES",
              "mediaKind": "radio_only",
              "competitions": ["LaLiga"],
              "eventIds": ["e1"],
              "eventCount": 1,
              "summaryTitle": "Real Madrid vs Barcelona",
              "startAt": "2026-12-12T17:30:00Z",
              "endAt": "2026-12-12T19:30:00Z"
            }
          ],
          "events": [
            {
              "id": "e1",
              "matchupKey": "barcelona|real madrid",
              "title": "Real Madrid vs Barcelona",
              "competition": "LaLiga",
              "startAt": "2026-12-12T17:30:00Z",
              "endAt": "2026-12-12T19:30:00Z",
              "radioStationIds": ["radio:es:cadena-ser"]
            },
            {
              "id": "e2",
              "matchupKey": "atletico|sevilla",
              "title": "Atletico vs Sevilla",
              "competition": "LaLiga",
              "startAt": "2026-12-12T20:00:00Z",
              "endAt": "2026-12-12T22:00:00Z",
              "radioStationIds": ["radio:es:cadena-ser"]
            },
            {
              "id": "e3",
              "matchupKey": "benfica|porto",
              "title": "Benfica vs FC Porto",
              "competition": "Primeira Liga",
              "startAt": "2026-12-12T17:30:00Z",
              "endAt": "2026-12-12T19:30:00Z",
              "radioStationIds": ["radio:pt:rtp-antena1"]
            }
          ]
        }
        """

        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [RadioMockURLProtocol.self]
        let session = URLSession(configuration: config)
        let feedURL = try #require(URL(string: "https://heywhatson.test/live-soccer-radio.json"))
        RadioMockURLProtocol.handler = { request in
            let response = try #require(
                HTTPURLResponse(url: request.url ?? feedURL, statusCode: 200, httpVersion: nil, headerFields: nil)
            )
            return (response, Data(json.utf8))
        }

        let client = HeyWhatsOnClient(session: session, liveSoccerRadioURL: feedURL)
        let store = RadioGridStore(feedClient: client)

        await store.refreshFeed(
            forceRefresh: true,
            channels: [serChannel],
            serversByID: [serverID: server],
            preferredLanguages: [.es, .pt]
        )

        let now = try #require(ISO8601DateParser.parse("2026-12-12T18:00:00Z"))
        #expect(store.activeMultiplexes(at: now, languages: [.es]).count == 1)
        #expect(store.activeMultiplexes(at: now, languages: [.pt]).isEmpty)

        #expect(store.liveEvents(at: now, languages: [.es, .pt], playableOnly: true).map(\.id) == ["e1"])
        #expect(store.liveEvents(at: now, languages: [.es, .pt], playableOnly: false).map(\.id) == ["e1", "e3"])
        #expect(store.upcomingEvents(at: now, languages: [.es], withinHours: 24, playableOnly: true).map(\.id) == ["e2"])
    }

    @Test("RadioPlaybackController builds live-stream Now Playing info dictionary")
    @MainActor
    func buildsNowPlayingInfo() {
        let serverID = UUID()
        let server = makeServer(id: serverID)
        let station = BuiltInRadioStations.all[0] // Cadena SER / Carrusel Deportivo
        let channel = makeChannel(
            serverID: serverID,
            streamID: 9,
            name: "Cadena SER",
            directStreamURL: "https://ice.example.com/ser.mp3",
            isRadio: true
        )
        let matched = MatchedRadioStation(
            id: "\(station.id):\(channel.id)",
            station: station,
            channel: channel,
            server: server,
            matchReason: "Exact station name match",
            score: 120
        )

        let info = RadioPlaybackController.buildNowPlayingInfo(
            station: matched,
            contextTitle: "Real Madrid vs Barcelona",
            competition: "LaLiga",
            isPlaying: true
        )

        #expect(info[MPMediaItemPropertyTitle] as? String == "Real Madrid vs Barcelona")
        #expect(info[MPMediaItemPropertyArtist] as? String == "Cadena SER · ES")
        #expect(info[MPMediaItemPropertyAlbumTitle] as? String == "LaLiga")
        #expect(info[MPMediaItemPropertyArtwork] as? MPMediaItemArtwork != nil)
        #expect(info[MPNowPlayingInfoPropertyIsLiveStream] as? Bool == true)
        #expect(info[MPNowPlayingInfoPropertyPlaybackRate] as? Double == 1.0)
    }

    @Test("Home Soccer Radio sorting, badge count, and filter isolation")
    @MainActor
    func sortedMultiplexesBadgeCountAndFilterIsolation() async throws {
        let serverID = UUID()
        let server = makeServer(id: serverID)
        let serChannel = makeChannel(
            serverID: serverID,
            streamID: 1,
            name: "Cadena SER",
            categoryName: "Radio ES",
            epgChannelID: "CadenaSER.es",
            directStreamURL: "https://stream.example.com/ser.mp3",
            isRadio: true,
            languageHint: "es"
        )

        let json = """
        {
          "generatedAt": "2026-12-12T18:00:00Z",
          "stations": [
            {
              "stationId": "radio:pt:rtp-antena1",
              "name": "RTP Antena 1",
              "shortName": "Antena 1",
              "showName": "Antena 1 Desporto",
              "language": "pt",
              "country": "PT",
              "mediaKind": "radio_only",
              "aliases": ["RTP Antena 1"],
              "tvgIds": ["RTPAntena1.pt"],
              "competitions": ["Primeira Liga"]
            },
            {
              "stationId": "radio:es:cadena-ser",
              "name": "Cadena SER",
              "shortName": "SER",
              "showName": "Carrusel Deportivo",
              "language": "es",
              "country": "ES",
              "mediaKind": "radio_only",
              "aliases": ["Cadena SER"],
              "tvgIds": ["CadenaSER.es"],
              "competitions": ["LaLiga"]
            }
          ],
          "activeMultiplexes": [
            {
              "id": "m-pt",
              "stationId": "radio:pt:rtp-antena1",
              "stationName": "RTP Antena 1",
              "shortName": "Antena 1",
              "showName": "Antena 1 Desporto",
              "language": "pt",
              "country": "PT",
              "mediaKind": "radio_only",
              "competitions": ["Primeira Liga"],
              "eventIds": ["e3"],
              "eventCount": 2,
              "summaryTitle": "Benfica vs FC Porto + 1 more",
              "startAt": "2026-12-12T17:30:00Z",
              "endAt": "2026-12-12T19:30:00Z"
            },
            {
              "id": "m-es",
              "stationId": "radio:es:cadena-ser",
              "stationName": "Cadena SER",
              "shortName": "SER",
              "showName": "Carrusel Deportivo",
              "language": "es",
              "country": "ES",
              "mediaKind": "radio_only",
              "competitions": ["LaLiga"],
              "eventIds": ["e1"],
              "eventCount": 1,
              "summaryTitle": "Real Madrid vs Barcelona",
              "startAt": "2026-12-12T17:30:00Z",
              "endAt": "2026-12-12T19:30:00Z"
            }
          ],
          "events": [
            {
              "id": "e1",
              "matchupKey": "barcelona|real madrid",
              "title": "Real Madrid vs Barcelona",
              "competition": "LaLiga",
              "startAt": "2026-12-12T17:30:00Z",
              "endAt": "2026-12-12T19:30:00Z",
              "radioStationIds": ["radio:es:cadena-ser"]
            },
            {
              "id": "e2",
              "matchupKey": "atletico|sevilla",
              "title": "Atletico vs Sevilla",
              "competition": "LaLiga",
              "startAt": "2026-12-12T20:00:00Z",
              "endAt": "2026-12-12T22:00:00Z",
              "radioStationIds": ["radio:es:cadena-ser"]
            },
            {
              "id": "e3",
              "matchupKey": "benfica|porto",
              "title": "Benfica vs FC Porto",
              "competition": "Primeira Liga",
              "startAt": "2026-12-12T17:30:00Z",
              "endAt": "2026-12-12T19:30:00Z",
              "radioStationIds": ["radio:pt:rtp-antena1"]
            }
          ]
        }
        """

        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [RadioMockURLProtocol.self]
        let session = URLSession(configuration: config)
        let feedURL = try #require(URL(string: "https://heywhatson.test/live-soccer-radio-home.json"))
        RadioMockURLProtocol.handler = { request in
            let response = try #require(
                HTTPURLResponse(url: request.url ?? feedURL, statusCode: 200, httpVersion: nil, headerFields: nil)
            )
            return (response, Data(json.utf8))
        }

        let radioClient = HeyWhatsOnClient(session: session, liveSoccerRadioURL: feedURL)
        let radioStore = RadioGridStore(feedClient: radioClient)
        await radioStore.refreshFeed(
            forceRefresh: true,
            channels: [serChannel],
            serversByID: [serverID: server],
            preferredLanguages: [.pt, .es]
        )

        let now = try #require(ISO8601DateParser.parse("2026-12-12T18:00:00Z"))
        let sortedAll = radioStore.sortedActiveMultiplexes(at: now, languages: [.pt, .es], playableOnly: false)
        #expect(sortedAll.map(\.stationID) == ["radio:es:cadena-ser", "radio:pt:rtp-antena1"])

        let sortedPlayable = radioStore.sortedActiveMultiplexes(at: now, languages: [.pt, .es], playableOnly: true)
        #expect(sortedPlayable.map(\.stationID) == ["radio:es:cadena-ser"])

        #expect(radioStore.homeBadgeCount(at: now, languages: [.pt, .es], watchableOnly: true) == 2)
        #expect(radioStore.homeBadgeCount(at: now, languages: [.pt, .es], watchableOnly: false) == 3)

        let picksJSON = """
        {
          "generatedAt": "2026-12-12T18:00:00Z",
          "picks": [
            {
              "id": "tv-1",
              "title": "Arsenal vs Chelsea",
              "sportType": "Football",
              "competition": "Premier League",
              "startAt": "2026-12-12T17:30:00Z",
              "endAt": "2026-12-12T19:30:00Z",
              "channels": []
            }
          ]
        }
        """
        let tvURL = try #require(URL(string: "https://heywhatson.test/editors-picks-home.json"))
        let liveSportsURL = try #require(URL(string: "https://heywhatson.test/live-sports-home.json"))
        let aliasesURL = try #require(URL(string: "https://heywhatson.test/channel-aliases-home.json"))
        RadioMockURLProtocol.handler = { request in
            let url = request.url ?? tvURL
            let response = try #require(
                HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)
            )
            if url == aliasesURL {
                return (response, Data(#"{"aliases":[]}"#.utf8))
            }
            return (response, Data(picksJSON.utf8))
        }

        let sportsClient = HeyWhatsOnClient(
            session: session,
            feedURL: tvURL,
            liveSportsURL: liveSportsURL,
            channelAliasesURL: aliasesURL
        )
        let sportsStore = SportsGridStore(feedClient: sportsClient)
        await sportsStore.refreshFeed(
            forceRefresh: true,
            channels: [],
            serversByID: [:],
            preferredRegions: [.uk],
            now: now
        )

        #expect(sportsStore.liveNowEvents(at: now, filter: .editorsPicks, watchableOnly: false, searchText: "").count == 1)
        #expect(sportsStore.liveNowEvents(at: now, filter: .sport("Football"), watchableOnly: false, searchText: "").count == 1)
        #expect(sportsStore.liveNowEvents(at: now, filter: .all, watchableOnly: false, searchText: "").map(\.id) == ["tv-1"])
        #expect(sportsStore.startingSoonEvents(at: now, filter: .all, watchableOnly: false, searchText: "").isEmpty)
        #expect(sportsStore.laterEvents(at: now, filter: .all, watchableOnly: false, searchText: "").isEmpty)
    }

    @Test("Upcoming section collapses by default when at least two live events are active")
    @MainActor
    func upcomingDefaultCollapseThreshold() {
        #expect(!SportsGridView.defaultUpcomingCollapsed(liveEventCount: 0))
        #expect(!SportsGridView.defaultUpcomingCollapsed(liveEventCount: 1))
        #expect(SportsGridView.defaultUpcomingCollapsed(liveEventCount: 2))
        #expect(SportsGridView.defaultUpcomingCollapsed(liveEventCount: 5))
    }

    @Test("Matches BuiltInRadioStations against 5,000 channels quickly and without false positives")
    func matchesFiveThousandChannelsWithinOneSecond() {
        let serverID = UUID()
        let server = makeServer(id: serverID)

        var channels: [LiveChannelSnapshot] = (0..<4995).map { idx in
            let isRTL9 = idx % 500 == 0
            let name = isRTL9 ? "FR-RTL9 HD \(idx)" : "US-Regional Sports Network \(idx)"
            return makeChannel(
                serverID: serverID,
                streamID: idx + 1,
                name: name,
                categoryName: isRTL9 ? "French-HD" : "Sports"
            )
        }
        channels.append(makeChannel(serverID: serverID, streamID: 9001, name: "Cadena SER", categoryName: "Radio ES", epgChannelID: "CadenaSER.es", directStreamURL: "https://ice.example.com/ser.mp3", isRadio: true))
        channels.append(makeChannel(serverID: serverID, streamID: 9002, name: "UK-talkSPORT", categoryName: "UK", epgChannelID: "talkSPORT.uk"))
        channels.append(makeChannel(serverID: serverID, streamID: 9003, name: "RMC TALK SPORT", categoryName: "French-HD"))
        channels.append(makeChannel(serverID: serverID, streamID: 9004, name: "RTP Antena 1", categoryName: "Radio PT", directStreamURL: "https://ice.example.com/antena1.mp3", isRadio: true))
        channels.append(makeChannel(serverID: serverID, streamID: 9005, name: "Radio Sportiva", categoryName: "Radio IT", directStreamURL: "https://ice.example.com/sportiva.mp3", isRadio: true))

        let clock = ContinuousClock()
        let elapsed = clock.measure {
            let matches = RadioStationMatcher.match(
                stations: BuiltInRadioStations.all,
                channels: channels,
                serversByID: [serverID: server]
            )
            #expect(matches["radio:es:cadena-ser"]?.first?.channel.streamID == 9001)
            #expect(matches["radio:uk:talksport"]?.first?.channel.streamID == 9002)
            #expect(matches["radio:fr:rmc-talk-sport"]?.first?.channel.streamID == 9003)
            #expect(matches["radio:pt:rtp-antena1"]?.first?.channel.streamID == 9004)
            #expect(matches["radio:it:radio-sportiva"]?.first?.channel.streamID == 9005)
            #expect(matches["radio:fr:rtl"] == nil)
        }

        #expect(elapsed < .seconds(1))
    }

    @Test("Separates talkSPORT and talkSPORT 2 and prefers audio talkSPORT Live over HLS video")
    func separatesTalkSportAndTalkSport2() {
        let serverID = UUID()
        let server = makeServer(id: serverID)

        let channels = [
            makeChannel(
                serverID: serverID,
                streamID: 1,
                name: "talkSPORT",
                categoryName: "UK",
                epgChannelID: "talkSPORT.uk",
                directStreamURL: "https://af7a8b4e.wurl.com/master/talksport/playlist.m3u8",
                isRadio: false
            ),
            makeChannel(
                serverID: serverID,
                streamID: 2,
                name: "talkSPORT 2",
                categoryName: "Sports Radio",
                epgChannelID: "talkSPORT2.uk",
                directStreamURL: "https://radio.talksport.com/stream2",
                isRadio: true,
                languageHint: "en"
            ),
            makeChannel(
                serverID: serverID,
                streamID: 3,
                name: "talkSPORT Live",
                categoryName: "Sports Radio",
                epgChannelID: "talkSPORT.radio",
                directStreamURL: "https://radio.talksport.com/stream",
                isRadio: true,
                languageHint: "en"
            )
        ]

        let matches = RadioStationMatcher.match(
            stations: BuiltInRadioStations.all,
            channels: channels,
            serversByID: [serverID: server]
        )

        #expect(matches["radio:uk:talksport"]?.first?.resolvedStreamURL?.absoluteString == "https://radio.talksport.com/stream")
        #expect(matches["radio:uk:talksport-2"]?.first?.resolvedStreamURL?.absoluteString == "https://radio.talksport.com/stream2")
    }

    @Test("Normalizes legacy remote talkSPORT station, deduplicates event stations, and stays empty without channels")
    @MainActor
    func normalizesLegacyStationsDeduplicatesEventsAndRequiresConfiguredFeed() async throws {
        let legacyStations = [
            RadioStation(
                id: "radio:uk:talksport",
                name: "talkSPORT",
                shortName: "talkSPORT",
                showName: "GameDay & Final Whistle",
                language: .en,
                country: "UK",
                mediaKind: .visualRadio,
                aliases: ["talkSPORT", "talkSPORT Live", "talkSPORT 2", "talkSPORT International"],
                tvgIDs: ["talkSPORT.uk", "talkSPORT2.uk"],
                competitions: ["Premier League", "EFL Cup"]
            )
        ]

        let normalized = RadioGridStore.normalizedStations(legacyStations)
        #expect(normalized.map(\.id) == ["radio:uk:talksport", "radio:uk:talksport-2"])
        #expect(normalized[0].tvgIDs.contains("talkSPORT.radio"))
        #expect(!normalized[0].tvgIDs.contains("talkSPORT2.uk"))
        #expect(!normalized[0].aliases.contains("talkSPORT 2"))
        #expect(normalized[1].tvgIDs.contains("talkSPORT2.uk"))

        let store = RadioGridStore()
        await store.rematch(channels: [], serversByID: [:], preferredLanguages: BroadcastLanguage.defaultLanguages)
        #expect(store.playableStations(for: BroadcastLanguage.defaultLanguages).isEmpty)

        let serverID = UUID()
        let server = makeServer(id: serverID)
        let channels = [
            makeChannel(
                serverID: serverID,
                streamID: 1,
                name: "talkSPORT",
                categoryName: "UK",
                epgChannelID: "talkSPORT.uk",
                directStreamURL: "https://af7a8b4e.wurl.com/master/talksport/playlist.m3u8",
                isRadio: false
            ),
            makeChannel(
                serverID: serverID,
                streamID: 2,
                name: "talkSPORT Live",
                categoryName: "Sports Radio",
                epgChannelID: "talkSPORT.radio",
                directStreamURL: "https://radio.talksport.com/stream",
                isRadio: true,
                languageHint: "en"
            ),
            makeChannel(
                serverID: serverID,
                streamID: 3,
                name: "talkSPORT 2",
                categoryName: "Sports Radio",
                epgChannelID: "talkSPORT2.uk",
                directStreamURL: "https://radio.talksport.com/stream2",
                isRadio: true,
                languageHint: "en"
            )
        ]

        await store.rematch(channels: channels, serversByID: [serverID: server], preferredLanguages: [.en])
        let event = SoccerRadioEvent(
            id: "cup-1",
            matchupKey: "bournemouth|liverpool",
            title: "Liverpool v Bournemouth",
            competition: "EFL Cup",
            startAt: .now,
            endAt: .distantFuture,
            radioStationIDs: ["radio:uk:talksport"]
        )
        let eventMatches = store.matchedStations(for: event, languages: [.en])
        #expect(eventMatches.count == 1)
        #expect(eventMatches.first?.channel.streamID == 2)
    }

    @Test("RadioPlaybackController uses station name as Now Playing title when contextTitle is nil")
    @MainActor
    func buildsStationNowPlayingInfoWithoutContext() {
        let serverID = UUID()
        let server = makeServer(id: serverID)
        let station = BuiltInRadioStations.all[0] // Cadena SER / Carrusel Deportivo
        let channel = makeChannel(
            serverID: serverID,
            streamID: 9,
            name: "Cadena SER",
            directStreamURL: "https://ice.example.com/ser.mp3",
            isRadio: true
        )
        let matched = MatchedRadioStation(
            id: "\(station.id):\(channel.id)",
            station: station,
            channel: channel,
            server: server,
            matchReason: "Exact station name match",
            score: 120
        )

        let info = RadioPlaybackController.buildNowPlayingInfo(
            station: matched,
            contextTitle: nil,
            competition: "Sports Radio",
            isPlaying: true
        )

        #expect(info[MPMediaItemPropertyTitle] as? String == "Cadena SER")
        #expect(info[MPMediaItemPropertyArtist] as? String == "Carrusel Deportivo · ES")
        #expect(info[MPMediaItemPropertyAlbumTitle] as? String == "Sports Radio")
        #expect(info[MPMediaItemPropertyArtwork] as? MPMediaItemArtwork != nil)
        #expect(info[MPNowPlayingInfoPropertyIsLiveStream] as? Bool == true)
    }

    @Test("NowPlayingArtworkBuilder renders square default and logo-backed artwork")
    @MainActor
    func buildsNowPlayingArtworkImages() throws {
        let defaultArtwork = NowPlayingArtworkBuilder.defaultRadioArtwork()
        let renderedDefault = try #require(defaultArtwork.image(at: CGSize(width: 200, height: 200)))
        #expect(renderedDefault.size.width > 0)
        #expect(renderedDefault.size.width == renderedDefault.size.height)

        let sampleLogo = try #require(UIImage(systemName: "sportscourt.fill"))
        let logoArtwork = NowPlayingArtworkBuilder.artwork(fromLogo: sampleLogo)
        let renderedLogo = try #require(logoArtwork.image(at: CGSize(width: 200, height: 200)))
        #expect(renderedLogo.size.width > 0)
        #expect(renderedLogo.size.width == renderedLogo.size.height)
    }
}
