import Foundation

enum ChannelScheduleMatcher {
    static func candidateEPGIDs(
        epgChannelID: String,
        resolvedEPGChannelID: String = "",
        normalizedName: String,
        region: BroadcastRegion,
        xmltvAliasLookup: (String, BroadcastRegion) -> String? = NetworkAliasRegistry.resolveXMLTVChannelID
    ) -> [String] {
        var candidates: [String] = []
        var seen = Set<String>()

        func appendCandidate(_ raw: String?) {
            guard let raw else { return }
            let normalized = HeyWhatsOnClient.stripProviderPrefix(from: raw)
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            guard !normalized.isEmpty, seen.insert(normalized).inserted else { return }
            candidates.append(normalized)
        }

        appendCandidate(epgChannelID)
        appendCandidate(resolvedEPGChannelID)
        appendCandidate(xmltvAliasLookup(normalizedName, region))

        return candidates
    }

    static func localEPGPrograms(
        serverID: UUID,
        epgChannelID: String,
        resolvedEPGChannelID: String = "",
        normalizedName: String,
        region: BroadcastRegion,
        in epgProgramsByKey: [String: [EPGProgramSnapshot]],
        xmltvAliasLookup: (String, BroadcastRegion) -> String? = NetworkAliasRegistry.resolveXMLTVChannelID
    ) -> [EPGProgramSnapshot] {
        let ids = candidateEPGIDs(
            epgChannelID: epgChannelID,
            resolvedEPGChannelID: resolvedEPGChannelID,
            normalizedName: normalizedName,
            region: region,
            xmltvAliasLookup: xmltvAliasLookup
        )
        for id in ids {
            let key = "\(serverID.uuidString):\(id)"
            if let programs = epgProgramsByKey[key], !programs.isEmpty {
                return programs
            }
        }
        return []
    }

    static func localEPGPrograms(
        for channel: LiveChannelSnapshot,
        in epgProgramsByKey: [String: [EPGProgramSnapshot]]
    ) -> [EPGProgramSnapshot] {
        localEPGPrograms(
            serverID: channel.serverID,
            epgChannelID: channel.epgChannelID,
            resolvedEPGChannelID: channel.resolvedEPGChannelID,
            normalizedName: channel.normalizedName,
            region: channel.region,
            in: epgProgramsByKey
        )
    }

    static func match(
        channel: LiveChannelSnapshot,
        against schedules: [HeyWhatsOnChannelSchedule]
    ) -> ChannelScheduleMatch? {
        match(
            epgChannelID: channel.epgChannelID,
            resolvedEPGChannelID: channel.resolvedEPGChannelID,
            normalizedName: channel.normalizedName,
            canonicalNetworkID: channel.canonicalNetworkID,
            region: channel.region,
            against: schedules
        )
    }

    static func match(
        epgChannelID: String,
        resolvedEPGChannelID: String = "",
        normalizedName: String,
        canonicalNetworkID: String?,
        region: BroadcastRegion,
        against schedules: [HeyWhatsOnChannelSchedule],
        xmltvAliasLookup: (String, BroadcastRegion) -> String? = NetworkAliasRegistry.resolveXMLTVChannelID,
        networkAliasLookup: (String, BroadcastRegion) -> String? = NetworkAliasRegistry.resolve
    ) -> ChannelScheduleMatch? {
        guard !schedules.isEmpty else { return nil }

        let compatible = schedules.filter { region == .other || region == $0.region }
        guard !compatible.isEmpty else { return nil }

        func normalizeEPGID(_ raw: String) -> String {
            HeyWhatsOnClient.stripProviderPrefix(from: raw)
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
        }

        // Tier 1: Exact stripped EPG ID (provider ID first, then resolved XMLTV ID)
        for candidateRaw in [epgChannelID, resolvedEPGChannelID] {
            let candidateID = normalizeEPGID(candidateRaw)
            guard !candidateID.isEmpty else { continue }
            let matches = compatible.filter { $0.strippedChannelID == candidateID }
            if let best = bestSchedule(from: matches, channelRegion: region) {
                return ChannelScheduleMatch(schedule: best, kind: .exactEPGID, score: 100)
            }
        }

        // Tier 2: Remote alias targetXmltvId
        if let rawAliasID = xmltvAliasLookup(normalizedName, region) {
            let aliasID = normalizeEPGID(rawAliasID)
            if !aliasID.isEmpty {
                let matches = compatible.filter { $0.strippedChannelID == aliasID }
                if let best = bestSchedule(from: matches, channelRegion: region) {
                    return ChannelScheduleMatch(schedule: best, kind: .aliasXMLTV, score: 90)
                }
            }
        }

        // Tier 3: Canonical network ID
        if let effectiveNetwork = canonicalNetworkID ?? networkAliasLookup(normalizedName, region),
           !effectiveNetwork.isEmpty {
            let matches = compatible.filter { $0.canonicalNetworkID == effectiveNetwork }
            if let best = bestSchedule(from: matches, channelRegion: region) {
                let score = (region != .other && best.region == region) ? 75 : 60
                return ChannelScheduleMatch(schedule: best, kind: .canonicalNetwork, score: score)
            }
        }

        // Tier 4: Number- and qualifier-safe fuzzy token match
        var bestFuzzy: (schedule: HeyWhatsOnChannelSchedule, score: Int)?
        for schedule in compatible {
            guard let fuzzyScore = FuzzyChannelMatcher.score(
                channelName: normalizedName,
                channelRegion: region,
                againstTargetName: schedule.normalizedName,
                targetRegion: schedule.region
            ) else {
                continue
            }
            if let current = bestFuzzy {
                if isBetterFuzzy((schedule, fuzzyScore), than: current, channelRegion: region) {
                    bestFuzzy = (schedule, fuzzyScore)
                }
            } else {
                bestFuzzy = (schedule, fuzzyScore)
            }
        }

        if let bestFuzzy {
            return ChannelScheduleMatch(schedule: bestFuzzy.schedule, kind: .fuzzyName, score: bestFuzzy.score)
        }

        return nil
    }

    private static func bestSchedule(
        from candidates: [HeyWhatsOnChannelSchedule],
        channelRegion: BroadcastRegion
    ) -> HeyWhatsOnChannelSchedule? {
        candidates.min { lhs, rhs in
            let lhsExact = lhs.region == channelRegion && channelRegion != .other
            let rhsExact = rhs.region == channelRegion && channelRegion != .other
            if lhsExact != rhsExact {
                return lhsExact
            }
            if lhs.programs.count != rhs.programs.count {
                return lhs.programs.count > rhs.programs.count
            }
            return lhs.id < rhs.id
        }
    }

    private static func isBetterFuzzy(
        _ lhs: (schedule: HeyWhatsOnChannelSchedule, score: Int),
        than rhs: (schedule: HeyWhatsOnChannelSchedule, score: Int),
        channelRegion: BroadcastRegion
    ) -> Bool {
        if lhs.score != rhs.score {
            return lhs.score > rhs.score
        }
        let lhsExact = lhs.schedule.region == channelRegion && channelRegion != .other
        let rhsExact = rhs.schedule.region == channelRegion && channelRegion != .other
        if lhsExact != rhsExact {
            return lhsExact
        }
        if lhs.schedule.programs.count != rhs.schedule.programs.count {
            return lhs.schedule.programs.count > rhs.schedule.programs.count
        }
        return lhs.schedule.id < rhs.schedule.id
    }
}
