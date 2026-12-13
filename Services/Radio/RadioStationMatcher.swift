import Foundation

enum RadioStationMatcher {
    private struct IndexedChannel {
        let channel: LiveChannelSnapshot
        let server: ServerSummary
        let tvgIDs: Set<String>
        let candidateNames: Set<String>
        let paddedCandidates: [String]
    }

    private struct PhraseTarget {
        let phrase: String
        let padded: String
        let uniqueTokens: [String]
    }

    static func match(
        stations: [RadioStation],
        channels: [LiveChannelSnapshot],
        serversByID: [UUID: ServerSummary],
        preferredLanguages: [BroadcastLanguage] = BroadcastLanguage.defaultLanguages
    ) -> [String: [MatchedRadioStation]] {
        guard !stations.isEmpty, !channels.isEmpty else { return [:] }

        let languagePriority = Dictionary(
            uniqueKeysWithValues: preferredLanguages.enumerated().map { ($0.element, preferredLanguages.count - $0.offset) }
        )

        var indexedChannels: [IndexedChannel] = []
        indexedChannels.reserveCapacity(channels.count)
        var channelsByTVGID: [String: [Int]] = [:]
        var channelsByExactName: [String: [Int]] = [:]
        var channelsByToken: [String: [Int]] = [:]

        for channel in channels {
            guard let server = serversByID[channel.serverID] else { continue }

            var tvgIDs = Set<String>()
            let primaryTVG = normalizedTVGID(channel.epgChannelID)
            if !primaryTVG.isEmpty {
                tvgIDs.insert(primaryTVG)
            }
            let resolvedTVG = normalizedTVGID(channel.resolvedEPGChannelID)
            if !resolvedTVG.isEmpty {
                tvgIDs.insert(resolvedTVG)
            }

            var candidateNames = Set<String>()
            let normalizedRaw = normalizeLookup(channel.name)
            if !normalizedRaw.isEmpty {
                candidateNames.insert(normalizedRaw)
            }
            let normalizedCleaned = normalizeLookup(channel.normalizedName)
            if !normalizedCleaned.isEmpty {
                candidateNames.insert(normalizedCleaned)
            }
            if channel.normalizedName.isEmpty || channel.normalizedName == channel.name {
                let helperCleaned = normalizeLookup(
                    ChannelNormalizer.cleanedNameOnly(
                        from: channel.name,
                        categoryName: channel.categoryName
                    )
                )
                if !helperCleaned.isEmpty {
                    candidateNames.insert(helperCleaned)
                }
            }

            let paddedCandidates = candidateNames.map { " \($0) " }
            let channelIndex = indexedChannels.count
            indexedChannels.append(
                IndexedChannel(
                    channel: channel,
                    server: server,
                    tvgIDs: tvgIDs,
                    candidateNames: candidateNames,
                    paddedCandidates: paddedCandidates
                )
            )

            for tvgID in tvgIDs {
                channelsByTVGID[tvgID, default: []].append(channelIndex)
            }

            var tokensForChannel = Set<String>()
            for name in candidateNames {
                channelsByExactName[name, default: []].append(channelIndex)
                for token in name.split(separator: " ") {
                    tokensForChannel.insert(String(token))
                }
            }
            for token in tokensForChannel {
                channelsByToken[token, default: []].append(channelIndex)
            }
        }

        var results: [String: [MatchedRadioStation]] = [:]

        for station in stations {
            var matched: [MatchedRadioStation] = []
            var seenChannelIDs = Set<String>()

            let targetTVGIDs = Set(
                station.tvgIDs
                    .map(normalizedTVGID)
                    .filter { !$0.isEmpty }
            )
            let exactTargets = Set(
                ([station.name, station.shortName] + station.aliases)
                    .map(normalizeLookup)
                    .filter { !$0.isEmpty }
            )
            var seenPhrases = Set<String>()
            let phraseTargets: [PhraseTarget] = ([station.name] + station.aliases).compactMap { raw in
                let phrase = normalizeLookup(raw)
                guard isSafePhraseTarget(phrase), seenPhrases.insert(phrase).inserted else {
                    return nil
                }
                let uniqueTokens = Array(Set(phrase.split(separator: " ").map(String.init)))
                guard !uniqueTokens.isEmpty else { return nil }
                return PhraseTarget(
                    phrase: phrase,
                    padded: " \(phrase) ",
                    uniqueTokens: uniqueTokens
                )
            }

            var candidateIndices = Set<Int>()
            for tvgID in targetTVGIDs {
                if let indices = channelsByTVGID[tvgID] {
                    candidateIndices.formUnion(indices)
                }
            }
            for exact in exactTargets {
                if let indices = channelsByExactName[exact] {
                    candidateIndices.formUnion(indices)
                }
            }
            for target in phraseTargets {
                var smallestList: [Int]?
                var allTokensPresent = true
                for token in target.uniqueTokens {
                    guard let list = channelsByToken[token] else {
                        allTokensPresent = false
                        break
                    }
                    if smallestList == nil || list.count < smallestList!.count {
                        smallestList = list
                    }
                }
                if allTokensPresent, let smallestList {
                    candidateIndices.formUnion(smallestList)
                }
            }

            for index in candidateIndices {
                let indexed = indexedChannels[index]
                guard let eval = evaluate(
                    station: station,
                    targetTVGIDs: targetTVGIDs,
                    exactTargets: exactTargets,
                    phraseTargets: phraseTargets,
                    indexed: indexed,
                    languagePriority: languagePriority
                ) else {
                    continue
                }

                guard seenChannelIDs.insert(indexed.channel.id).inserted else { continue }
                matched.append(
                    MatchedRadioStation(
                        id: "\(station.id):\(indexed.channel.id)",
                        station: station,
                        channel: indexed.channel,
                        server: indexed.server,
                        matchReason: eval.reason,
                        score: eval.score
                    )
                )
            }

            matched.sort { lhs, rhs in
                if lhs.score != rhs.score {
                    return lhs.score > rhs.score
                }
                if lhs.channel.isRadio != rhs.channel.isRadio {
                    return lhs.channel.isRadio && !rhs.channel.isRadio
                }
                return lhs.channel.normalizedName.localizedStandardCompare(rhs.channel.normalizedName) == .orderedAscending
            }

            if !matched.isEmpty {
                results[station.id] = matched
            }
        }

        return results
    }

    private static func evaluate(
        station: RadioStation,
        targetTVGIDs: Set<String>,
        exactTargets: Set<String>,
        phraseTargets: [PhraseTarget],
        indexed: IndexedChannel,
        languagePriority: [BroadcastLanguage: Int]
    ) -> (score: Int, reason: String)? {
        var baseScore: Int?
        var reason = ""

        if !targetTVGIDs.isEmpty,
           let hitID = indexed.tvgIDs.first(where: { targetTVGIDs.contains($0) }) {
            baseScore = 120
            reason = "TVG ID match (\(hitID))"
        }

        if baseScore == nil, !indexed.candidateNames.isDisjoint(with: exactTargets) {
            baseScore = 100
            reason = "Exact station name match"
        }

        if baseScore == nil, !phraseTargets.isEmpty {
            outer: for paddedCandidate in indexed.paddedCandidates {
                for target in phraseTargets where paddedCandidate.contains(target.padded) {
                    baseScore = 75
                    reason = "Matched alias \"\(target.phrase)\""
                    break outer
                }
            }
        }

        guard let resolvedBaseScore = baseScore else { return nil }

        let channel = indexed.channel
        var totalScore = resolvedBaseScore
        if channel.isRadio {
            totalScore += 20
        }
        if channel.isFavorite {
            totalScore += 15
        }
        if let lang = BroadcastLanguage(languageCode: channel.languageHint), lang == station.language {
            totalScore += 10
        }
        if channel.isBackup {
            totalScore -= 10
        }
        if let langRank = languagePriority[station.language] {
            totalScore += langRank
        }

        return (totalScore, reason)
    }

    private static func normalizedTVGID(_ raw: String) -> String {
        HeyWhatsOnClient.stripProviderPrefix(from: raw)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
    }

    static func normalizeLookup(_ value: String) -> String {
        let folded = value
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .lowercased()
        let tokens = folded.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        return tokens.joined(separator: " ")
    }

    private static func isSafePhraseTarget(_ normalized: String) -> Bool {
        let words = normalized.split(separator: " ")
        if words.count >= 2 {
            return true
        }
        let alnumCount = normalized.filter { $0.isLetter || $0.isNumber }.count
        return alnumCount >= 6
    }
}
