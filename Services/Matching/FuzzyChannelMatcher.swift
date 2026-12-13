import Foundation

enum FuzzyChannelMatcher {
    struct TokenProfile: Sendable {
        let lookupKey: String
        let tokens: [String]
        let tokenSet: Set<String>
        let numbers: [String]
        let qualifiers: Set<String>
        let hasPlus: Bool
        let compact: String
        let indexableTokens: [String]

        init?(rawName: String) {
            let key = NetworkAliasRegistry.canonicalLookupKey(rawName)
            guard !key.isEmpty else { return nil }
            let normalized = FuzzyChannelMatcher.normalizedTokens(from: key)
            guard !normalized.isEmpty else { return nil }

            let set = Set(normalized)
            self.lookupKey = key
            self.tokens = normalized
            self.tokenSet = set
            self.numbers = normalized.filter { $0.allSatisfy(\.isNumber) }
            self.qualifiers = set.intersection(FuzzyChannelMatcher.qualifierTokens)
            self.hasPlus = set.contains("plus")
            self.compact = normalized.joined()
            self.indexableTokens = set.filter { !$0.allSatisfy(\.isNumber) && $0.count >= 3 }
        }
    }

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
        score(
            channelName: channelName,
            channelRegion: channelRegion,
            againstTargetName: broadcast.channelName,
            targetRegion: broadcast.region
        )
    }

    static func score(
        channelName: String,
        channelRegion: BroadcastRegion,
        againstTargetName targetName: String,
        targetRegion: BroadcastRegion
    ) -> Int? {
        guard channelRegion == targetRegion || channelRegion == .other else {
            return nil
        }

        guard let channelProfile = TokenProfile(rawName: channelName),
              let targetProfile = TokenProfile(rawName: targetName) else {
            return nil
        }

        return score(
            channel: channelProfile,
            channelRegion: channelRegion,
            against: targetProfile,
            targetRegion: targetRegion
        )
    }

    static func score(
        channel: TokenProfile,
        channelRegion: BroadcastRegion,
        against target: TokenProfile,
        targetRegion: BroadcastRegion
    ) -> Int? {
        guard channelRegion == targetRegion || channelRegion == .other else {
            return nil
        }

        // Strict number safety: numbered variants must match exactly.
        if !target.numbers.isEmpty {
            guard channel.numbers == target.numbers else { return nil }
        } else if channel.numbers.contains(where: { $0 != "1" }) {
            return nil
        }

        // Protect distinguishing sub-brand qualifiers ("plus", "foot", "news", etc.).
        if channel.hasPlus != target.hasPlus {
            return nil
        }
        if channel.qualifiers != target.qualifiers {
            return nil
        }

        if channel.compact == target.compact {
            return channelRegion == targetRegion ? 58 : 45
        }

        let intersection = channel.tokenSet.intersection(target.tokenSet)
        guard intersection.contains(where: { !$0.allSatisfy(\.isNumber) && $0.count >= 3 }) else {
            return nil
        }

        let unionCount = channel.tokenSet.count + target.tokenSet.count - intersection.count
        guard unionCount > 0 else { return nil }
        let jaccard = Double(intersection.count) / Double(unionCount)
        let targetCoverage = Double(intersection.count) / Double(target.tokenSet.count)

        if channelRegion == targetRegion {
            if (targetCoverage == 1.0 && jaccard >= 0.6) || jaccard >= 0.67 {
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
        guard let broadcastProfile = TokenProfile(rawName: broadcast.channelName) else {
            return []
        }

        var candidates: [ChannelDiagnosticCandidate] = []

        for entry in channels {
            let channel = entry.channel
            if channel.region != .other && channel.region != broadcast.region {
                continue
            }

            guard let channelProfile = TokenProfile(rawName: channel.normalizedName) else {
                continue
            }
            let overlap = channelProfile.tokenSet.intersection(broadcastProfile.tokenSet)
            guard overlap.contains(where: { !$0.allSatisfy(\.isNumber) && $0.count >= 3 }) else {
                continue
            }

            var candidateScore = overlap.count * 25
            if channel.region == broadcast.region {
                candidateScore += 20
            }
            if let fuzzyScore = Self.score(
                channel: channelProfile,
                channelRegion: channel.region,
                against: broadcastProfile,
                targetRegion: broadcast.region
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

    static func normalizedTokens(from lookupKey: String) -> [String] {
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
