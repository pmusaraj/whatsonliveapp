import Foundation

enum FuzzyChannelMatcher {
    private static let fillerTokens: Set<String> = ["the", "ch", "channel"]

    private static let qualifierTokens: Set<String> = [
        "plus", "foot", "main", "event", "premier", "league", "bundesliga",
        "f1", "formula", "news", "deportes", "laliga", "campeones",
        "hypermotion", "one", "360", "world", "max", "live", "cricket",
        "golf", "nfl", "tennis", "arena", "action", "football"
    ]

    static func score(
        channelName: String,
        channelRegion: BroadcastRegion,
        against broadcast: EventBroadcast
    ) -> Int? {
        guard channelRegion == broadcast.region || channelRegion == .other else {
            return nil
        }

        let channelKey = NetworkAliasRegistry.canonicalLookupKey(channelName)
        let broadcastKey = NetworkAliasRegistry.canonicalLookupKey(broadcast.channelName)
        guard !channelKey.isEmpty, !broadcastKey.isEmpty else { return nil }

        let channelTokens = normalizedTokens(from: channelKey)
        let broadcastTokens = normalizedTokens(from: broadcastKey)
        guard !channelTokens.isEmpty, !broadcastTokens.isEmpty else { return nil }

        // Strict number safety: numbered variants must match exactly.
        let channelNumbers = channelTokens.filter { $0.allSatisfy(\.isNumber) }
        let broadcastNumbers = broadcastTokens.filter { $0.allSatisfy(\.isNumber) }
        if !broadcastNumbers.isEmpty {
            guard channelNumbers == broadcastNumbers else { return nil }
        } else if channelNumbers.contains(where: { $0 != "1" }) {
            return nil
        }

        let channelSet = Set(channelTokens)
        let broadcastSet = Set(broadcastTokens)

        // Protect distinguishing sub-brand qualifiers ("plus", "foot", "news", etc.).
        if channelSet.contains("plus") != broadcastSet.contains("plus") {
            return nil
        }
        let channelQualifiers = channelSet.intersection(qualifierTokens)
        let broadcastQualifiers = broadcastSet.intersection(qualifierTokens)
        if channelQualifiers != broadcastQualifiers {
            return nil
        }

        let channelCompact = channelTokens.joined()
        let broadcastCompact = broadcastTokens.joined()
        if channelCompact == broadcastCompact {
            return channelRegion == broadcast.region ? 58 : 45
        }

        let intersection = channelSet.intersection(broadcastSet)
        guard intersection.contains(where: { !$0.allSatisfy(\.isNumber) && $0.count >= 3 }) else {
            return nil
        }

        let unionCount = channelSet.union(broadcastSet).count
        guard unionCount > 0 else { return nil }
        let jaccard = Double(intersection.count) / Double(unionCount)
        let broadcastCoverage = Double(intersection.count) / Double(broadcastSet.count)

        if channelRegion == broadcast.region {
            if (broadcastCoverage == 1.0 && jaccard >= 0.6) || jaccard >= 0.67 {
                return 50
            }
        } else if jaccard >= 0.85 {
            return 38
        }

        return nil
    }

    static func nearMissCandidates(
        for broadcast: EventBroadcast,
        channels: [(channel: LiveChannelSnapshot, isCategoryEnabled: Bool)],
        limit: Int = 2
    ) -> [ChannelDiagnosticCandidate] {
        let broadcastKey = NetworkAliasRegistry.canonicalLookupKey(broadcast.channelName)
        let broadcastTokens = Set(normalizedTokens(from: broadcastKey))
        guard !broadcastTokens.isEmpty else { return [] }

        var candidates: [ChannelDiagnosticCandidate] = []

        for entry in channels {
            let channel = entry.channel
            if channel.region != .other && channel.region != broadcast.region {
                continue
            }

            let channelKey = NetworkAliasRegistry.canonicalLookupKey(channel.normalizedName)
            let channelTokens = Set(normalizedTokens(from: channelKey))
            let overlap = channelTokens.intersection(broadcastTokens)
            guard overlap.contains(where: { !$0.allSatisfy(\.isNumber) && $0.count >= 3 }) else {
                continue
            }

            var candidateScore = overlap.count * 25
            if channel.region == broadcast.region {
                candidateScore += 20
            }
            if let fuzzyScore = Self.score(
                channelName: channel.normalizedName,
                channelRegion: channel.region,
                against: broadcast
            ) {
                candidateScore += fuzzyScore
            }

            candidates.append(
                ChannelDiagnosticCandidate(
                    id: channel.id,
                    rawName: channel.name,
                    categoryName: channel.categoryName,
                    region: channel.region,
                    isCategoryEnabled: entry.isCategoryEnabled,
                    score: candidateScore
                )
            )
        }

        candidates.sort { lhs, rhs in
            if lhs.score != rhs.score {
                return lhs.score > rhs.score
            }
            return lhs.rawName.localizedStandardCompare(rhs.rawName) == .orderedAscending
        }

        return Array(candidates.prefix(limit))
    }

    private static func normalizedTokens(from lookupKey: String) -> [String] {
        let rawTokens = lookupKey
            .split(separator: " ")
            .map(String.init)
            .filter { !fillerTokens.contains($0) }
            .map { $0 == "sports" ? "sport" : $0 }

        var collapsed: [String] = []
        var index = 0
        while index < rawTokens.count {
            if index + 1 < rawTokens.count, rawTokens[index] == "sport", rawTokens[index + 1] == "net" {
                collapsed.append("sportsnet")
                index += 2
            } else {
                collapsed.append(rawTokens[index])
                index += 1
            }
        }
        return collapsed
    }
}
