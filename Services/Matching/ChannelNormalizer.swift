import Foundation

enum ChannelNormalizer {
    private static let noiseWords: Set<String> = [
        "uhd", "4k", "2160p", "fhd", "1080p", "1080i", "hd", "720p", "sd", "480p",
        "60fps", "50fps", "30fps", "fps", "raw", "hevc", "h265", "h264",
        "vip", "backup", "bk", "direct", "hq", "low", "ultra",
        "v1", "v2", "v3", "v4", "hd1", "hd2", "fhd1"
    ]

    private static let trailingRegionWords: Set<String> = [
        "us", "usa", "uk", "gb", "ca", "can", "qc",
        "fr", "es", "esp", "sp", "pt", "de", "ger"
    ]

    private static let prefixSecondaryTags: Set<String> = [
        "sp", "sport", "sports", "fr", "en", "uk", "us", "ca", "pt", "de", "es",
        "hd", "fhd", "uhd", "sd", "tv", "vip", "raw", "live", "ppv"
    ]

    private static let regionPrefixRules: [(tokens: [String], region: BroadcastRegion)] = [
        (["us", "usa", "united states"], .us),
        (["uk", "gb", "gbr", "united kingdom"], .uk),
        (["ca", "can", "canada"], .ca),
        (["fr", "fra", "france", "french"], .fr),
        (["es", "esp", "sp", "spain", "espana", "españa"], .es),
        (["pt", "prt", "portugal", "portuguese"], .pt),
        (["de", "deu", "ger", "germany", "deutschland", "dach"], .de)
    ]

    private static let compoundRegex = try! NSRegularExpression(
        pattern: #"^\s*[\[\(]?([A-Za-z]{2,14})[\-\s_]([A-Za-z]{2,6})[\]\)]?\s*[:\|\-–—/]+\s*(.+)$"#
    )
    private static let simpleRegex = try! NSRegularExpression(
        pattern: #"^\s*[\[\(]?([A-Za-z]{2,14})[\]\)]?\s*[:\|\-–—/]+\s*(.+)$"#
    )
    private static let parenRegex = try! NSRegularExpression(
        pattern: #"\((4k|uhd|fhd|hd|sd|raw|hevc|vip|backup|60fps|50fps)\)"#,
        options: .caseInsensitive
    )
    private static let nonAlphanumerics = CharacterSet.alphanumerics.inverted

    private static let regionByToken: [String: BroadcastRegion] = {
        var map: [String: BroadcastRegion] = [:]
        for rule in regionPrefixRules {
            for token in rule.tokens where map[token] == nil {
                map[token] = rule.region
            }
        }
        return map
    }()

    static func cleanedNameOnly(from name: String, categoryName: String = "") -> String {
        let foldedCategory = categoryName
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .lowercased()
        let (_, strippedName) = extractRegion(from: name, categoryFolded: foldedCategory)
        let cleanedName = cleanDisplayName(from: strippedName)
        return cleanedName.isEmpty ? name.trimmingCharacters(in: .whitespacesAndNewlines) : cleanedName
    }

    static func normalize(
        name: String,
        categoryName: String,
        hintRegion: BroadcastRegion? = nil
    ) -> NormalizedChannelInfo {
        let foldedName = name
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .lowercased()
        let foldedCategory = categoryName
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .lowercased()

        let (extractedRegion, strippedName) = extractRegion(
            from: name,
            foldedName: foldedName,
            categoryFolded: foldedCategory
        )
        let effectiveRegion = if extractedRegion != .other {
            extractedRegion
        } else if let hintRegion {
            hintRegion
        } else {
            BroadcastRegion.other
        }

        let nameWords = asciiWordSet(in: foldedName)
        let resolutionTier = detectResolution(in: nameWords)
        let fpsHint = detectFPS(in: foldedName, words: nameWords)
        let isRaw = nameWords.contains("raw") || nameWords.contains("direct")
        let isBackup = nameWords.contains("backup") || nameWords.contains("bk")
        let isEventChannel = PPVChannelClassifier.isPPVOrEventChannel(name: name, categoryName: categoryName)
        let cleanedName = cleanDisplayName(from: strippedName)
        let resolvedCleanedName = cleanedName.isEmpty ? name.trimmingCharacters(in: .whitespacesAndNewlines) : cleanedName
        let canonicalNetworkID = NetworkAliasRegistry.resolve(cleanedName: resolvedCleanedName, region: effectiveRegion)

        return NormalizedChannelInfo(
            cleanedName: resolvedCleanedName,
            region: effectiveRegion,
            resolutionTier: resolutionTier,
            fpsHint: fpsHint,
            isRaw: isRaw,
            isBackup: isBackup,
            isEventChannel: isEventChannel,
            canonicalNetworkID: canonicalNetworkID
        )
    }

    private static func extractRegion(
        from rawName: String,
        foldedName: String? = nil,
        categoryFolded: String
    ) -> (BroadcastRegion, String) {
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        let fullRange = NSRange(trimmed.startIndex..., in: trimmed)

        // Try explicit compound tags first ("FR-SP:Canal+ Foot", "US-HD | ESPN") so
        // channels like "USA-ESPN-2" aren't misparsed as prefix "USA" + secondary "ESPN".
        if let match = compoundRegex.firstMatch(in: trimmed, range: fullRange),
           let prefixRange = Range(match.range(at: 1), in: trimmed),
           let secondaryRange = Range(match.range(at: 2), in: trimmed),
           let bodyRange = Range(match.range(at: 3), in: trimmed) {
            let prefix = String(trimmed[prefixRange]).lowercased()
            let secondary = String(trimmed[secondaryRange]).lowercased()
            if let matchedRegion = region(forToken: prefix),
               prefixSecondaryTags.contains(secondary) {
                let remainder = String(trimmed[bodyRange]).trimmingCharacters(in: .whitespacesAndNewlines)
                return (matchedRegion, remainder)
            }
        }

        // Handles single tags with separators ("USA-ESPN-2", "UK-BT Sport 1", "ESP- Dazn 1").
        if let match = simpleRegex.firstMatch(in: trimmed, range: fullRange),
           let prefixRange = Range(match.range(at: 1), in: trimmed),
           let bodyRange = Range(match.range(at: 2), in: trimmed) {
            let prefix = String(trimmed[prefixRange]).lowercased()
            if let matchedRegion = region(forToken: prefix) {
                let remainder = String(trimmed[bodyRange]).trimmingCharacters(in: .whitespacesAndNewlines)
                return (matchedRegion, remainder)
            }
        }

        let resolvedFolded = foldedName ?? trimmed
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .lowercased()
        let words = resolvedFolded
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map(String.init)

        if let firstWord = words.first, let matchedRegion = region(forToken: firstWord), words.count > 1 {
            return (matchedRegion, trimmed)
        }

        if !categoryFolded.isEmpty {
            let categoryWords = asciiWordSet(in: categoryFolded)
            for rule in regionPrefixRules {
                for token in rule.tokens {
                    if token.contains(" ") {
                        if containsBoundedPhrase(categoryFolded, phrase: token) {
                            return (rule.region, trimmed)
                        }
                    } else if categoryWords.contains(token) {
                        return (rule.region, trimmed)
                    }
                }
            }
        }

        return (.other, trimmed)
    }

    private static func region(forToken token: String) -> BroadcastRegion? {
        regionByToken[token]
    }

    private static func detectResolution(in words: Set<String>) -> ResolutionTier {
        if words.contains("4k") || words.contains("uhd") || words.contains("2160p") {
            return .uhd4K
        }
        if words.contains("fhd") || words.contains("1080p") || words.contains("1080i") {
            return .fhd
        }
        if words.contains("hd") || words.contains("720p") {
            return .hd
        }
        if words.contains("sd") || words.contains("480p") {
            return .sd
        }
        return .unknown
    }

    private static func detectFPS(in foldedName: String, words: Set<String>) -> Int? {
        if foldedName.contains("60fps") || words.contains("60p") {
            return 60
        }
        if foldedName.contains("50fps") || words.contains("50p") {
            return 50
        }
        return nil
    }

    private static func cleanDisplayName(from name: String) -> String {
        var working = name
            .replacing("[", with: " ")
            .replacing("]", with: " ")
            .replacing("_", with: " ")
            .replacing("#", with: " ")

        working = parenRegex.stringByReplacingMatches(
            in: working,
            range: NSRange(working.startIndex..., in: working),
            withTemplate: " "
        )

        // Convert hyphen separators between words ("USA-ESPN-2", "Bein-Sports-1FR") to spaces while keeping "+"
        let normalizedHyphens = working.replacing("-", with: " ")
        var tokens = normalizedHyphens.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        tokens = tokens.filter { token in
            let lowered = token.lowercased().trimmingCharacters(in: nonAlphanumerics)
            return !noiseWords.contains(lowered)
        }

        while tokens.count > 1,
              let last = tokens.last?.lowercased().trimmingCharacters(in: nonAlphanumerics),
              trailingRegionWords.contains(last) {
            tokens.removeLast()
        }

        return tokens.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func isASCIIAlphaNum(_ byte: UInt8) -> Bool {
        (byte >= 97 && byte <= 122) || (byte >= 48 && byte <= 57)
    }

    private static func asciiWordSet(in foldedText: String) -> Set<String> {
        var words = Set<String>()
        let utf8 = foldedText.utf8
        var index = utf8.startIndex
        var wordStart: String.UTF8View.Index?

        while index < utf8.endIndex {
            if isASCIIAlphaNum(utf8[index]) {
                if wordStart == nil {
                    wordStart = index
                }
            } else if let start = wordStart {
                words.insert(String(foldedText[start..<index]))
                wordStart = nil
            }
            index = utf8.index(after: index)
        }
        if let start = wordStart {
            words.insert(String(foldedText[start..<utf8.endIndex]))
        }
        return words
    }

    private static func containsBoundedPhrase(_ foldedText: String, phrase: String) -> Bool {
        let utf8 = foldedText.utf8
        var searchStart = foldedText.startIndex
        while let range = foldedText.range(of: phrase, range: searchStart..<foldedText.endIndex) {
            let lowerOK: Bool
            if range.lowerBound == foldedText.startIndex {
                lowerOK = true
            } else {
                let prevIndex = utf8.index(before: range.lowerBound)
                lowerOK = !isASCIIAlphaNum(utf8[prevIndex])
            }

            let upperOK: Bool
            if range.upperBound == foldedText.endIndex {
                upperOK = true
            } else {
                upperOK = !isASCIIAlphaNum(utf8[range.upperBound])
            }

            if lowerOK && upperOK {
                return true
            }
            searchStart = foldedText.index(after: range.lowerBound)
        }
        return false
    }
}
