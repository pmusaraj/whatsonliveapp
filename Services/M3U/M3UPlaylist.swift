import Foundation

struct M3UEntry: Sendable, Equatable {
    let streamID: Int
    let name: String
    let streamURL: String
    let groupTitle: String
    let tvgID: String
    let tvgLogo: String
    let userAgent: String
    let isRadio: Bool
    let language: String

    init(
        streamID: Int,
        name: String,
        streamURL: String,
        groupTitle: String,
        tvgID: String,
        tvgLogo: String,
        userAgent: String,
        isRadio: Bool = false,
        language: String = ""
    ) {
        self.streamID = streamID
        self.name = name
        self.streamURL = streamURL
        self.groupTitle = groupTitle
        self.tvgID = tvgID
        self.tvgLogo = tvgLogo
        self.userAgent = userAgent
        self.isRadio = isRadio
        self.language = language
    }
}

struct M3UPlaylist: Sendable, Equatable {
    let epgURL: String?
    let entries: [M3UEntry]
}

enum M3UParser {
    private struct PendingMetadata {
        var name: String = ""
        var tvgID: String = ""
        var tvgName: String = ""
        var tvgLogo: String = ""
        var groupTitle: String = ""
        var userAgent: String = ""
        var isRadioExplicit: Bool = false
        var language: String = ""
    }

    static func parse(_ content: String) -> M3UPlaylist {
        var slice = content[...]
        if slice.hasPrefix("\u{FEFF}") {
            slice = slice.dropFirst()
        }

        var detectedEPGURL: String?
        var entries: [M3UEntry] = []
        var pending = PendingMetadata()
        var usedStreamIDs = Set<Int>()
        var radioCategoryCache: [String: Bool] = [:]

        for rawLine in slice.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }

            if line.hasPrefix("#") {
                if hasASCIIPrefix(line, "#EXTM3U") {
                    if detectedEPGURL == nil {
                        let attrs = parseAttributes(in: String(line.dropFirst(7)))
                        let rawEPG = attrs["url-tvg"] ?? attrs["x-tvg-url"] ?? ""
                        detectedEPGURL = firstValidHTTPURL(fromCommaSeparated: rawEPG)
                    }
                } else if hasASCIIPrefix(line, "#EXTINF:") {
                    let payload = String(line.dropFirst(8))
                    let (headerPart, displayName) = splitOnFirstUnquotedComma(payload)
                    let attrs = parseAttributes(in: headerPart)
                    pending.tvgID = attrs["tvg-id"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    pending.tvgName = attrs["tvg-name"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    pending.tvgLogo = attrs["tvg-logo"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    if let group = attrs["group-title"]?.trimmingCharacters(in: .whitespacesAndNewlines), !group.isEmpty {
                        pending.groupTitle = group
                    }
                    let radioAttr = attrs["radio"]?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
                    pending.isRadioExplicit = ["true", "1", "yes"].contains(radioAttr)
                    let rawLang = (attrs["tvg-language"] ?? attrs["language"] ?? "")
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if !rawLang.isEmpty {
                        pending.language = rawLang
                    }
                    let cleanDisplay = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
                    pending.name = cleanDisplay.isEmpty ? pending.tvgName : cleanDisplay
                } else if hasASCIIPrefix(line, "#EXTGRP:") {
                    if pending.groupTitle.isEmpty {
                        pending.groupTitle = String(line.dropFirst(8)).trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                } else if hasASCIIPrefix(line, "#EXTVLCOPT:") {
                    let opt = String(line.dropFirst(11)).trimmingCharacters(in: .whitespacesAndNewlines)
                    if hasASCIIPrefix(opt, "HTTP-USER-AGENT=") {
                        let rawUA = String(opt.dropFirst("http-user-agent=".count))
                        let cleanUA = stripSurroundingQuotes(rawUA).trimmingCharacters(in: .whitespacesAndNewlines)
                        if !cleanUA.isEmpty {
                            pending.userAgent = cleanUA
                        }
                    }
                }
                continue
            }

            defer { pending = PendingMetadata() }

            let (cleanURLString, inlineUA) = extractStreamURLAndUserAgent(from: line)
            guard isValidHTTPURL(cleanURLString) else {
                continue
            }

            let effectiveUA = !inlineUA.isEmpty ? inlineUA : pending.userAgent
            let resolvedName: String = if !pending.name.isEmpty {
                pending.name
            } else if !pending.tvgName.isEmpty {
                pending.tvgName
            } else {
                fallbackName(for: cleanURLString)
            }

            let streamID = stableStreamID(for: cleanURLString, usedIDs: &usedStreamIDs)
            let isRadioCategory: Bool
            if pending.groupTitle.isEmpty {
                isRadioCategory = false
            } else if let cached = radioCategoryCache[pending.groupTitle] {
                isRadioCategory = cached
            } else {
                let detected = SportsCategoryDetector.isRadioCategory(pending.groupTitle)
                radioCategoryCache[pending.groupTitle] = detected
                isRadioCategory = detected
            }
            let inferredRadio = pending.isRadioExplicit
                || isRadioCategory
                || SportsCategoryDetector.isAudioStreamURL(cleanURLString)
            entries.append(
                M3UEntry(
                    streamID: streamID,
                    name: resolvedName,
                    streamURL: cleanURLString,
                    groupTitle: pending.groupTitle,
                    tvgID: pending.tvgID,
                    tvgLogo: pending.tvgLogo,
                    userAgent: effectiveUA,
                    isRadio: inferredRadio,
                    language: pending.language
                )
            )
        }

        return M3UPlaylist(epgURL: detectedEPGURL, entries: entries)
    }

    private static func splitOnFirstUnquotedComma(_ text: String) -> (String, String) {
        var activeQuote: Character?
        for index in text.indices {
            let ch = text[index]
            if let quote = activeQuote {
                if ch == quote {
                    activeQuote = nil
                }
            } else {
                if ch == "\"" || ch == "'" {
                    activeQuote = ch
                } else if ch == "," {
                    let next = text.index(after: index)
                    return (String(text[..<index]), String(text[next...]))
                }
            }
        }
        return (text, "")
    }

    private static func parseAttributes(in text: String) -> [String: String] {
        var result: [String: String] = [:]
        var index = text.startIndex

        while index < text.endIndex {
            while index < text.endIndex, text[index].isWhitespace {
                index = text.index(after: index)
            }
            guard index < text.endIndex else { break }

            let keyStart = index
            while index < text.endIndex, !text[index].isWhitespace, text[index] != "=" {
                index = text.index(after: index)
            }
            let rawKey = String(text[keyStart..<index]).lowercased()

            guard index < text.endIndex, text[index] == "=" else {
                // Skip token without '=' (e.g. duration -1 at start of #EXTINF).
                continue
            }
            index = text.index(after: index) // skip '='

            let value: String
            if index < text.endIndex, (text[index] == "\"" || text[index] == "'") {
                let quote = text[index]
                index = text.index(after: index)
                let valStart = index
                while index < text.endIndex, text[index] != quote {
                    index = text.index(after: index)
                }
                value = String(text[valStart..<index])
                if index < text.endIndex, text[index] == quote {
                    index = text.index(after: index)
                }
            } else {
                let valStart = index
                while index < text.endIndex, !text[index].isWhitespace {
                    index = text.index(after: index)
                }
                value = String(text[valStart..<index])
            }

            if !rawKey.isEmpty {
                result[rawKey] = value
            }
        }

        return result
    }

    private static func extractStreamURLAndUserAgent(from rawLine: String) -> (String, String) {
        guard let pipeIndex = rawLine.firstIndex(of: "|") else {
            return (rawLine.trimmingCharacters(in: .whitespacesAndNewlines), "")
        }

        let urlPart = String(rawLine[..<pipeIndex]).trimmingCharacters(in: .whitespacesAndNewlines)
        let optionsPart = String(rawLine[rawLine.index(after: pipeIndex)...])
        var extractedUA = ""

        for option in optionsPart.split(separator: "&") {
            guard let eqIndex = option.firstIndex(of: "=") else { continue }
            let key = String(option[..<eqIndex])
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
                .replacingOccurrences(of: "_", with: "-")
            guard key == "user-agent" || key == "http-user-agent" else { continue }
            let rawValue = String(option[option.index(after: eqIndex)...])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let unquoted = stripSurroundingQuotes(rawValue)
            let decoded = unquoted.removingPercentEncoding ?? unquoted
            if !decoded.isEmpty {
                extractedUA = decoded
            }
        }

        return (urlPart, extractedUA)
    }

    private static func firstValidHTTPURL(fromCommaSeparated raw: String) -> String? {
        for part in raw.split(separator: ",") {
            let trimmed = String(part).trimmingCharacters(in: .whitespacesAndNewlines)
            if isValidHTTPURL(trimmed) {
                return trimmed
            }
        }
        return nil
    }

    private static func isValidHTTPURL(_ candidate: String) -> Bool {
        guard let components = URLComponents(string: candidate),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = components.host,
              !host.isEmpty else {
            return false
        }
        return true
    }

    private static func stripSurroundingQuotes(_ raw: String) -> String {
        guard raw.count >= 2 else { return raw }
        if (raw.hasPrefix("\"") && raw.hasSuffix("\"")) || (raw.hasPrefix("'") && raw.hasSuffix("'")) {
            return String(raw.dropFirst().dropLast())
        }
        return raw
    }

    private static func fallbackName(for urlString: String) -> String {
        guard let url = URL(string: urlString) else { return "Channel" }
        let lastComponent = url.lastPathComponent
        if !lastComponent.isEmpty && lastComponent != "/" {
            return lastComponent
        }
        return url.host ?? "Channel"
    }

    /// Computes a deterministic positive 31-bit FNV-1a ID so favorites and overrides
    /// persist across M3U refreshes on all devices.
    private static func stableStreamID(for streamURL: String, usedIDs: inout Set<Int>) -> Int {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in streamURL.utf8 {
            hash ^= UInt64(byte)
            hash &*= 0x100000001b3
        }
        var candidate = Int((hash & 0x7FFF_FFFE) | 1)
        while !usedIDs.insert(candidate).inserted {
            candidate = candidate == Int.max ? 1 : candidate + 1
        }
        return candidate
    }

    private static func hasASCIIPrefix(_ text: String, _ uppercasePrefix: String) -> Bool {
        let textUTF8 = text.utf8
        let prefixUTF8 = uppercasePrefix.utf8
        guard textUTF8.count >= prefixUTF8.count else { return false }
        var tIndex = textUTF8.startIndex
        var pIndex = prefixUTF8.startIndex
        while pIndex < prefixUTF8.endIndex {
            var byte = textUTF8[tIndex]
            if byte >= 97 && byte <= 122 {
                byte &-= 32
            }
            if byte != prefixUTF8[pIndex] {
                return false
            }
            tIndex = textUTF8.index(after: tIndex)
            pIndex = prefixUTF8.index(after: pIndex)
        }
        return true
    }
}
