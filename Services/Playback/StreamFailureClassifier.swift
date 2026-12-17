import Foundation

enum StreamFailureClassifier {
    private static let mediaExtensions: Set<String> = ["ts", "m4s", "mp4", "aac"]
    private static let maxSnippetBytes = 8192

    static func isGeoBlockedHint(categoryName: String, channelName: String) -> Bool {
        let combined = "\(categoryName) \(channelName)".lowercased()
        return combined.contains("geo-blocked")
            || combined.contains("geoblocked")
            || combined.contains("geo blocked")
    }

    static func isGeoBlockedErrorText(_ text: String) -> Bool {
        let lower = text.lowercased()
        return lower.contains("geo-block")
            || lower.contains("geoblock")
            || lower.contains("geofence")
            || lower.contains("region")
            || lower.contains("not available in your country")
    }

    static func parseFirstHLSMediaURI(from manifest: String, baseURL: URL) -> URL? {
        guard manifest.localizedCaseInsensitiveContains("#EXTM3U") else { return nil }
        for rawLine in manifest.components(separatedBy: .newlines) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !trimmed.hasPrefix("#") else { continue }
            return URL(string: trimmed, relativeTo: baseURL)?.absoluteURL
        }
        return nil
    }

    static func classifyHTTPStatus(
        _ statusCode: Int,
        responseSnippet: String = "",
        categoryName: String = "",
        channelName: String = "",
        fallbackMessage: String
    ) -> StreamFailureDiagnosis {
        switch statusCode {
        case 403, 451:
            let explicitGeo = statusCode == 451
                || isGeoBlockedHint(categoryName: categoryName, channelName: channelName)
                || isGeoBlockedErrorText(responseSnippet)
            let message = explicitGeo
                ? "Geo-blocked in your region."
                : "Access denied (HTTP 403). Likely geo-blocked or expired."
            return StreamFailureDiagnosis(kind: .geoBlocked, message: message, isRecoverable: false)

        case 204:
            return StreamFailureDiagnosis(
                kind: .geoBlocked,
                message: "Blacked out or restricted in your region.",
                isRecoverable: false
            )

        case 401:
            return StreamFailureDiagnosis(
                kind: .unavailable,
                message: "Server rejected login credentials (HTTP 401).",
                isRecoverable: false
            )

        case 402:
            return StreamFailureDiagnosis(
                kind: .unavailable,
                message: "Provider account inactive or limit reached (HTTP 402).",
                isRecoverable: false
            )

        case 404, 410:
            return StreamFailureDiagnosis(
                kind: .unavailable,
                message: "Channel is offline or removed (HTTP \(statusCode)).",
                isRecoverable: false
            )

        case 429:
            return StreamFailureDiagnosis(
                kind: .unavailable,
                message: "Too many connections or requests (HTTP 429).",
                isRecoverable: false
            )

        case 400...499:
            return StreamFailureDiagnosis(
                kind: .unavailable,
                message: "Server rejected stream request (HTTP \(statusCode)).",
                isRecoverable: false
            )

        case 502, 504, 522, 524:
            return StreamFailureDiagnosis(
                kind: .unavailable,
                message: "Upstream source unreachable (HTTP \(statusCode)).",
                isRecoverable: false
            )

        case 503:
            return StreamFailureDiagnosis(
                kind: .unavailable,
                message: "Server temporarily overloaded (HTTP 503).",
                isRecoverable: false
            )

        case 500...599:
            return StreamFailureDiagnosis(
                kind: .unavailable,
                message: "Server error (HTTP \(statusCode)).",
                isRecoverable: false
            )

        default:
            return StreamFailureDiagnosis(
                kind: .general,
                message: fallbackMessage,
                isRecoverable: true
            )
        }
    }

    static func classifyNetworkError(_ error: Error, fallbackMessage: String) -> StreamFailureDiagnosis {
        let code: URLError.Code?
        if let urlError = error as? URLError {
            code = urlError.code
        } else {
            let nsError = error as NSError
            code = nsError.domain == NSURLErrorDomain ? URLError.Code(rawValue: nsError.code) : nil
        }

        guard let code else {
            return StreamFailureDiagnosis(kind: .general, message: fallbackMessage, isRecoverable: true)
        }

        switch code {
        case .notConnectedToInternet, .dataNotAllowed:
            return StreamFailureDiagnosis(kind: .unavailable, message: "No internet connection.", isRecoverable: false)
        case .cannotFindHost, .dnsLookupFailed:
            return StreamFailureDiagnosis(kind: .unavailable, message: "Stream host not found (DNS error).", isRecoverable: false)
        case .cannotConnectToHost:
            return StreamFailureDiagnosis(kind: .unavailable, message: "Could not reach stream server.", isRecoverable: false)
        case .secureConnectionFailed, .serverCertificateHasBadDate, .serverCertificateUntrusted,
             .serverCertificateHasUnknownRoot, .serverCertificateNotYetValid,
             .clientCertificateRejected, .clientCertificateRequired:
            return StreamFailureDiagnosis(kind: .unavailable, message: "Secure connection (TLS) failed.", isRecoverable: false)
        case .timedOut:
            return StreamFailureDiagnosis(kind: .timedOut, message: "Stream server didn't respond in time.", isRecoverable: false)
        case .badURL, .unsupportedURL:
            return StreamFailureDiagnosis(kind: .unavailable, message: "Invalid stream URL.", isRecoverable: false)
        case .networkConnectionLost:
            return StreamFailureDiagnosis(kind: .general, message: "Connection dropped by server.", isRecoverable: true)
        default:
            return StreamFailureDiagnosis(kind: .general, message: fallbackMessage, isRecoverable: true)
        }
    }

    static func classifySuccessResponse(
        contentType: String,
        pathExtension: String,
        contentLengthHeader: String?,
        bodyData: Data?,
        fallbackMessage: String
    ) -> StreamFailureDiagnosis? {
        _ = fallbackMessage
        let lowerContentType = contentType.lowercased()
        let lowerExt = pathExtension.lowercased()

        if lowerContentType.contains("html") {
            if let data = bodyData,
               let text = String(data: data, encoding: .utf8),
               isGeoBlockedErrorText(text) {
                return StreamFailureDiagnosis(
                    kind: .geoBlocked,
                    message: "Geo-blocked in your region.",
                    isRecoverable: false
                )
            }
            return StreamFailureDiagnosis(
                kind: .unavailable,
                message: "Server returned a web page instead of video.",
                isRecoverable: false
            )
        }

        if let data = bodyData {
            if data.isEmpty {
                return StreamFailureDiagnosis(
                    kind: .unavailable,
                    message: "Channel returned an empty stream.",
                    isRecoverable: false
                )
            }

            if let text = String(data: data, encoding: .utf8) {
                let trimmedLower = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if trimmedLower.hasPrefix("<!doctype html") || trimmedLower.hasPrefix("<html") {
                    if isGeoBlockedErrorText(text) {
                        return StreamFailureDiagnosis(
                            kind: .geoBlocked,
                            message: "Geo-blocked in your region.",
                            isRecoverable: false
                        )
                    }
                    return StreamFailureDiagnosis(
                        kind: .unavailable,
                        message: "Server returned a web page instead of video.",
                        isRecoverable: false
                    )
                }

                if lowerExt == "m3u8" || lowerContentType.contains("mpegurl") {
                    if !text.localizedCaseInsensitiveContains("#EXTM3U") {
                        if isGeoBlockedErrorText(text) {
                            return StreamFailureDiagnosis(
                                kind: .geoBlocked,
                                message: "Geo-blocked in your region.",
                                isRecoverable: false
                            )
                        }
                        return StreamFailureDiagnosis(
                            kind: .unavailable,
                            message: "Invalid or offline stream playlist.",
                            isRecoverable: false
                        )
                    }
                } else if lowerContentType.contains("json") {
                    if isGeoBlockedErrorText(text) {
                        return StreamFailureDiagnosis(
                            kind: .geoBlocked,
                            message: "Geo-blocked in your region.",
                            isRecoverable: false
                        )
                    }
                    return StreamFailureDiagnosis(
                        kind: .unavailable,
                        message: "Server returned an error instead of video.",
                        isRecoverable: false
                    )
                }
            }
        } else if contentLengthHeader?.trimmingCharacters(in: .whitespacesAndNewlines) == "0" {
            return StreamFailureDiagnosis(
                kind: .unavailable,
                message: "Channel returned an empty stream.",
                isRecoverable: false
            )
        }

        return nil
    }

    static func diagnose(
        request: PlaybackRequest,
        fallbackMessage: String,
        categoryName: String = "",
        channelName: String = ""
    ) async -> StreamFailureDiagnosis {
        guard let scheme = request.url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            return StreamFailureDiagnosis(kind: .general, message: fallbackMessage, isRecoverable: true)
        }

        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 2.5
        config.timeoutIntervalForResource = 3.5
        config.waitsForConnectivity = false
        config.requestCachePolicy = .reloadIgnoringLocalCacheData

        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }

        let trimmedUA = request.userAgent.trimmingCharacters(in: .whitespacesAndNewlines)
        var currentURL = request.url

        for hop in 0..<3 {
            var urlRequest = URLRequest(url: currentURL)
            if !trimmedUA.isEmpty {
                urlRequest.setValue(trimmedUA, forHTTPHeaderField: "User-Agent")
            }

            let useHead = hop == 2 || mediaExtensions.contains(currentURL.pathExtension.lowercased())

            do {
                if useHead {
                    urlRequest.httpMethod = "HEAD"
                    let (_, response) = try await session.data(for: urlRequest)
                    guard let http = response as? HTTPURLResponse else { break }

                    let finalResponse: HTTPURLResponse
                    let usedRangeFallback: Bool
                    if http.statusCode == 405 || http.statusCode == 501 {
                        usedRangeFallback = true
                        var getFallback = URLRequest(url: currentURL)
                        getFallback.httpMethod = "GET"
                        getFallback.setValue("bytes=0-0", forHTTPHeaderField: "Range")
                        if !trimmedUA.isEmpty {
                            getFallback.setValue(trimmedUA, forHTTPHeaderField: "User-Agent")
                        }
                        let (_, rangeResponse) = try await session.bytes(for: getFallback)
                        guard let rangeHTTP = rangeResponse as? HTTPURLResponse else { break }
                        finalResponse = rangeHTTP
                    } else {
                        usedRangeFallback = false
                        finalResponse = http
                    }

                    let diagnosis = classifyHTTPStatus(
                        finalResponse.statusCode,
                        categoryName: categoryName,
                        channelName: channelName,
                        fallbackMessage: fallbackMessage
                    )
                    if !diagnosis.isRecoverable {
                        return diagnosis
                    }

                    if finalResponse.statusCode == 200 || finalResponse.statusCode == 206 {
                        let contentType = finalResponse.value(forHTTPHeaderField: "Content-Type") ?? ""
                        let contentLength = usedRangeFallback ? nil : finalResponse.value(forHTTPHeaderField: "Content-Length")
                        if let successDiagnosis = classifySuccessResponse(
                            contentType: contentType,
                            pathExtension: currentURL.pathExtension,
                            contentLengthHeader: contentLength,
                            bodyData: nil,
                            fallbackMessage: fallbackMessage
                        ) {
                            return successDiagnosis
                        }
                    }
                    break
                } else {
                    urlRequest.httpMethod = "GET"
                    let (bytes, response) = try await session.bytes(for: urlRequest)
                    guard let http = response as? HTTPURLResponse else { break }

                    let contentType = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
                    let ext = currentURL.pathExtension.lowercased()
                    let isTextOrManifest = contentType.isEmpty
                        || contentType.contains("mpegurl")
                        || contentType.contains("text")
                        || contentType.contains("json")
                        || contentType.contains("xml")
                        || contentType.contains("html")
                        || ext == "m3u8"
                        || ext == "m3u"
                    let shouldReadSnippet = http.statusCode == 403
                        || http.statusCode == 451
                        || ((http.statusCode == 200 || http.statusCode == 206) && isTextOrManifest)

                    var buffer = Data()
                    if shouldReadSnippet {
                        buffer.reserveCapacity(4096)
                        do {
                            for try await byte in bytes {
                                buffer.append(byte)
                                if buffer.count >= maxSnippetBytes {
                                    break
                                }
                            }
                        } catch {
                            if buffer.isEmpty && (http.statusCode == 200 || http.statusCode == 206) {
                                return classifyNetworkError(error, fallbackMessage: fallbackMessage)
                            }
                        }
                    }

                    let snippet = String(data: buffer, encoding: .utf8) ?? ""
                    let diagnosis = classifyHTTPStatus(
                        http.statusCode,
                        responseSnippet: snippet,
                        categoryName: categoryName,
                        channelName: channelName,
                        fallbackMessage: fallbackMessage
                    )
                    if !diagnosis.isRecoverable {
                        return diagnosis
                    }

                    if http.statusCode == 200 || http.statusCode == 206 {
                        if let successDiagnosis = classifySuccessResponse(
                            contentType: contentType,
                            pathExtension: ext,
                            contentLengthHeader: http.value(forHTTPHeaderField: "Content-Length"),
                            bodyData: shouldReadSnippet ? buffer : nil,
                            fallbackMessage: fallbackMessage
                        ) {
                            return successDiagnosis
                        }

                        if let nextURL = parseFirstHLSMediaURI(from: snippet, baseURL: http.url ?? currentURL),
                           nextURL != currentURL {
                            currentURL = nextURL
                            continue
                        }
                    }
                    break
                }
            } catch {
                return classifyNetworkError(error, fallbackMessage: fallbackMessage)
            }
        }

        return StreamFailureDiagnosis(kind: .general, message: fallbackMessage, isRecoverable: true)
    }
}
