import Foundation

enum PPVChannelClassifier {
    private static let nameKeywords: [String] = [
        "ppv", "p.p.v", "pay per view", "ufc", "boxing", "fight night",
        "bellator", "pfl", "bkfc", "wwe", "aew", "live event",
        "canal+ live", "canal+live", "bein max", "bein sports max",
        "sky sports+", "espn+", "peacock live", "dazn betclic", "dazn event",
        "red button"
    ]

    private static let placeholderTokens: [String] = [
        "no event", "no signal", "offline", "off air", "empty",
        "coming soon", "no game", "no broadcast", "---", "###"
    ]

    private static let strongEventKeywords: [String] = [
        "ufc", "boxing", "fight", "grand prix", "f1", "formula 1", "motogp",
        "wwe", "aew", "main card", "prelims", "bellator", "pfl", "bkfc",
        "championship", "playoff", "final"
    ]

    private static let slotPrefixPattern = #"^(?:ppv|p\.?p\.?v\.?|ufc(?:\s+ppv)?|espn\s*\+|peacock(?:\s+(?:live|event))?|nfl|nba|nhl|mlb|mls|dazn(?:\s+(?:event|betclic(?:\s+elite)?))?|canal\s*\+?\s*live|bein(?:\s+sports?)?\s*max|sky\s*sports?\s*\+|red\s*button|live\s*event|event)\s*(?:ch(?:annel)?\s*)?#?\d{0,3}(?:\s*[:\|\-–—/]+|\s*$)\s*"#

    private static let prefixStripPattern = #"^\s*[\[\(]?([A-Za-z]{2,14})(?:[\-\s_]([A-Za-z]{2,6}))?[\]\)]?\s*[:\|\-–—/]+\s*"#

    private static let timestampStripPattern = #"^\s*(?:\d{1,2}:\d{2}(?:\s*(?:AM|PM))?(?:\s*(?:UK|GMT|UTC|ET|EST|EDT|PT|CT|CET))?|\d{1,2}[Hh]\d{2})\s*[:\|\-–—/]*\s*"#

    private static let prefixStripRegex = try! NSRegularExpression(pattern: prefixStripPattern)
    private static let slotPrefixRegex = try! NSRegularExpression(pattern: slotPrefixPattern, options: [.caseInsensitive])
    private static let timestampStripRegex = try! NSRegularExpression(pattern: timestampStripPattern, options: [.caseInsensitive])
    private static let nonAlphanumerics = CharacterSet.alphanumerics.inverted
    private static let titleTrimSet = CharacterSet(charactersIn: ":|-–—/• ")

    private static let qualityOrTrailingTokens: Set<String> = [
        "4k", "uhd", "2160p", "fhd", "1080p", "1080i", "hd", "720p", "sd", "480p",
        "raw", "hevc", "h265", "h264", "60fps", "50fps", "fps", "vip", "backup", "bk",
        "direct", "hq", "v1", "v2", "v3", "v4", "us", "usa", "uk", "gb", "ca", "can",
        "qc", "fr", "es", "esp", "pt", "de", "ger"
    ]

    static func isPPVOrEventChannel(name: String, categoryName: String) -> Bool {
        if SportsCategoryDetector.isAdultCategory(name) || SportsCategoryDetector.isAdultCategory(categoryName) {
            return false
        }

        let foldedName = fold(name)
        if foldedName.contains("box office") {
            let sportsBoxOfficeHints = ["sky", "tnt", "bt", "ppv", "fight", "boxing", "ufc", "sport"]
            guard sportsBoxOfficeHints.contains(where: { foldedName.contains($0) }) else {
                return false
            }
        }

        if SportsCategoryDetector.isPPVOrEventCategory(categoryName) {
            return true
        }

        if nameKeywords.contains(where: { foldedName.contains($0) }) {
            return true
        }

        return MatchupTextParser.containsMatchupSeparator(name)
    }

    static func isPlaceholderOrOffline(name: String) -> Bool {
        let folded = fold(name)
        if placeholderTokens.contains(where: { folded.contains($0) }) {
            return true
        }

        let stripped = stripSlotAndNoise(from: name)
        let lettersOnly = stripped.filter(\.isLetter)
        return lettersOnly.count < 4
    }

    static func extractEventInfo(from rawName: String, categoryName: String) -> ExtractedPPVEvent? {
        let foldedRaw = fold(rawName)
        guard !placeholderTokens.contains(where: { foldedRaw.contains($0) }) else {
            return nil
        }

        let (cleanedTitle, slotHint) = extractCleanTitleAndSlotHint(from: rawName)
        guard cleanedTitle.count(where: \.isLetter) >= 4,
              cleanedTitle.count >= 5 else {
            return nil
        }

        let foldedCleaned = fold(cleanedTitle)
        let isMatchup = MatchupTextParser.containsMatchupSeparator(cleanedTitle)
        let hasEventKeyword = strongEventKeywords.contains(where: { foldedCleaned.contains($0) })
        guard isMatchup || hasEventKeyword else { return nil }

        let (sportType, competition) = inferSportAndCompetition(
            hintContext: "\(slotHint) \(cleanedTitle) \(categoryName)"
        )
        let canonicalKey = buildCanonicalKey(for: cleanedTitle)
        guard !canonicalKey.isEmpty else { return nil }

        return ExtractedPPVEvent(
            title: cleanedTitle,
            sportType: sportType,
            competition: competition,
            canonicalKey: canonicalKey
        )
    }

    static func groupLabel(for categoryName: String, channelName: String) -> String {
        let combined = fold("\(categoryName) \(channelName)")
        if combined.contains("ppv") || combined.contains("p.p.v") || combined.contains("ufc") ||
            combined.contains("boxing") || combined.contains("fight") || combined.contains("wwe") ||
            combined.contains("aew") || combined.contains("bellator") || combined.contains("pfl") {
            return "PPV & Combat"
        }
        if combined.contains("espn+") || combined.contains("peacock") {
            return "ESPN+ & Streaming Events"
        }
        if combined.contains("league pass") || combined.contains("sunday ticket") ||
            combined.contains("center ice") || combined.contains("extra innings") ||
            combined.contains("season pass") {
            return "League Passes"
        }
        if combined.contains("canal+ live") || combined.contains("canal+live") ||
            combined.contains("bein max") || combined.contains("bein sports max") ||
            combined.contains("betclic") || combined.contains("red button") ||
            combined.contains("sky sports+") {
            return "Overflow Event Channels"
        }
        let trimmed = categoryName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Other Events" : trimmed
    }

    private static func stripSlotAndNoise(from rawName: String) -> String {
        let (title, _) = extractCleanTitleAndSlotHint(from: rawName)
        return title
    }

    private static func extractCleanTitleAndSlotHint(from rawName: String) -> (title: String, slotHint: String) {
        var working = rawName
            .replacing("[", with: " ")
            .replacing("]", with: " ")
            .replacing("_", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        if let prefixMatch = prefixStripRegex.firstMatch(
            in: working,
            range: NSRange(working.startIndex..., in: working)
        ), let prefixRange = Range(prefixMatch.range, in: working) {
            working = String(working[prefixRange.upperBound...])
        }

        var slotHints: [String] = []
        for _ in 0 ..< 2 {
            if let match = slotPrefixRegex.firstMatch(
                in: working,
                range: NSRange(working.startIndex..., in: working)
            ), let matchRange = Range(match.range, in: working) {
                let matchedText = String(working[matchRange])
                slotHints.append(matchedText)
                working = String(working[matchRange.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
            } else {
                break
            }
        }

        if let match = timestampStripRegex.firstMatch(
            in: working,
            range: NSRange(working.startIndex..., in: working)
        ), let matchRange = Range(match.range, in: working) {
            working = String(working[matchRange.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
        }

        var tokens = working
            .split(whereSeparator: \.isWhitespace)
            .map(String.init)
            .filter { token in
                let cleaned = token.lowercased().trimmingCharacters(in: nonAlphanumerics)
                return !qualityOrTrailingTokens.contains(cleaned)
            }

        while let last = tokens.last,
              last.allSatisfy(\.isNumber) && tokens.count <= 2 && slotHints.isEmpty == false {
            tokens.removeLast()
        }

        let result = tokens
            .joined(separator: " ")
            .trimmingCharacters(in: titleTrimSet)
        return (result, slotHints.joined(separator: " "))
    }

    private static func inferSportAndCompetition(hintContext: String) -> (sportType: String, competition: String) {
        let folded = fold(hintContext)
        if folded.contains("ufc") {
            return ("MMA", "UFC")
        }
        if folded.contains("bellator") || folded.contains("pfl") || folded.contains("mma") {
            return ("MMA", "MMA")
        }
        if folded.contains("boxing") || folded.contains("bkfc") || folded.contains("heavyweight") ||
            folded.contains("fury") || folded.contains("usyk") {
            return ("Boxing", "Boxing")
        }
        if folded.contains("wwe") || folded.contains("aew") {
            return ("Wrestling", folded.contains("wwe") ? "WWE" : "AEW")
        }
        if folded.contains("f1") || folded.contains("formula 1") || folded.contains("grand prix") {
            return ("Formula 1", "Formula 1")
        }
        if folded.contains("motogp") {
            return ("Motorsport", "MotoGP")
        }
        if folded.contains("nfl") || folded.contains("sunday ticket") {
            return ("American Football", "NFL")
        }
        if folded.contains("nba") || folded.contains("league pass") {
            return ("Basketball", "NBA")
        }
        if folded.contains("nhl") || folded.contains("center ice") {
            return ("Ice Hockey", "NHL")
        }
        if folded.contains("mlb") || folded.contains("extra innings") {
            return ("Baseball", "MLB")
        }
        if folded.contains("mls") {
            return ("Football", "MLS")
        }
        return ("PPV", "Live PPV")
    }

    private static func buildCanonicalKey(for cleanedTitle: String) -> String {
        if let matchupKey = MatchupTextParser.canonicalMatchupKey(for: cleanedTitle) {
            return matchupKey
        }
        let skipWords: Set<String> = ["live", "ppv", "main", "event"]
        let foldedTitle = fold(cleanedTitle)
        let parts = foldedTitle.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        let tokens = parts.map(String.init).filter { token in
            token.count >= 2 && !skipWords.contains(token)
        }
        return tokens.prefix(5).joined(separator: "-")
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .lowercased()
    }
}
