import Foundation

final class XMLTVParserDelegate: NSObject, XMLParserDelegate {
    private let serverID: UUID
    private let shouldFilterByChannelID: Bool
    private let hasChannelTargets: Bool
    private var effectiveAllowedChannelIDs: Set<String>
    private let targetsByExactEPGID: [String: [XMLTVChannelTarget]]
    private let targetsByAliasEPGID: [String: [XMLTVChannelTarget]]
    private let targetsByCanonicalID: [String: [XMLTVChannelTarget]]
    private let targetsByToken: [String: [XMLTVChannelTarget]]
    private let targetProfilesByID: [String: FuzzyChannelMatcher.TokenProfile]
    private let windowStart: Date
    private let windowEnd: Date
    private let offsetSeconds: TimeInterval

    private let zonedFormatter: DateFormatter
    private let compactZonedFormatter: DateFormatter
    private let utcFallbackFormatter: DateFormatter

    private(set) var programs: [EPGProgramSnapshot] = []
    private var seenIDs = Set<String>()
    private var bestMatchByTargetID: [String: (epgID: String, priority: Int)] = [:]
    private var channelIDsWithPrograms = Set<String>()

    var matchedEPGIDByChannelID: [String: String] {
        var resolved: [String: String] = [:]
        for (channelID, match) in bestMatchByTargetID where channelIDsWithPrograms.contains(match.epgID) {
            resolved[channelID] = match.epgID
        }
        return resolved
    }

    private var activeChannelDefRawID: String?
    private var activeChannelDisplayNames: [String] = []

    private var activeChannelEPGID: String?
    private var activeStartAt: Date?
    private var activeEndAt: Date?
    private var currentTitle = ""
    private var currentSubtitle = ""
    private var currentDescription = ""
    private var capturingElement: String?
    private var currentBuffer = ""

    init(
        serverID: UUID,
        allowedChannelIDs: Set<String>,
        channelTargets: [XMLTVChannelTarget] = [],
        windowStart: Date,
        windowEnd: Date,
        offsetMinutes: Int
    ) {
        self.serverID = serverID
        self.shouldFilterByChannelID = !allowedChannelIDs.isEmpty || !channelTargets.isEmpty
        self.hasChannelTargets = !channelTargets.isEmpty

        var effectiveAllowed = Set(
            allowedChannelIDs
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
                .filter { !$0.isEmpty }
        )
        var exactMap: [String: [XMLTVChannelTarget]] = [:]
        var aliasMap: [String: [XMLTVChannelTarget]] = [:]
        var canonMap: [String: [XMLTVChannelTarget]] = [:]
        var tokenMap: [String: [XMLTVChannelTarget]] = [:]
        var profileMap: [String: FuzzyChannelMatcher.TokenProfile] = [:]

        for target in channelTargets {
            let exact = HeyWhatsOnClient.stripProviderPrefix(from: target.strippedEPGID)
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            if !exact.isEmpty {
                effectiveAllowed.insert(exact)
                exactMap[exact, default: []].append(target)
            }

            if let rawAlias = target.aliasXMLTVID {
                let alias = HeyWhatsOnClient.stripProviderPrefix(from: rawAlias)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .lowercased()
                if !alias.isEmpty {
                    effectiveAllowed.insert(alias)
                    aliasMap[alias, default: []].append(target)
                }
            }

            if let canon = target.canonicalNetworkID, !canon.isEmpty {
                canonMap[canon, default: []].append(target)
            }

            if let profile = FuzzyChannelMatcher.TokenProfile(rawName: target.normalizedName) {
                profileMap[target.channelID] = profile
                for token in profile.indexableTokens {
                    tokenMap[token, default: []].append(target)
                }
            }
        }

        self.effectiveAllowedChannelIDs = effectiveAllowed
        self.targetsByExactEPGID = exactMap
        self.targetsByAliasEPGID = aliasMap
        self.targetsByCanonicalID = canonMap
        self.targetsByToken = tokenMap
        self.targetProfilesByID = profileMap
        self.windowStart = windowStart
        self.windowEnd = windowEnd
        self.offsetSeconds = TimeInterval(offsetMinutes * 60)

        let posix = Locale(identifier: "en_US_POSIX")
        let zoned = DateFormatter()
        zoned.locale = posix
        zoned.dateFormat = "yyyyMMddHHmmss Z"
        self.zonedFormatter = zoned

        let compact = DateFormatter()
        compact.locale = posix
        compact.dateFormat = "yyyyMMddHHmmssZ"
        self.compactZonedFormatter = compact

        let fallback = DateFormatter()
        fallback.locale = posix
        fallback.timeZone = .gmt
        fallback.dateFormat = "yyyyMMddHHmmss"
        self.utcFallbackFormatter = fallback
    }

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        if elementName == "channel" {
            resetChannelDefinitionState()
            guard hasChannelTargets else { return }
            if let rawID = attributeDict["id"]?.trimmingCharacters(in: .whitespacesAndNewlines), !rawID.isEmpty {
                activeChannelDefRawID = rawID
            }
        } else if activeChannelDefRawID != nil, elementName == "display-name" {
            capturingElement = "display-name"
            currentBuffer = ""
        } else if elementName == "programme" {
            resetProgrammeState()
            guard let rawChannel = attributeDict["channel"],
                  let rawStart = attributeDict["start"],
                  let rawStop = attributeDict["stop"] else {
                return
            }

            let strippedID = HeyWhatsOnClient.stripProviderPrefix(from: rawChannel)
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            guard !strippedID.isEmpty else { return }

            if let exactTargets = targetsByExactEPGID[strippedID] {
                for target in exactTargets {
                    recordMatch(targetID: target.channelID, epgID: strippedID, priority: 1000)
                }
            }
            if let aliasTargets = targetsByAliasEPGID[strippedID] {
                for target in aliasTargets {
                    recordMatch(targetID: target.channelID, epgID: strippedID, priority: 900)
                }
            }

            if shouldFilterByChannelID && !effectiveAllowedChannelIDs.contains(strippedID) {
                return
            }

            guard let startAt = parseXMLTVDate(rawStart),
                  let endAt = parseXMLTVDate(rawStop),
                  endAt > startAt,
                  endAt > windowStart,
                  startAt < windowEnd else {
                return
            }

            activeChannelEPGID = strippedID
            activeStartAt = startAt
            activeEndAt = endAt
        } else if activeChannelEPGID != nil,
                  elementName == "title" || elementName == "sub-title" || elementName == "desc" {
            capturingElement = elementName
            currentBuffer = ""
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard capturingElement != nil else { return }
        currentBuffer.append(string)
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        if elementName == capturingElement {
            let trimmed = currentBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
            switch elementName {
            case "display-name":
                if !trimmed.isEmpty {
                    activeChannelDisplayNames.append(trimmed)
                }
            case "title":
                if currentTitle.isEmpty { currentTitle = trimmed }
            case "sub-title":
                if currentSubtitle.isEmpty { currentSubtitle = trimmed }
            case "desc":
                if currentDescription.isEmpty { currentDescription = trimmed }
            default:
                break
            }
            capturingElement = nil
            currentBuffer = ""
        } else if elementName == "channel" {
            if hasChannelTargets, let rawID = activeChannelDefRawID {
                matchChannelDefinition(rawID: rawID, displayNames: activeChannelDisplayNames)
            }
            resetChannelDefinitionState()
        } else if elementName == "programme" {
            if let channelEPGID = activeChannelEPGID,
               let startAt = activeStartAt,
               let endAt = activeEndAt,
               !currentTitle.isEmpty {
                let programID = "\(serverID.uuidString):\(channelEPGID):\(Int(startAt.timeIntervalSince1970))"
                if seenIDs.insert(programID).inserted {
                    channelIDsWithPrograms.insert(channelEPGID)
                    programs.append(
                        EPGProgramSnapshot(
                            id: programID,
                            serverID: serverID,
                            channelEPGID: channelEPGID,
                            title: currentTitle,
                            subtitle: currentSubtitle.isEmpty ? nil : currentSubtitle,
                            descriptionText: currentDescription.isEmpty ? nil : currentDescription,
                            startAt: startAt,
                            endAt: endAt
                        )
                    )
                }
            }
            resetProgrammeState()
        }
    }

    private func resetChannelDefinitionState() {
        activeChannelDefRawID = nil
        activeChannelDisplayNames.removeAll(keepingCapacity: true)
        if capturingElement == "display-name" {
            capturingElement = nil
            currentBuffer = ""
        }
    }

    private func resetProgrammeState() {
        activeChannelEPGID = nil
        activeStartAt = nil
        activeEndAt = nil
        currentTitle = ""
        currentSubtitle = ""
        currentDescription = ""
        capturingElement = nil
        currentBuffer = ""
    }

    private func recordMatch(targetID: String, epgID: String, priority: Int) {
        if let existing = bestMatchByTargetID[targetID], existing.priority >= priority {
            return
        }
        bestMatchByTargetID[targetID] = (epgID: epgID, priority: priority)
        effectiveAllowedChannelIDs.insert(epgID)
    }

    private func matchChannelDefinition(rawID: String, displayNames: [String]) {
        guard hasChannelTargets else { return }
        let strippedID = HeyWhatsOnClient.stripProviderPrefix(from: rawID)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        guard !strippedID.isEmpty else { return }

        if let exactTargets = targetsByExactEPGID[strippedID] {
            for target in exactTargets {
                recordMatch(targetID: target.channelID, epgID: strippedID, priority: 1000)
            }
        }
        if let aliasTargets = targetsByAliasEPGID[strippedID] {
            for target in aliasTargets {
                recordMatch(targetID: target.channelID, epgID: strippedID, priority: 900)
            }
        }

        guard !displayNames.isEmpty,
              !targetsByCanonicalID.isEmpty || !targetsByToken.isEmpty else {
            return
        }
        let xmlRegion = Self.inferRegion(fromXMLTVChannelID: rawID)

        for displayName in displayNames {
            let normalized = ChannelNormalizer.normalize(
                name: displayName,
                categoryName: "",
                hintRegion: xmlRegion
            )
            let effectiveXMLRegion = normalized.region != .other ? normalized.region : xmlRegion

            if let canon = normalized.canonicalNetworkID,
               let canonTargets = targetsByCanonicalID[canon] {
                for target in canonTargets {
                    let compatible = target.region == .other || effectiveXMLRegion == .other || target.region == effectiveXMLRegion
                    guard compatible else { continue }
                    let priority = (target.region != .other && target.region == effectiveXMLRegion) ? 800 : 700
                    recordMatch(targetID: target.channelID, epgID: strippedID, priority: priority)
                }
            }

            guard let displayProfile = FuzzyChannelMatcher.TokenProfile(rawName: normalized.cleanedName),
                  !displayProfile.indexableTokens.isEmpty else {
                continue
            }

            var seenTargets = Set<String>()
            var candidates: [XMLTVChannelTarget] = []
            for token in displayProfile.indexableTokens {
                for target in targetsByToken[token] ?? [] where seenTargets.insert(target.channelID).inserted {
                    candidates.append(target)
                }
            }

            for target in candidates {
                if let existing = bestMatchByTargetID[target.channelID], existing.priority >= 700 {
                    continue
                }
                guard let targetProfile = targetProfilesByID[target.channelID] else { continue }
                let comparisonTargetRegion = effectiveXMLRegion == .other ? target.region : effectiveXMLRegion
                guard let fuzzyScore = FuzzyChannelMatcher.score(
                    channel: targetProfile,
                    channelRegion: target.region,
                    against: displayProfile,
                    targetRegion: comparisonTargetRegion
                ) else {
                    continue
                }
                let priority = (effectiveXMLRegion == .other && target.region != .other)
                    ? max(fuzzyScore - 10, 38)
                    : fuzzyScore
                recordMatch(targetID: target.channelID, epgID: strippedID, priority: priority)
            }
        }
    }

    private static func inferRegion(fromXMLTVChannelID rawID: String) -> BroadcastRegion {
        if let colonIndex = rawID.firstIndex(of: ":") {
            let prefix = String(rawID[..<colonIndex])
            let prefixRegion = BroadcastRegion(countryCode: prefix)
            if prefixRegion != .other {
                return prefixRegion
            }
        }
        let stripped = HeyWhatsOnClient.stripProviderPrefix(from: rawID)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if let dotIndex = stripped.lastIndex(of: ".") {
            let suffix = String(stripped[stripped.index(after: dotIndex)...])
            return BroadcastRegion(countryCode: suffix)
        }
        return .other
    }

    private func parseXMLTVDate(_ raw: String) -> Date? {
        if let fastDate = Self.parseASCIIXMLTVDate(raw) {
            return offsetSeconds == 0 ? fastDate : fastDate.addingTimeInterval(offsetSeconds)
        }

        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let parsed: Date?
        if let exactZoned = zonedFormatter.date(from: trimmed) {
            parsed = exactZoned
        } else if let compact = compactZonedFormatter.date(from: trimmed) {
            parsed = compact
        } else {
            let digitsOnly = String(trimmed.prefix(14))
            parsed = utcFallbackFormatter.date(from: digitsOnly)
        }

        guard let parsed else { return nil }
        return offsetSeconds == 0 ? parsed : parsed.addingTimeInterval(offsetSeconds)
    }

    static func parseASCIIXMLTVDate(_ raw: String) -> Date? {
        let utf8 = raw.utf8
        var start = utf8.startIndex
        var end = utf8.endIndex
        while start < end && isASCIIWhitespace(utf8[start]) {
            start = utf8.index(after: start)
        }
        while end > start {
            let prev = utf8.index(before: end)
            if isASCIIWhitespace(utf8[prev]) {
                end = prev
            } else {
                break
            }
        }

        var cursor = start
        guard let year = parseASCIIDigits(utf8, cursor: &cursor, end: end, count: 4),
              let month = parseASCIIDigits(utf8, cursor: &cursor, end: end, count: 2),
              let day = parseASCIIDigits(utf8, cursor: &cursor, end: end, count: 2),
              let hour = parseASCIIDigits(utf8, cursor: &cursor, end: end, count: 2),
              let minute = parseASCIIDigits(utf8, cursor: &cursor, end: end, count: 2),
              let second = parseASCIIDigits(utf8, cursor: &cursor, end: end, count: 2) else {
            return nil
        }

        guard (1970...2200).contains(year),
              (1...12).contains(month),
              day >= 1 && day <= daysInMonth(year: year, month: month),
              (0...23).contains(hour),
              (0...59).contains(minute),
              (0...59).contains(second) else {
            return nil
        }

        while cursor < end && isASCIIWhitespace(utf8[cursor]) {
            cursor = utf8.index(after: cursor)
        }

        var tzOffsetSeconds = 0
        if cursor < end {
            let signByte = utf8[cursor]
            let tzSign: Int
            if signByte == 43 { // '+'
                tzSign = 1
            } else if signByte == 45 { // '-'
                tzSign = -1
            } else {
                return nil
            }
            cursor = utf8.index(after: cursor)
            guard let tzHour = parseASCIIDigits(utf8, cursor: &cursor, end: end, count: 2),
                  let tzMinute = parseASCIIDigits(utf8, cursor: &cursor, end: end, count: 2),
                  cursor == end,
                  (0...23).contains(tzHour),
                  (0...59).contains(tzMinute) else {
                return nil
            }
            tzOffsetSeconds = tzSign * (tzHour * 3600 + tzMinute * 60)
        }

        let days = daysFromCivil(year: year, month: month, day: day)
        let utcSeconds = days * 86_400 + hour * 3600 + minute * 60 + second - tzOffsetSeconds
        return Date(timeIntervalSince1970: TimeInterval(utcSeconds))
    }

    private static func isASCIIWhitespace(_ byte: UInt8) -> Bool {
        byte == 32 || byte == 9 || byte == 10 || byte == 13
    }

    private static func parseASCIIDigits(
        _ utf8: String.UTF8View,
        cursor: inout String.UTF8View.Index,
        end: String.UTF8View.Index,
        count: Int
    ) -> Int? {
        var value = 0
        for _ in 0..<count {
            guard cursor < end else { return nil }
            let byte = utf8[cursor]
            guard byte >= 48 && byte <= 57 else { return nil }
            value = value * 10 + Int(byte - 48)
            cursor = utf8.index(after: cursor)
        }
        return value
    }

    private static func isLeapYear(_ year: Int) -> Bool {
        (year % 4 == 0 && year % 100 != 0) || (year % 400 == 0)
    }

    private static func daysInMonth(year: Int, month: Int) -> Int {
        switch month {
        case 1, 3, 5, 7, 8, 10, 12: 31
        case 4, 6, 9, 11: 30
        case 2: isLeapYear(year) ? 29 : 28
        default: 0
        }
    }

    private static func daysFromCivil(year y: Int, month m: Int, day d: Int) -> Int {
        let year = y - (m <= 2 ? 1 : 0)
        let era = (year >= 0 ? year : year - 399) / 400
        let yoe = year - era * 400
        let doy = (153 * (m + (m > 2 ? -3 : 9)) + 2) / 5 + d - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146_097 + doe - 719_468
    }
}
