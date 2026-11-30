import Foundation

actor XtreamClient {
    static let defaultUserAgent = "VLC/3.0.20"

    private let session: URLSession
    private let decoder = JSONDecoder()

    init(session: URLSession = .shared) {
        self.session = session
    }

    func authenticate(
        baseURL: String,
        username: String,
        password: String,
        userAgent: String
    ) async throws -> XtreamAccountInfo {
        let normalizedBase = try ServerURLNormalizer.normalize(baseURL)
        let url = try buildAPIURL(
            baseURL: normalizedBase,
            username: username,
            password: password,
            action: nil
        )
        let data = try await performGET(url: url, userAgent: userAgent)

        let payload: XtreamAuthResponse
        do {
            payload = try decoder.decode(XtreamAuthResponse.self, from: data)
        } catch {
            throw XtreamError.decodingFailed("auth payload")
        }

        let hasCredentials = !username.isEmpty || !password.isEmpty
        if let userInfo = payload.userInfo {
            if let authCode = userInfo.auth?.value {
                guard authCode == 1 else {
                    throw XtreamError.authenticationFailed
                }
            } else if hasCredentials {
                throw XtreamError.authenticationFailed
            }
        } else {
            guard !hasCredentials, payload.serverInfo != nil else {
                throw XtreamError.authenticationFailed
            }
        }

        let status = payload.userInfo?.status?.value ?? "Active"
        guard status.caseInsensitiveCompare("Active") == .orderedSame else {
            throw XtreamError.inactiveAccount(status)
        }

        var expirationDate: Date?
        if let expRaw = payload.userInfo?.expDate?.value,
           let expSeconds = Double(expRaw.trimmingCharacters(in: .whitespacesAndNewlines)),
           expSeconds > 0 {
            expirationDate = Date(timeIntervalSince1970: expSeconds)
        }

        return XtreamAccountInfo(
            status: status,
            expirationDate: expirationDate,
            activeConnections: max(0, payload.userInfo?.activeCons?.value ?? 0),
            maxConnections: max(1, payload.userInfo?.maxConnections?.value ?? 1),
            allowedFormats: payload.userInfo?.allowedOutputFormats ?? [],
            serverTimezone: payload.serverInfo?.timezone ?? "",
            serverTimeNow: payload.serverInfo?.timeNow ?? ""
        )
    }

    func fetchLiveCategories(
        baseURL: String,
        username: String,
        password: String,
        userAgent: String
    ) async throws -> [XtreamCategoryDTO] {
        let normalizedBase = try ServerURLNormalizer.normalize(baseURL)
        let url = try buildAPIURL(
            baseURL: normalizedBase,
            username: username,
            password: password,
            action: "get_live_categories"
        )
        let data = try await performGET(url: url, userAgent: userAgent)
        do {
            return try decoder.decode([XtreamCategoryDTO].self, from: data)
        } catch {
            throw XtreamError.decodingFailed("live categories")
        }
    }

    func fetchLiveStreams(
        baseURL: String,
        username: String,
        password: String,
        userAgent: String
    ) async throws -> [XtreamLiveStreamDTO] {
        let normalizedBase = try ServerURLNormalizer.normalize(baseURL)
        let url = try buildAPIURL(
            baseURL: normalizedBase,
            username: username,
            password: password,
            action: "get_live_streams"
        )
        let data = try await performGET(url: url, userAgent: userAgent)
        do {
            return try decoder.decode([XtreamLiveStreamDTO].self, from: data)
        } catch {
            throw XtreamError.decodingFailed("live streams")
        }
    }

    func fetchShortEPG(
        baseURL: String,
        username: String,
        password: String,
        userAgent: String,
        streamID: Int,
        channelID: String,
        limit: Int = 12
    ) async throws -> [GuideProgram] {
        let normalizedBase = try ServerURLNormalizer.normalize(baseURL)
        let url = try buildAPIURL(
            baseURL: normalizedBase,
            username: username,
            password: password,
            action: "get_short_epg",
            extraQueryItems: [
                URLQueryItem(name: "stream_id", value: String(streamID)),
                URLQueryItem(name: "limit", value: String(limit))
            ]
        )
        let data = try await performGET(url: url, userAgent: userAgent)
        guard let payload = try? decoder.decode(XtreamShortEPGResponse.self, from: data),
              let listings = payload.epgListings,
              !listings.isEmpty else {
            return []
        }

        let dateFormatter = DateFormatter()
        dateFormatter.locale = Locale(identifier: "en_US_POSIX")
        dateFormatter.dateFormat = "yyyy-MM-dd HH:mm:ss"

        var programs: [GuideProgram] = []
        programs.reserveCapacity(listings.count)

        for (index, listing) in listings.enumerated() {
            let decodedTitle = Self.decodeEPGText(listing.title?.value ?? "")
            guard !decodedTitle.isEmpty else { continue }

            guard let startAt = Self.parseEPGDate(
                timestampRaw: listing.startTimestamp?.value,
                dateString: listing.start?.value,
                formatter: dateFormatter
            ),
            let endAt = Self.parseEPGDate(
                timestampRaw: listing.stopTimestamp?.value,
                dateString: listing.end?.value,
                formatter: dateFormatter
            ),
            endAt > startAt else {
                continue
            }

            let decodedDesc = Self.decodeEPGText(listing.description?.value ?? "")
            let listingID = listing.id?.value ?? "\(index)-\(Int(startAt.timeIntervalSince1970))"

            programs.append(
                GuideProgram(
                    id: "\(channelID):\(listingID)",
                    channelID: channelID,
                    title: decodedTitle,
                    subtitle: nil,
                    descriptionText: decodedDesc.isEmpty ? nil : decodedDesc,
                    startAt: startAt,
                    endAt: endAt,
                    isFromSportsFeed: false
                )
            )
        }

        return programs.sorted { $0.startAt < $1.startAt }
    }

    static func decodeEPGText(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }

        if !trimmed.contains(where: \.isWhitespace),
           let data = Data(base64Encoded: trimmed),
           let decoded = String(data: data, encoding: .utf8) {
            let cleaned = decoded.trimmingCharacters(in: .whitespacesAndNewlines)
            let hasControlChars = cleaned.unicodeScalars.contains {
                $0.value < 0x20 && $0.value != 0x0A && $0.value != 0x0D && $0.value != 0x09
            }
            if !cleaned.isEmpty && !hasControlChars {
                return cleaned
            }
        }
        return trimmed
    }

    private static func parseEPGDate(
        timestampRaw: String?,
        dateString: String?,
        formatter: DateFormatter
    ) -> Date? {
        if let raw = timestampRaw?.trimmingCharacters(in: .whitespacesAndNewlines),
           let seconds = Double(raw),
           seconds > 0 {
            return Date(timeIntervalSince1970: seconds)
        }
        if let raw = dateString?.trimmingCharacters(in: .whitespacesAndNewlines),
           !raw.isEmpty {
            return formatter.date(from: raw)
        }
        return nil
    }

    private static func credentialQueryItems(username: String, password: String) -> [URLQueryItem] {
        var items: [URLQueryItem] = []
        if !username.isEmpty {
            items.append(URLQueryItem(name: "username", value: username))
        }
        if !password.isEmpty {
            items.append(URLQueryItem(name: "password", value: password))
        }
        return items
    }

    static func buildStreamURL(
        baseURL: String,
        username: String,
        password: String,
        streamID: Int,
        format: StreamOutputFormat,
        engineType: PlaybackEngineType = .vlc
    ) -> URL? {
        guard let normalized = try? ServerURLNormalizer.normalize(baseURL),
              var components = URLComponents(string: normalized) else {
            return nil
        }

        let safeUser = username.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? username
        let safePass = password.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? password
        let ext = format.fileExtension(for: engineType)
        let existingPath = components.path
        var segments = ["live"]
        if !safeUser.isEmpty {
            segments.append(safeUser)
        }
        if !safePass.isEmpty {
            segments.append(safePass)
        }
        segments.append("\(streamID).\(ext)")
        components.path = "\(existingPath)/\(segments.joined(separator: "/"))"
        return components.url
    }

    static func buildXMLTVURL(
        baseURL: String,
        username: String,
        password: String
    ) -> URL? {
        guard let normalized = try? ServerURLNormalizer.normalize(baseURL),
              var components = URLComponents(string: normalized) else {
            return nil
        }

        let existingPath = components.path
        components.path = "\(existingPath)/xmltv.php"
        let queryItems = credentialQueryItems(username: username, password: password)
        components.queryItems = queryItems.isEmpty ? nil : queryItems
        return components.url
    }

    func downloadEPGFile(from url: URL, userAgent: String) async throws -> URL {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 60
        let effectiveUA = userAgent.trimmingCharacters(in: .whitespacesAndNewlines)
        request.setValue(effectiveUA.isEmpty ? Self.defaultUserAgent : effectiveUA, forHTTPHeaderField: "User-Agent")

        let tempLocation: URL
        let response: URLResponse
        do {
            (tempLocation, response) = try await session.download(for: request)
        } catch {
            throw XtreamError.networkError(error.localizedDescription)
        }

        if let httpResponse = response as? HTTPURLResponse,
           !(200 ... 299).contains(httpResponse.statusCode) {
            try? FileManager.default.removeItem(at: tempLocation)
            if httpResponse.statusCode == 401 || httpResponse.statusCode == 403 {
                throw XtreamError.authenticationFailed
            }
            throw XtreamError.httpError(httpResponse.statusCode)
        }

        let destinationURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("xmltv-\(UUID().uuidString).tmp")
        try? FileManager.default.removeItem(at: destinationURL)
        do {
            try FileManager.default.moveItem(at: tempLocation, to: destinationURL)
        } catch {
            throw XtreamError.networkError(error.localizedDescription)
        }
        return destinationURL
    }

    private func buildAPIURL(
        baseURL: String,
        username: String,
        password: String,
        action: String?,
        extraQueryItems: [URLQueryItem] = []
    ) throws -> URL {
        guard var components = URLComponents(string: baseURL) else {
            throw XtreamError.invalidURL
        }

        components.path = "\(components.path)/player_api.php"
        var queryItems = Self.credentialQueryItems(username: username, password: password)
        if let action {
            queryItems.append(URLQueryItem(name: "action", value: action))
        }
        queryItems.append(contentsOf: extraQueryItems)
        components.queryItems = queryItems.isEmpty ? nil : queryItems

        guard let url = components.url else {
            throw XtreamError.invalidURL
        }
        return url
    }

    private func performGET(url: URL, userAgent: String) async throws -> Data {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 30
        let effectiveUA = userAgent.trimmingCharacters(in: .whitespacesAndNewlines)
        request.setValue(effectiveUA.isEmpty ? Self.defaultUserAgent : effectiveUA, forHTTPHeaderField: "User-Agent")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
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

        return data
    }
}
