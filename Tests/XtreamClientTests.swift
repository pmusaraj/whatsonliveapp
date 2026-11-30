import Foundation
import Testing
@testable import WhatsOnLive

@Suite("XtreamClient", .serialized)
struct XtreamClientTests {
    private func makeSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        return URLSession(configuration: config)
    }

    @Test("Decodes messy Xtream JSON types and validates active account")
    func authenticatesMessyPayload() async throws {
        let json = """
        {
          "user_info": {
            "username": "user1",
            "status": "Active",
            "auth": "1",
            "exp_date": "1893456000",
            "active_cons": 1,
            "max_connections": "3",
            "allowed_output_formats": ["m3u8", "ts"]
          },
          "server_info": {
            "timezone": "Europe/London",
            "time_now": "2026-11-28 15:00:00"
          }
        }
        """.data(using: .utf8) ?? Data()

        MockURLProtocol.handler = { request in
            #expect(request.value(forHTTPHeaderField: "User-Agent") == "CustomAgent/1.0")
            let url = try #require(request.url)
            let response = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            return (response, json)
        }

        let client = XtreamClient(session: makeSession())
        let info = try await client.authenticate(
            baseURL: "panel.example.com:8080",
            username: "user1",
            password: "secret",
            userAgent: "CustomAgent/1.0"
        )

        #expect(info.isActive)
        #expect(info.activeConnections == 1)
        #expect(info.maxConnections == 3)
        #expect(info.allowedFormats == ["m3u8", "ts"])
        #expect(info.serverTimezone == "Europe/London")
    }

    @Test("Throws authenticationFailed when auth is 0")
    func rejectsInvalidAuth() async throws {
        let json = """
        {
          "user_info": {
            "auth": 0,
            "status": "Disabled"
          }
        }
        """.data(using: .utf8) ?? Data()

        MockURLProtocol.handler = { request in
            let url = try #require(request.url)
            let response = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            return (response, json)
        }

        let client = XtreamClient(session: makeSession())
        await #expect(throws: XtreamError.authenticationFailed) {
            try await client.authenticate(
                baseURL: "http://panel.example.com:8080",
                username: "bad",
                password: "bad",
                userAgent: ""
            )
        }
    }

    @Test("Decodes live streams with mixed String and Int fields")
    func fetchesLiveStreamsWithMixedTypes() async throws {
        let json = """
        [
          {
            "stream_id": "1001",
            "name": "UK| SKY SPORTS PREMIER LEAGUE 4K",
            "stream_icon": null,
            "epg_channel_id": "SkySportsPremierLeague.uk",
            "category_id": 42,
            "tv_archive": "1"
          },
          {
            "stream_id": 1002,
            "name": "PT: SPORT TV 1 FHD",
            "stream_icon": "http://img.example.com/logo.png",
            "epg_channel_id": null,
            "category_id": "18",
            "tv_archive": 0
          }
        ]
        """.data(using: .utf8) ?? Data()

        MockURLProtocol.handler = { request in
            let url = try #require(request.url)
            let response = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            return (response, json)
        }

        let client = XtreamClient(session: makeSession())
        let streams = try await client.fetchLiveStreams(
            baseURL: "http://panel.example.com:8080",
            username: "u",
            password: "p",
            userAgent: ""
        )

        #expect(streams.count == 2)
        #expect(streams[0].streamID.value == 1001)
        #expect(streams[0].categoryID?.value == "42")
        #expect(streams[1].streamID.value == 1002)
        #expect(streams[1].categoryID?.value == "18")
    }

    @Test("Builds live stream URLs for ts and m3u8")
    func buildsStreamURL() {
        let tsURL = XtreamClient.buildStreamURL(
            baseURL: "http://panel.example.com:8080/",
            username: "u1",
            password: "p1",
            streamID: 550,
            format: .auto
        )
        let hlsURL = XtreamClient.buildStreamURL(
            baseURL: "http://panel.example.com:8080",
            username: "u1",
            password: "p1",
            streamID: 550,
            format: .m3u8
        )

        #expect(tsURL?.absoluteString == "http://panel.example.com:8080/live/u1/p1/550.ts")
        #expect(hlsURL?.absoluteString == "http://panel.example.com:8080/live/u1/p1/550.m3u8")
    }

    @Test("Decodes short EPG listings from Base64 and plain text while skipping invalid windows")
    func fetchesAndDecodesShortEPG() async throws {
        let encodedTitle = Data("Arsenal vs Chelsea".utf8).base64EncodedString()
        let encodedDesc = Data("Premier League Live".utf8).base64EncodedString()

        #expect(XtreamClient.decodeEPGText(encodedTitle) == "Arsenal vs Chelsea")
        #expect(XtreamClient.decodeEPGText("Plain Text Show") == "Plain Text Show")
        #expect(XtreamClient.decodeEPGText("ESPN") == "ESPN")

        let now = Date(timeIntervalSince1970: 1_764_342_000)
        let start1 = Int(now.timeIntervalSince1970)
        let stop1 = start1 + 5400
        let start2 = stop1
        let stop2 = start2 + 3600

        let json = """
        {
          "epg_listings": [
            {
              "id": "epg-2",
              "title": "Post-Match Show",
              "description": "Studio highlights",
              "start_timestamp": "\(start2)",
              "stop_timestamp": "\(stop2)"
            },
            {
              "id": "epg-1",
              "title": "\(encodedTitle)",
              "description": "\(encodedDesc)",
              "start_timestamp": "\(start1)",
              "stop_timestamp": "\(stop1)"
            },
            {
              "id": "bad-window",
              "title": "Invalid",
              "start_timestamp": "\(stop1)",
              "stop_timestamp": "\(start1)"
            }
          ]
        }
        """.data(using: .utf8) ?? Data()

        MockURLProtocol.handler = { request in
            let url = try #require(request.url)
            let query = url.query ?? ""
            #expect(query.contains("action=get_short_epg"))
            #expect(query.contains("stream_id=777"))
            let response = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            return (response, json)
        }

        let client = XtreamClient(session: makeSession())
        let serverID = UUID()
        let channelID = "\(serverID.uuidString):777"
        let programs = try await client.fetchShortEPG(
            baseURL: "http://panel.example.com:8080",
            username: "u",
            password: "p",
            userAgent: "",
            streamID: 777,
            channelID: channelID
        )

        #expect(programs.count == 2)
        #expect(programs[0].title == "Arsenal vs Chelsea")
        #expect(programs[0].descriptionText == "Premier League Live")
        #expect(programs[0].channelID == channelID)
        #expect(programs[1].title == "Post-Match Show")
    }

    @Test("Allows credential-less authentication while still rejecting explicit denial or empty payload")
    func authenticatesWithoutCredentials() async throws {
        let client = XtreamClient(session: makeSession())

        MockURLProtocol.handler = { request in
            let url = try #require(request.url)
            #expect(url.absoluteString == "http://panel.example.com:8080/player_api.php")
            let data = #"{"user_info":{"auth":1,"status":"Active"}}"#.data(using: .utf8) ?? Data()
            let response = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            return (response, data)
        }
        let infoWithAuth = try await client.authenticate(
            baseURL: "http://panel.example.com:8080",
            username: "",
            password: "",
            userAgent: ""
        )
        #expect(infoWithAuth.isActive)

        MockURLProtocol.handler = { request in
            let url = try #require(request.url)
            #expect(url.absoluteString == "http://panel.example.com:8080/player_api.php")
            let data = #"{"server_info":{"timezone":"UTC"}}"#.data(using: .utf8) ?? Data()
            let response = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            return (response, data)
        }
        let infoServerOnly = try await client.authenticate(
            baseURL: "http://panel.example.com:8080",
            username: "",
            password: "",
            userAgent: ""
        )
        #expect(infoServerOnly.isActive)
        #expect(infoServerOnly.serverTimezone == "UTC")

        MockURLProtocol.handler = { request in
            let url = try #require(request.url)
            let data = #"{"user_info":{"auth":0}}"#.data(using: .utf8) ?? Data()
            let response = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            return (response, data)
        }
        await #expect(throws: XtreamError.authenticationFailed) {
            try await client.authenticate(
                baseURL: "http://panel.example.com:8080",
                username: "",
                password: "",
                userAgent: ""
            )
        }

        MockURLProtocol.handler = { request in
            let url = try #require(request.url)
            let data = #"{}"#.data(using: .utf8) ?? Data()
            let response = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            return (response, data)
        }
        await #expect(throws: XtreamError.authenticationFailed) {
            try await client.authenticate(
                baseURL: "http://panel.example.com:8080",
                username: "",
                password: "",
                userAgent: ""
            )
        }
    }

    @Test("Fetches live streams without credentials")
    func fetchesLiveStreamsWithoutCredentials() async throws {
        let json = """
        [
          {
            "stream_id": 2001,
            "name": "Public Sports HD",
            "category_id": "1"
          }
        ]
        """.data(using: .utf8) ?? Data()

        MockURLProtocol.handler = { request in
            let url = try #require(request.url)
            #expect(url.absoluteString == "http://panel.example.com:8080/player_api.php?action=get_live_streams")
            let response = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            return (response, json)
        }

        let client = XtreamClient(session: makeSession())
        let streams = try await client.fetchLiveStreams(
            baseURL: "http://panel.example.com:8080",
            username: "",
            password: "",
            userAgent: ""
        )

        #expect(streams.count == 1)
        #expect(streams[0].streamID.value == 2001)
    }

    @Test("Builds stream and XMLTV URLs cleanly when credentials are empty or partial")
    func buildsCredentialLessStreamAndXMLTVURLs() {
        let openTS = XtreamClient.buildStreamURL(
            baseURL: "http://panel.example.com:8080/",
            username: "",
            password: "",
            streamID: 550,
            format: .auto
        )
        let openHLS = XtreamClient.buildStreamURL(
            baseURL: "http://panel.example.com:8080",
            username: "",
            password: "",
            streamID: 550,
            format: .m3u8
        )
        let userOnlyTS = XtreamClient.buildStreamURL(
            baseURL: "http://panel.example.com:8080",
            username: "u1",
            password: "",
            streamID: 550,
            format: .auto
        )
        let fullTS = XtreamClient.buildStreamURL(
            baseURL: "http://panel.example.com:8080",
            username: "u1",
            password: "p1",
            streamID: 550,
            format: .auto
        )
        let openXMLTV = XtreamClient.buildXMLTVURL(
            baseURL: "http://panel.example.com:8080",
            username: "",
            password: ""
        )
        let authXMLTV = XtreamClient.buildXMLTVURL(
            baseURL: "http://panel.example.com:8080",
            username: "u1",
            password: "p1"
        )

        #expect(openTS?.absoluteString == "http://panel.example.com:8080/live/550.ts")
        #expect(openHLS?.absoluteString == "http://panel.example.com:8080/live/550.m3u8")
        #expect(userOnlyTS?.absoluteString == "http://panel.example.com:8080/live/u1/550.ts")
        #expect(fullTS?.absoluteString == "http://panel.example.com:8080/live/u1/p1/550.ts")
        #expect(openXMLTV?.absoluteString == "http://panel.example.com:8080/xmltv.php")
        #expect(authXMLTV?.absoluteString == "http://panel.example.com:8080/xmltv.php?username=u1&password=p1")
    }
}
