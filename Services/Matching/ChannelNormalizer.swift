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

        let (extractedRegion, strippedName) = extractRegion(from: name, categoryFolded: foldedCategory)
        let effectiveRegion = if extractedRegion != .other {
            extractedRegion
        } else if let hintRegion {
            hintRegion
        } else {
            BroadcastRegion.other
        }

        let resolutionTier = detectResolution(in: foldedName)
        let fpsHint = detectFPS(in: foldedName)
        let isRaw = containsWord(foldedName, "raw") || containsWord(foldedName, "direct")
        let isBackup = containsWord(foldedName, "backup") || containsWord(foldedName, "bk")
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
        categoryFolded: String
    ) -> (BroadcastRegion, String) {
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)

        // Try explicit compound tags first ("FR-SP:Canal+ Foot", "US-HD | ESPN") so
        // channels like "USA-ESPN-2" aren't misparsed as prefix "USA" + secondary "ESPN".
        let compoundPattern = #"^\s*[\[\(]?([A-Za-z]{2,14})[\-\s_]([A-Za-z]{2,6})[\]\)]?\s*[:\|\-–—/]+\s*(.+)$"#
        if let regex = try? NSRegularExpression(pattern: compoundPattern),
           let match = regex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)),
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
        let simplePattern = #"^\s*[\[\(]?([A-Za-z]{2,14})[\]\)]?\s*[:\|\-–—/]+\s*(.+)$"#
        if let regex = try? NSRegularExpression(pattern: simplePattern),
           let match = regex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)),
           let prefixRange = Range(match.range(at: 1), in: trimmed),
           let bodyRange = Range(match.range(at: 2), in: trimmed) {
            let prefix = String(trimmed[prefixRange]).lowercased()
            if let matchedRegion = region(forToken: prefix) {
                let remainder = String(trimmed[bodyRange]).trimmingCharacters(in: .whitespacesAndNewlines)
                return (matchedRegion, remainder)
            }
        }

        let words = trimmed
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .lowercased()
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map(String.init)

        if let firstWord = words.first, let matchedRegion = region(forToken: firstWord), words.count > 1 {
            return (matchedRegion, trimmed)
        }

        for rule in regionPrefixRules {
            for token in rule.tokens where containsTokenBoundary(categoryFolded, token: token) {
                return (rule.region, trimmed)
            }
        }

        return (.other, trimmed)
    }

    private static func region(forToken token: String) -> BroadcastRegion? {
        for rule in regionPrefixRules where rule.tokens.contains(token) {
            return rule.region
        }
        return nil
    }

    private static func detectResolution(in foldedName: String) -> ResolutionTier {
        if containsWord(foldedName, "4k") || containsWord(foldedName, "uhd") || containsWord(foldedName, "2160p") {
            return .uhd4K
        }
        if containsWord(foldedName, "fhd") || containsWord(foldedName, "1080p") || containsWord(foldedName, "1080i") {
            return .fhd
        }
        if containsWord(foldedName, "hd") || containsWord(foldedName, "720p") {
            return .hd
        }
        if containsWord(foldedName, "sd") || containsWord(foldedName, "480p") {
            return .sd
        }
        return .unknown
    }

    private static func detectFPS(in foldedName: String) -> Int? {
        if foldedName.contains("60fps") || containsWord(foldedName, "60p") {
            return 60
        }
        if foldedName.contains("50fps") || containsWord(foldedName, "50p") {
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

        if let parenRegex = try? NSRegularExpression(pattern: #"\((4k|uhd|fhd|hd|sd|raw|hevc|vip|backup|60fps|50fps)\)"#, options: .caseInsensitive) {
            working = parenRegex.stringByReplacingMatches(
                in: working,
                range: NSRange(working.startIndex..., in: working),
                withTemplate: " "
            )
        }

        // Convert hyphen separators between words ("USA-ESPN-2", "Bein-Sports-1FR") to spaces while keeping "+"
        let normalizedHyphens = working.replacing("-", with: " ")
        var tokens = normalizedHyphens.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        tokens = tokens.filter { token in
            let lowered = token.lowercased().trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
            return !noiseWords.contains(lowered)
        }

        while tokens.count > 1,
              let last = tokens.last?.lowercased().trimmingCharacters(in: CharacterSet.alphanumerics.inverted),
              trailingRegionWords.contains(last) {
            tokens.removeLast()
        }

        return tokens.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func containsWord(_ text: String, _ word: String) -> Bool {
        containsTokenBoundary(text, token: word)
    }

    private static func containsTokenBoundary(_ text: String, token: String) -> Bool {
        let escaped = NSRegularExpression.escapedPattern(for: token)
        let pattern = "(?<![a-z0-9])\(escaped)(?![a-z0-9])"
        return text.range(of: pattern, options: .regularExpression) != nil
    }
}
