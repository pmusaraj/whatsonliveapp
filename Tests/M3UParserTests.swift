import Foundation
import Testing
import zlib
@testable import WhatsOnLive

private final class M3UMockURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?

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

@Suite("M3UParser", .serialized)
struct M3UParserTests {
    private func makeSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [M3UMockURLProtocol.self]
        return URLSession(configuration: config)
    }

    private func gzipCompress(_ input: Data) -> Data {
        var stream = z_stream()
        let status = deflateInit2_(
            &stream,
            Z_DEFAULT_COMPRESSION,
            Z_DEFLATED,
            MAX_WBITS + 16,
            8,
            Z_DEFAULT_STRATEGY,
            ZLIB_VERSION,
            Int32(MemoryLayout<z_stream>.size)
        )
        #expect(status == Z_OK)
        defer { deflateEnd(&stream) }

        var output = Data()
        let chunkSize = 16_384
        var buffer = [UInt8](repeating: 0, count: chunkSize)

        input.withUnsafeBytes { rawBuffer in
            if let base = rawBuffer.bindMemory(to: Bytef.self).baseAddress {
                stream.next_in = UnsafeMutablePointer<Bytef>(mutating: base)
                stream.avail_in = uInt(input.count)
            }

            var rc: Int32 = Z_OK
            repeat {
                let produced: Int = buffer.withUnsafeMutableBufferPointer { bufPtr in
                    stream.next_out = bufPtr.baseAddress
                    stream.avail_out = uInt(chunkSize)
                    rc = deflate(&stream, Z_FINISH)
                    return chunkSize - Int(stream.avail_out)
                }
                if produced > 0 {
                    output.append(buffer, count: produced)
                }
            } while rc == Z_OK
            #expect(rc == Z_STREAM_END)
        }

        return output
    }

    @Test("Parses EXTM3U url-tvg, EXTINF attributes with quoted commas, EXTGRP, EXTVLCOPT, and pipe User-Agent")
    func parsesRichM3UPlaylist() {
        let m3u = "\u{FEFF}" + [
            #"#EXTM3U url-tvg="https://epg.example.com/guide.xml,https://backup.example.com/guide.xml""#,
            #"#EXTINF:-1 tvg-id="SkySports.uk" tvg-name="UK: Sky, Sports" tvg-logo="https://img.example.com/sky.png" group-title="UK, Sports",UK: Sky Sports Main"#,
            #"#EXTVLCOPT:http-user-agent="CustomVLC/3.0""#,
            "https://cdn.example.com/live/sky.m3u8\r",
            "",
            #"#EXTINF:-1 tvg-id="ESPN.us",ESPN USA"#,
            "#EXTGRP:US Sports",
            "http://cdn.example.com/espn/index.m3u8|User-Agent=PipeAgent%2F2.1&Referer=http://example.com",
            "#EXTINF:-1,Bad Relative Path",
            "/relative/path/ignored.ts",
            "https://cdn.example.com/raw_stream/live.ts"
        ].joined(separator: "\r\n")

        let playlist = M3UParser.parse(m3u)
        #expect(playlist.epgURL == "https://epg.example.com/guide.xml")
        #expect(playlist.entries.count == 3)

        let first = playlist.entries[0]
        #expect(first.name == "UK: Sky Sports Main")
        #expect(first.tvgID == "SkySports.uk")
        #expect(first.tvgLogo == "https://img.example.com/sky.png")
        #expect(first.groupTitle == "UK, Sports")
        #expect(first.userAgent == "CustomVLC/3.0")
        #expect(first.streamURL == "https://cdn.example.com/live/sky.m3u8")

        let second = playlist.entries[1]
        #expect(second.name == "ESPN USA")
        #expect(second.groupTitle == "US Sports")
        #expect(second.userAgent == "PipeAgent/2.1")
        #expect(second.streamURL == "http://cdn.example.com/espn/index.m3u8")

        let third = playlist.entries[2]
        #expect(third.name == "live.ts")
        #expect(third.groupTitle.isEmpty)
        #expect(third.streamURL == "https://cdn.example.com/raw_stream/live.ts")
    }

    @Test("Produces deterministic stream IDs across parses and handles duplicate URLs cleanly")
    func producesDeterministicStreamIDsAndDeduplicatesCollisions() {
        let m3u = """
        #EXTM3U x-tvg-url="https://epg.example.com/xtvg.xml"
        #EXTINF:-1,Feed One
        https://stream.example.com/channel/1.m3u8
        #EXTINF:-1,Feed One Mirror
        https://stream.example.com/channel/1.m3u8
        """

        let firstParse = M3UParser.parse(m3u)
        let secondParse = M3UParser.parse(m3u)

        #expect(firstParse.epgURL == "https://epg.example.com/xtvg.xml")
        #expect(firstParse.entries.count == 2)
        #expect(firstParse.entries[0].streamID > 0)
        #expect(firstParse.entries[1].streamID > 0)
        #expect(firstParse.entries[0].streamID != firstParse.entries[1].streamID)
        #expect(firstParse.entries.map(\.streamID) == secondParse.entries.map(\.streamID))
    }

    @Test("Normalizes playlist URLs while preserving path and query parameters")
    func normalizesPlaylistURLPreservingPathAndQuery() throws {
        let normalized = try M3UClient.normalizePlaylistURL(
            "  panel.example.com:8080/get.php?username=demo&password=123&type=m3u_plus#frag  "
        )
        #expect(normalized == "http://panel.example.com:8080/get.php?username=demo&password=123&type=m3u_plus")

        #expect(throws: XtreamError.invalidURL) {
            try M3UClient.normalizePlaylistURL("   ")
        }
        #expect(throws: XtreamError.invalidURL) {
            try M3UClient.normalizePlaylistURL("ftp://example.com/list.m3u")
        }
    }

    @Test("M3UClient fetches plain UTF-8 and gzipped playlists and rejects HTTP 404 or non-M3U HTML")
    func fetchesPlainGzipAndRejectsInvalidResponses() async throws {
        let body = """
        #EXTM3U url-tvg="https://epg.example.com/all.xml.gz"
        #EXTINF:-1 group-title="Sports",Arena TV
        https://video.example.com/arena.m3u8
        """

        M3UMockURLProtocol.handler = { request in
            let url = try #require(request.url)
            let response = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            return (response, Data(body.utf8))
        }
        let client = M3UClient(session: makeSession())
        let plain = try await client.fetchPlaylist(from: "https://example.com/list.m3u", userAgent: "")
        #expect(plain.epgURL == "https://epg.example.com/all.xml.gz")
        #expect(plain.entries.count == 1)

        let gzippedData = gzipCompress(Data(body.utf8))
        M3UMockURLProtocol.handler = { request in
            let url = try #require(request.url)
            let response = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            return (response, gzippedData)
        }
        let unpacked = try await client.fetchPlaylist(from: "https://example.com/list.m3u.gz", userAgent: "Custom/1.0")
        #expect(unpacked == plain)

        M3UMockURLProtocol.handler = { request in
            let url = try #require(request.url)
            let response = try #require(HTTPURLResponse(url: url, statusCode: 404, httpVersion: nil, headerFields: nil))
            return (response, Data())
        }
        await #expect(throws: XtreamError.httpError(404)) {
            try await client.fetchPlaylist(from: "https://example.com/missing.m3u", userAgent: "")
        }

        M3UMockURLProtocol.handler = { request in
            let url = try #require(request.url)
            let response = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            return (response, Data("<html><body>Not a playlist</body></html>".utf8))
        }
        await #expect(throws: XtreamError.decodingFailed("no playable channels found in M3U playlist")) {
            try await client.fetchPlaylist(from: "https://example.com/index.html", userAgent: "")
        }
    }

    @Test("ServerSummary resolves direct M3U URLs and channel User-Agent overrides cleanly")
    func resolvesM3UAndXtreamStreamsAndUserAgents() {
        let serverID = UUID()
        let m3uServer = ServerSummary(
            id: serverID,
            name: "Sports M3U",
            colorToken: .purple,
            preferredFormat: .auto,
            baseURL: "https://example.com/playlist.m3u",
            username: "",
            password: "",
            userAgent: "ServerUA/1.0",
            sourceKind: .m3u
        )
        let m3uChannel = LiveChannelSnapshot(
            id: "\(serverID.uuidString):123",
            serverID: serverID,
            streamID: 123,
            name: "Sports 1",
            normalizedName: "Sports 1",
            canonicalNetworkID: nil,
            region: .us,
            resolutionTier: .fhd,
            fpsHint: 60,
            isRaw: false,
            isBackup: false,
            isEventChannel: false,
            categoryID: "Sports",
            categoryName: "Sports",
            epgChannelID: "",
            iconURL: "",
            isFavorite: false,
            directStreamURL: "https://edge.example.com/sports1.m3u8",
            streamUserAgent: "ChannelUA/2.0"
        )
        let m3uMissingDirect = LiveChannelSnapshot(
            id: "\(serverID.uuidString):124",
            serverID: serverID,
            streamID: 124,
            name: "Broken M3U",
            normalizedName: "Broken M3U",
            canonicalNetworkID: nil,
            region: .other,
            resolutionTier: .unknown,
            fpsHint: nil,
            isRaw: false,
            isBackup: false,
            isEventChannel: false,
            categoryID: "General",
            categoryName: "General",
            epgChannelID: "",
            iconURL: "",
            isFavorite: false
        )

        #expect(m3uServer.resolvedStreamURL(for: m3uChannel)?.absoluteString == "https://edge.example.com/sports1.m3u8")
        #expect(m3uServer.resolvedUserAgent(for: m3uChannel) == "ChannelUA/2.0")
        #expect(m3uServer.resolvedStreamURL(for: m3uMissingDirect) == nil)
        #expect(m3uServer.resolvedUserAgent(for: m3uMissingDirect) == "ServerUA/1.0")

        let xtreamServer = ServerSummary(
            id: serverID,
            name: "Xtream",
            colorToken: .blue,
            preferredFormat: .m3u8,
            baseURL: "http://panel.example.com:8080",
            username: "u1",
            password: "p1",
            userAgent: ""
        )
        #expect(
            xtreamServer.resolvedStreamURL(for: m3uMissingDirect)?.absoluteString
                == "http://panel.example.com:8080/live/u1/p1/124.m3u8"
        )
        #expect(xtreamServer.resolvedUserAgent(for: m3uMissingDirect) == XtreamClient.defaultUserAgent)
    }

    @Test("SyncedServerPayload decodes legacy JSON missing sourceKindRaw with xtream default")
    func decodesLegacySyncedServerPayload() throws {
        let id = UUID()
        let json = """
        {
          "id": "\(id.uuidString)",
          "name": "Legacy Xtream",
          "baseURL": "http://panel.example.com:8080",
          "username": "u",
          "password": "p",
          "colorTokenRaw": "blue",
          "userAgent": "",
          "preferredFormatRaw": "auto",
          "customEPGURL": "",
          "epgOffsetMinutes": 0,
          "createdAt": 100,
          "updatedAt": 200,
          "isDeleted": false
        }
        """.data(using: .utf8)!

        let decoded = try JSONDecoder().decode(SyncedServerPayload.self, from: json)
        #expect(decoded.id == id)
        #expect(decoded.sourceKindRaw == ServerSourceKind.xtream.rawValue)
    }
}
