import Foundation

enum SportsCategoryDetector {
    private static let sportsKeywords: [String] = [
        "sport", "deporte", "desporto", "soccer", "football", "futebol", "futbol",
        "nfl", "nba", "nhl", "mlb", "mls", "ncaa", "epl", "premier league",
        "la liga", "laliga", "ligue 1", "bundesliga", "serie a", "champions",
        "ppv", "p.p.v", "pay per view", "ufc", "mma", "boxing", "fight", "bellator", "pfl", "bkfc",
        "wwe", "aew", "f1", "formula", "motorsport", "motogp",
        "tennis", "golf", "rugby", "cricket", "olympic",
        "espn", "dazn", "sky sport", "bein", "tsn", "sportsnet", "rds", "tva",
        "canal+", "canal +", "movistar", "sport tv", "sporttv", "eleven", "tnt sport",
        "peacock", "fubo", "magentasport", "euro sport", "eurosport", "premier sports",
        "event", "events", "league pass", "sunday ticket", "center ice", "extra innings",
        "season pass", "red button", "betclic"
    ]

    private static let ppvOrEventKeywords: [String] = [
        "ppv", "p.p.v", "pay per view", "event", "events", "live game",
        "ufc", "mma", "boxing", "fight", "bellator", "pfl", "bkfc", "wwe", "aew",
        "espn+", "peacock", "league pass", "sunday ticket", "center ice",
        "extra innings", "season pass", "red button", "betclic",
        "canal+ live", "canal+live", "bein max", "bein sports max", "sky sports+"
    ]

    private static let targetCountryTokens: Set<String> = [
        "us", "usa", "uk", "gb", "ca", "canada", "fr", "france", "french",
        "es", "esp", "spain", "espana", "pt", "portugal", "portuguese",
        "de", "deu", "ger", "germany", "deutschland", "dach"
    ]

    private static let targetCountryPhrases: [String] = [
        "united states", "united kingdom", "great britain"
    ]

    private static let adultKeywords: [String] = [
        "adult", "xxx", "porn", "erotic", "erotique",
        "18+", "+18", "nsfw", "x-rated", "erwachsene"
    ]

    private static let nonLiveOrEntertainmentExclusions: [String] = [
        "vod", "movie", "movies", "series", "film", "films", "cine", "cinema",
        "kids", "cartoon", "music", "radio", "adult", "xxx", "24/7",
        "documentary", "religion", "shopping"
    ]

    private static func asciiFastFold(_ value: String) -> String {
        if value.utf8.allSatisfy({ $0 < 128 }) {
            return value.lowercased()
        }
        return value
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .lowercased()
    }

    static func isAdultCategory(_ name: String) -> Bool {
        let folded = asciiFastFold(name)
        return adultKeywords.contains(where: { folded.contains($0) })
    }

    static func isPPVOrEventCategory(_ categoryName: String) -> Bool {
        guard !isAdultCategory(categoryName) else { return false }
        let folded = asciiFastFold(categoryName)

        if folded.contains("box office") {
            let sportsBoxOfficeHints = ["sky", "tnt", "bt", "ppv", "fight", "boxing", "ufc", "sport"]
            guard sportsBoxOfficeHints.contains(where: { folded.contains($0) }) else {
                return false
            }
            return true
        }

        return ppvOrEventKeywords.contains(where: { folded.contains($0) })
    }

    static func isSportsOrTargetBroadcastCategory(_ categoryName: String) -> Bool {
        if isAdultCategory(categoryName) {
            return false
        }

        let folded = asciiFastFold(categoryName)

        if sportsKeywords.contains(where: { folded.contains($0) }) {
            return true
        }

        if nonLiveOrEntertainmentExclusions.contains(where: { folded.contains($0) }) {
            return false
        }

        if targetCountryPhrases.contains(where: { folded.contains($0) }) {
            return true
        }

        let words = folded
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map(String.init)

        return words.contains(where: { targetCountryTokens.contains($0) })
    }

    static func isRadioCategory(_ categoryName: String) -> Bool {
        if isAdultCategory(categoryName) {
            return false
        }

        let folded = categoryName
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .lowercased()
        let words = folded
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map(String.init)

        if words.contains("radio") || words.contains("audio") {
            return true
        }
        if words.contains("fm") {
            let hasContext = words.contains(where: { targetCountryTokens.contains($0) }) ||
                sportsKeywords.contains(where: { folded.contains($0) })
            return hasContext
        }
        return false
    }

    static func isAudioStreamURL(_ urlString: String) -> Bool {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let url = URL(string: trimmed) else {
            return false
        }
        let ext = url.pathExtension.lowercased()
        return ["mp3", "aac", "ogg", "opus", "flac", "m4a", "pls"].contains(ext)
    }
}
