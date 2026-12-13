import Foundation

enum MatchupTextParser {
    private static let explicitSeparators = [" vs. ", " vs ", " v ", " @ ", " x ", " / "]

    private static let stopWords: Set<String> = [
        "fc", "cf", "sc", "ac", "afc", "rc", "cd", "ud", "sd",
        "club", "team", "sport", "sports", "city", "united", "real"
    ]

    private static let teamAliasMap: [String: [String]] = [
        "manchester united": ["manchester united", "man united", "man utd", "man u"],
        "manchester city": ["manchester city", "man city"],
        "tottenham hotspur": ["tottenham hotspur", "tottenham", "spurs"],
        "arsenal": ["arsenal"],
        "chelsea": ["chelsea"],
        "liverpool": ["liverpool"],
        "paris saint germain": ["paris saint germain", "paris sg", "psg"],
        "olympique marseille": ["olympique marseille", "marseille", "om"],
        "olympique lyon": ["olympique lyon", "lyon", "ol"],
        "bayern munich": ["bayern munich", "bayern munchen", "fc bayern", "bayern"],
        "borussia dortmund": ["borussia dortmund", "dortmund", "bvb"],
        "atletico madrid": ["atletico madrid", "atletico", "atleti"],
        "barcelona": ["barcelona", "barca", "fc barcelona"],
        "real madrid": ["real madrid", "r madrid"],
        "benfica": ["benfica", "sl benfica"],
        "fc porto": ["fc porto", "porto"],
        "sporting cp": ["sporting cp", "sporting lisbon", "sporting"],
        "juventus": ["juventus", "juve"],
        "ac milan": ["ac milan", "milan"],
        "inter milan": ["inter milan", "inter", "internazionale"],
        "napoli": ["napoli", "ssc napoli"],
        "los angeles lakers": ["los angeles lakers", "la lakers", "lakers"],
        "boston celtics": ["boston celtics", "celtics"],
        "new york knicks": ["new york knicks", "ny knicks", "knicks"],
        "golden state warriors": ["golden state warriors", "warriors", "gsw"],
        "kansas city chiefs": ["kansas city chiefs", "chiefs"],
        "buffalo bills": ["buffalo bills", "bills"],
        "philadelphia eagles": ["philadelphia eagles", "eagles"],
        "dallas cowboys": ["dallas cowboys", "cowboys"],
        "toronto maple leafs": ["toronto maple leafs", "maple leafs", "leafs"],
        "montreal canadiens": ["montreal canadiens", "canadiens", "habs"],
        "new york yankees": ["new york yankees", "yankees", "nyy"],
        "los angeles dodgers": ["los angeles dodgers", "dodgers", "lad"]
    ]

    struct EventTitleQuery: Sendable {
        private enum Mode: Sendable {
            case empty
            case matchup(sideANeedles: [String], sideBNeedles: [String])
            case significantTokens([String])
        }

        private let mode: Mode

        init(eventTitle: String) {
            let foldedTitle = MatchupTextParser.normalizeText(eventTitle)
            guard !foldedTitle.isEmpty else {
                self.mode = .empty
                return
            }

            if let (sideA, sideB) = MatchupTextParser.splitMatchup(foldedTitle) {
                self.mode = .matchup(
                    sideANeedles: Self.buildSideNeedles(for: sideA),
                    sideBNeedles: Self.buildSideNeedles(for: sideB)
                )
                return
            }

            let significant = foldedTitle
                .split(separator: " ")
                .map(String.init)
                .filter { $0.count >= 4 && !MatchupTextParser.stopWords.contains($0) }
            if significant.count >= 2 {
                self.mode = .significantTokens(significant)
            } else {
                self.mode = .empty
            }
        }

        func matches(normalizedChannelText: String) -> Bool {
            guard !normalizedChannelText.isEmpty else { return false }
            switch mode {
            case .empty:
                return false
            case .matchup(let sideANeedles, let sideBNeedles):
                return sideANeedles.contains(where: { normalizedChannelText.contains($0) }) &&
                    sideBNeedles.contains(where: { normalizedChannelText.contains($0) })
            case .significantTokens(let tokens):
                return tokens.count(where: { normalizedChannelText.contains($0) }) >= 2
            }
        }

        func hasConflictingMatchup(
            epgTitle: String,
            normalizedEPGTitle: String? = nil,
            epgHasMatchupSeparator: Bool? = nil
        ) -> Bool {
            let hasSeparator = epgHasMatchupSeparator
                ?? (MatchupTextParser.splitMatchup(MatchupTextParser.normalizeRawSpacing(epgTitle)) != nil)
            guard hasSeparator else { return false }
            let resolvedNormalized = normalizedEPGTitle ?? MatchupTextParser.normalizeText(epgTitle)
            return !matches(normalizedChannelText: resolvedNormalized)
        }

        private static func buildSideNeedles(for side: String) -> [String] {
            var needles: [String] = []
            var seen = Set<String>()
            func appendUnique(_ needle: String) {
                guard !needle.isEmpty, seen.insert(needle).inserted else { return }
                needles.append(needle)
            }

            appendUnique(side)
            for (canonical, aliases) in MatchupTextParser.teamAliasMap {
                if side == canonical || aliases.contains(side) || aliases.contains(where: { side.hasSuffix(" \($0)") }) {
                    for alias in aliases {
                        appendUnique(alias)
                    }
                }
            }
            let tokens = side
                .split(separator: " ")
                .map(String.init)
                .filter { $0.count >= 4 && !MatchupTextParser.stopWords.contains($0) }
            if let strongest = tokens.max(by: { $0.count < $1.count }) {
                appendUnique(strongest)
            }
            return needles
        }
    }

    static func matchesEventTitle(_ eventTitle: String, againstChannelName channelName: String) -> Bool {
        let query = EventTitleQuery(eventTitle: eventTitle)
        return query.matches(normalizedChannelText: normalizeText(channelName))
    }

    static func containsMatchupSeparator(_ text: String) -> Bool {
        if let (_, _) = splitMatchup(normalizeRawSpacing(text)) {
            return true
        }
        return false
    }

    static func canonicalMatchupKey(for title: String) -> String? {
        guard let (leftRaw, rightRaw) = splitMatchup(normalizeRawSpacing(title)) else {
            return nil
        }
        let leftKey = canonicalSideKey(normalizeText(leftRaw))
        let rightKey = canonicalSideKey(normalizeText(rightRaw))
        guard !leftKey.isEmpty, !rightKey.isEmpty else { return nil }
        return [leftKey, rightKey].sorted().joined(separator: "_")
    }

    static func hasConflictingMatchup(eventTitle: String, epgTitle: String) -> Bool {
        guard splitMatchup(normalizeRawSpacing(epgTitle)) != nil else {
            return false
        }
        return !matchesEventTitle(eventTitle, againstChannelName: epgTitle)
    }

    private static func normalizeRawSpacing(_ input: String) -> String {
        input
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .lowercased()
    }

    private static func splitMatchup(_ text: String) -> (String, String)? {
        for separator in explicitSeparators {
            if let range = text.range(of: separator) {
                let left = String(text[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
                let right = String(text[range.upperBound...]).trimmingCharacters(in: .whitespaces)
                if hasSignificantSide(left) && hasSignificantSide(right) {
                    return (left, right)
                }
            }
        }

        if let range = text.range(of: " - ") {
            let left = String(text[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
            let right = String(text[range.upperBound...]).trimmingCharacters(in: .whitespaces)
            if hasSignificantSide(left), hasSignificantSide(right),
               letterCount(left) >= 3, letterCount(right) >= 3 {
                return (left, right)
            }
        }

        return nil
    }

    private static func hasSignificantSide(_ side: String) -> Bool {
        !side.isEmpty && letterCount(side) >= 2
    }

    private static func letterCount(_ value: String) -> Int {
        value.count(where: \.isLetter)
    }

    private static func canonicalSideKey(_ side: String) -> String {
        for (canonical, aliases) in teamAliasMap {
            if side == canonical || aliases.contains(where: { side.hasSuffix($0) || side == $0 }) {
                return canonical.replacing(" ", with: "-")
            }
        }
        let tokens = side
            .split(separator: " ")
            .map(String.init)
            .filter { $0.count >= 3 && !stopWords.contains($0) }
        return tokens.suffix(2).joined(separator: "-")
    }

    private static func sideMatches(_ side: String, in channelText: String) -> Bool {
        if channelText.contains(side) {
            return true
        }

        for (canonical, aliases) in teamAliasMap {
            if side == canonical || aliases.contains(side) || aliases.contains(where: { side.hasSuffix(" \($0)") }) {
                if aliases.contains(where: { channelText.contains($0) }) {
                    return true
                }
            }
        }

        let tokens = side
            .split(separator: " ")
            .map(String.init)
            .filter { $0.count >= 4 && !stopWords.contains($0) }

        if let strongest = tokens.max(by: { $0.count < $1.count }) {
            return channelText.contains(strongest)
        }
        return false
    }

    static func normalizeText(_ input: String) -> String {
        let folded = input
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .lowercased()

        let cleaned = folded.map { char -> Character in
            if char.isLetter || char.isNumber || char == "@" {
                return char
            }
            return " "
        }

        return String(cleaned)
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
    }
}
