import Foundation

actor M3UClient {
    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    /// Normalizes a playlist URL while preserving path and query string parameters
    /// such as `/get.php?username=...&type=m3u_plus`.
    static func normalizePlaylistURL(_ rawInput: String) throws -> String {
        var candidate = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !candidate.isEmpty else {
            throw XtreamError.invalidURL
        }

        if !candidate.contains("://") {
            candidate = "http://\(candidate)"
        }

        guard var components = URLComponents(string: candidate),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = components.host,
              !host.isEmpty else {
            throw XtreamError.invalidURL
        }

        components.scheme = scheme
        components.fragment = nil

        guard let normalized = components.string else {
            throw XtreamError.invalidURL
        }
        return normalized
    }

    func fetchPlaylist(from urlString: String, userAgent: String) async throws -> M3UPlaylist {
        let normalized = try Self.normalizePlaylistURL(urlString)
        guard let url = URL(string: normalized) else {
            throw XtreamError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 60
        let effectiveUA = userAgent.trimmingCharacters(in: .whitespacesAndNewlines)
        request.setValue(
            effectiveUA.isEmpty ? XtreamClient.defaultUserAgent : effectiveUA,
            forHTTPHeaderField: "User-Agent"
        )

        let rawData: Data
        let response: URLResponse
        do {
            (rawData, response) = try await session.data(for: request)
        } catch {
            throw XtreamError.networkError(error.localizedDescription)
        }

        if let httpResponse = response as? HTTPURLResponse,
           !(200 ... 299).contains(httpResponse.statusCode) {
            if httpResponse.statusCode == 401 || httpResponse.statusCode == 403 {
                throw XtreamError.authenticationFailed
            }
            throw XtreamError.httpError(httpResponse.statusCode)
        }

        let data: Data
        do {
            data = try GzipDecompressor.decompressIfNeeded(rawData)
        } catch {
            throw XtreamError.decodingFailed("m3u archive")
        }

        let text = String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .isoLatin1)
            ?? ""
        let playlist = M3UParser.parse(text)
        guard !playlist.entries.isEmpty else {
            throw XtreamError.decodingFailed("no playable channels found in M3U playlist")
        }
        return playlist
    }
}
