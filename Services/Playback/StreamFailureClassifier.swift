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
                ? "This channel is geo-blocked in your region."
                : "Access denied (HTTP 403). This channel may be geo-blocked in your region."
            return StreamFailureDiagnosis(kind: .geoBlocked, message: message, isRecoverable: false)

        case 204:
            return StreamFailureDiagnosis(
                kind: .geoBlocked,
                message: "This channel is currently blacked out or restricted in your region.",
                isRecoverable: false
            )

        case 401:
            return StreamFailureDiagnosis(
                kind: .unavailable,
                message: "Stream authorization failed (HTTP 401).",
                isRecoverable: false
            )

        case 404, 410:
            return StreamFailureDiagnosis(
                kind: .unavailable,
                message: "Stream is offline or unavailable (HTTP \(statusCode)).",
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
        config.timeoutIntervalForRequest = 3
        config.timeoutIntervalForResource = 4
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

                    let finalStatus: Int
                    if http.statusCode == 405 {
                        var getFallback = URLRequest(url: currentURL)
                        getFallback.httpMethod = "GET"
                        getFallback.setValue("bytes=0-0", forHTTPHeaderField: "Range")
                        if !trimmedUA.isEmpty {
                            getFallback.setValue(trimmedUA, forHTTPHeaderField: "User-Agent")
                        }
                        let (_, rangeResponse) = try await session.data(for: getFallback)
                        guard let rangeHTTP = rangeResponse as? HTTPURLResponse else { break }
                        finalStatus = rangeHTTP.statusCode
                    } else {
                        finalStatus = http.statusCode
                    }

                    let diagnosis = classifyHTTPStatus(
                        finalStatus,
                        categoryName: categoryName,
                        channelName: channelName,
                        fallbackMessage: fallbackMessage
                    )
                    if !diagnosis.isRecoverable {
                        return diagnosis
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
                        for try await byte in bytes {
                            buffer.append(byte)
                            if buffer.count >= maxSnippetBytes {
                                break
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

                    if (http.statusCode == 200 || http.statusCode == 206),
                       let nextURL = parseFirstHLSMediaURI(from: snippet, baseURL: http.url ?? currentURL),
                       nextURL != currentURL {
                        currentURL = nextURL
                        continue
                    }
                    break
                }
            } catch {
                break
            }
        }

        return StreamFailureDiagnosis(kind: .general, message: fallbackMessage, isRecoverable: true)
    }
}
