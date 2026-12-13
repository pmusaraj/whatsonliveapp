import Foundation

actor EventChannelMatcher {
    private struct PreparedEPGProgram: Sendable {
        let program: EPGProgramSnapshot
        let normalizedCombinedText: String
        let normalizedTitleOnly: String
        let titleHasMatchupSeparator: Bool
    }

    private struct IndexedChannel: Sendable {
        let channel: LiveChannelSnapshot
        let server: ServerSummary
        let strippedEPGID: String
        let localEPGPrograms: [PreparedEPGProgram]
        let fuzzyProfile: FuzzyChannelMatcher.TokenProfile?
        let normalizedEventName: String?
        let ppvCanonicalKey: String?
    }

    private struct PreparedBroadcast: Sendable {
        let broadcast: EventBroadcast
        let loweredEPGID: String
        let fuzzyProfile: FuzzyChannelMatcher.TokenProfile?
    }

    func match(
        events: [SportsEvent],
        channels: [LiveChannelSnapshot],
        serversByID: [UUID: ServerSummary],
        preferredRegions: [BroadcastRegion],
        epgProgramsByKey: [String: [EPGProgramSnapshot]] = [:]
    ) -> [String: [MatchedChannel]] {
        guard !events.isEmpty, !channels.isEmpty else { return [:] }

        let regionPriority = Dictionary(
            uniqueKeysWithValues: preferredRegions.enumerated().map { ($0.element, preferredRegions.count - $0.offset) }
        )

        let hasAnyPPVEvent = events.contains(where: \.isPPV)
        var preparedEPGCache: [String: [PreparedEPGProgram]] = [:]

        func preparedLocalEPGPrograms(for channel: LiveChannelSnapshot) -> [PreparedEPGProgram] {
            guard !epgProgramsByKey.isEmpty else { return [] }
            let ids = ChannelScheduleMatcher.candidateEPGIDs(
                epgChannelID: channel.epgChannelID,
                resolvedEPGChannelID: channel.resolvedEPGChannelID,
                normalizedName: channel.normalizedName,
                region: channel.region
            )
            let serverPrefix = "\(channel.serverID.uuidString):"
            for id in ids {
                let key = "\(serverPrefix)\(id)"
                if let cached = preparedEPGCache[key] {
                    return cached
                }
                if let rawPrograms = epgProgramsByKey[key], !rawPrograms.isEmpty {
                    let prepared = rawPrograms.map { program in
                        PreparedEPGProgram(
                            program: program,
                            normalizedCombinedText: MatchupTextParser.normalizeText("\(program.title) \(program.subtitle ?? "")"),
                            normalizedTitleOnly: MatchupTextParser.normalizeText(program.title),
                            titleHasMatchupSeparator: MatchupTextParser.containsMatchupSeparator(program.title)
                        )
                    }
                    preparedEPGCache[key] = prepared
                    return prepared
                }
            }
            return []
        }

        var indexedChannels: [IndexedChannel] = []
        indexedChannels.reserveCapacity(channels.count)

        var eventChannelIndices: [Int] = []
        var epgProgramChannelIndices: [Int] = []
        var channelsByEPGID: [String: [Int]] = [:]
        var channelsByNetworkID: [String: [Int]] = [:]
        var channelsByCompactKey: [String: [Int]] = [:]
        var channelsByFuzzyToken: [String: [Int]] = [:]

        for channel in channels {
            if Task.isCancelled {
                return [:]
            }
            guard let server = serversByID[channel.serverID] else { continue }

            let strippedEPGID = HeyWhatsOnClient.stripProviderPrefix(from: channel.epgChannelID)
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            let localEPGPrograms = preparedLocalEPGPrograms(for: channel)
            let fuzzyProfile = FuzzyChannelMatcher.TokenProfile(rawName: channel.normalizedName)
            let normalizedEventName = channel.isEventChannel ? MatchupTextParser.normalizeText(channel.name) : nil
            let ppvCanonicalKey: String? = if channel.isEventChannel && hasAnyPPVEvent {
                PPVChannelClassifier.extractEventInfo(
                    from: channel.name,
                    categoryName: channel.categoryName
                )?.canonicalKey
            } else {
                nil
            }

            let channelIndex = indexedChannels.count
            indexedChannels.append(
                IndexedChannel(
                    channel: channel,
                    server: server,
                    strippedEPGID: strippedEPGID,
                    localEPGPrograms: localEPGPrograms,
                    fuzzyProfile: fuzzyProfile,
                    normalizedEventName: normalizedEventName,
                    ppvCanonicalKey: ppvCanonicalKey
                )
            )

            if channel.isEventChannel {
                eventChannelIndices.append(channelIndex)
            }
            if !localEPGPrograms.isEmpty {
                epgProgramChannelIndices.append(channelIndex)
            }
            if !strippedEPGID.isEmpty {
                channelsByEPGID[strippedEPGID, default: []].append(channelIndex)
            }
            if let networkID = channel.canonicalNetworkID, !networkID.isEmpty {
                channelsByNetworkID[networkID, default: []].append(channelIndex)
            }
            if let fuzzyProfile {
                channelsByCompactKey[fuzzyProfile.compact, default: []].append(channelIndex)
                for token in fuzzyProfile.indexableTokens {
                    channelsByFuzzyToken[token, default: []].append(channelIndex)
                }
            }
        }

        guard !indexedChannels.isEmpty else { return [:] }

        var results: [String: [MatchedChannel]] = [:]
        var visitedStamp = [Int](repeating: 0, count: indexedChannels.count)
        var currentStamp = 0
        var candidateIndices: [Int] = []
        candidateIndices.reserveCapacity(128)

        for event in events {
            if Task.isCancelled {
                return [:]
            }

            currentStamp += 1
            candidateIndices.removeAll(keepingCapacity: true)

            func addCandidate(_ index: Int) {
                if visitedStamp[index] != currentStamp {
                    visitedStamp[index] = currentStamp
                    candidateIndices.append(index)
                }
            }

            let epgWindowStart = event.startAt.addingTimeInterval(-900)

            for index in eventChannelIndices {
                addCandidate(index)
            }

            for index in epgProgramChannelIndices {
                if indexedChannels[index].localEPGPrograms.contains(where: {
                    $0.program.overlaps(start: epgWindowStart, end: event.endAt)
                }) {
                    addCandidate(index)
                }
            }

            let preparedBroadcasts = event.broadcasts.map { broadcast in
                PreparedBroadcast(
                    broadcast: broadcast,
                    loweredEPGID: broadcast.strippedChannelID.lowercased(),
                    fuzzyProfile: FuzzyChannelMatcher.TokenProfile(rawName: broadcast.channelName)
                )
            }

            for prepared in preparedBroadcasts {
                if !prepared.loweredEPGID.isEmpty,
                   let list = channelsByEPGID[prepared.loweredEPGID] {
                    for index in list {
                        addCandidate(index)
                    }
                }
                if let networkID = prepared.broadcast.canonicalNetworkID,
                   let list = channelsByNetworkID[networkID] {
                    for index in list {
                        addCandidate(index)
                    }
                }
                if let fuzzyProfile = prepared.fuzzyProfile {
                    if let list = channelsByCompactKey[fuzzyProfile.compact] {
                        for index in list {
                            addCandidate(index)
                        }
                    }
                    for token in fuzzyProfile.indexableTokens {
                        if let list = channelsByFuzzyToken[token] {
                            for index in list {
                                addCandidate(index)
                            }
                        }
                    }
                }
            }

            guard !candidateIndices.isEmpty else { continue }
            candidateIndices.sort()

            let eventQuery = MatchupTextParser.EventTitleQuery(eventTitle: event.displayTitle)
            let ppvEventKey = event.isPPV ? String(event.id.dropFirst("ppv:".count)) : nil

            var matched: [MatchedChannel] = []
            var seenChannelIDs = Set<String>()

            for index in candidateIndices {
                let entry = indexedChannels[index]
                guard let evaluation = evaluate(
                    event: event,
                    eventQuery: eventQuery,
                    ppvEventKey: ppvEventKey,
                    epgWindowStart: epgWindowStart,
                    preparedBroadcasts: preparedBroadcasts,
                    channelEntry: entry,
                    regionPriority: regionPriority
                ) else {
                    continue
                }

                guard seenChannelIDs.insert(entry.channel.id).inserted else { continue }

                matched.append(
                    MatchedChannel(
                        id: "\(event.id):\(entry.channel.id)",
                        channel: entry.channel,
                        serverName: entry.server.name,
                        serverColorToken: entry.server.colorToken,
                        preferredFormat: entry.server.preferredFormat,
                        matchTier: evaluation.tier,
                        matchReason: evaluation.reason,
                        score: evaluation.score
                    )
                )
            }

            matched.sort { lhs, rhs in
                if lhs.score != rhs.score {
                    return lhs.score > rhs.score
                }
                if lhs.channel.resolutionTier != rhs.channel.resolutionTier {
                    return lhs.channel.resolutionTier > rhs.channel.resolutionTier
                }
                return lhs.channel.normalizedName.localizedStandardCompare(rhs.channel.normalizedName) == .orderedAscending
            }

            if !matched.isEmpty {
                results[event.id] = matched
            }
        }

        return results
    }

    private func evaluate(
        event: SportsEvent,
        eventQuery: MatchupTextParser.EventTitleQuery,
        ppvEventKey: String?,
        epgWindowStart: Date,
        preparedBroadcasts: [PreparedBroadcast],
        channelEntry: IndexedChannel,
        regionPriority: [BroadcastRegion: Int]
    ) -> (tier: MatchTier, reason: String, score: Int)? {
        let channel = channelEntry.channel
        var bestTier: MatchTier?
        var bestReason = ""
        var tierBaseScore = 0
        var matchedRegion: BroadcastRegion = channel.region

        // Tier 1: Direct Event / PPV feed name match
        if channel.isEventChannel {
            let matchesName = channelEntry.normalizedEventName.map {
                eventQuery.matches(normalizedChannelText: $0)
            } ?? false
            let matchesPPVKey: Bool = if let ppvEventKey, let channelPPVKey = channelEntry.ppvCanonicalKey {
                channelPPVKey == ppvEventKey
            } else {
                false
            }
            if matchesName || matchesPPVKey {
                bestTier = .eventNameMatch
                bestReason = "Event feed matches matchup"
                tierBaseScore = MatchTier.eventNameMatch.baseScore
            }
        }

        // Tier 2a: Live EPG programme title match overlapping event window
        if bestTier == nil && !channelEntry.localEPGPrograms.isEmpty {
            if let matchingProgram = channelEntry.localEPGPrograms.first(where: { prog in
                prog.program.overlaps(start: epgWindowStart, end: event.endAt) &&
                    eventQuery.matches(normalizedChannelText: prog.normalizedCombinedText)
            }) {
                bestTier = .epgProgramMatch
                bestReason = "Live EPG: \(matchingProgram.program.title)"
                tierBaseScore = MatchTier.epgProgramMatch.baseScore
            }
        }

        // Tier 2b: Channel XMLTV / EPG ID matches one of the event's broadcasts
        if bestTier == nil, !channelEntry.strippedEPGID.isEmpty {
            if let matchingPrepared = preparedBroadcasts.first(where: { prepared in
                guard !prepared.loweredEPGID.isEmpty,
                      prepared.loweredEPGID == channelEntry.strippedEPGID else {
                    return false
                }
                return channel.region == .other || channel.region == prepared.broadcast.region
            }) {
                bestTier = .epgIDMatch
                bestReason = "EPG ID matches \(matchingPrepared.broadcast.region.shortLabel) \(matchingPrepared.broadcast.channelName)"
                tierBaseScore = MatchTier.epgIDMatch.baseScore
                matchedRegion = matchingPrepared.broadcast.region
            }
        }

        // Tier 3: Canonical broadcast network + compatible region match
        if bestTier == nil, let channelNetwork = channel.canonicalNetworkID {
            let exactRegionBroadcast = preparedBroadcasts.first { prepared in
                prepared.broadcast.canonicalNetworkID == channelNetwork &&
                    prepared.broadcast.region == channel.region
            }?.broadcast
            let untaggedChannelBroadcast = channel.region == .other
                ? preparedBroadcasts.first { $0.broadcast.canonicalNetworkID == channelNetwork }?.broadcast
                : nil

            if let broadcast = exactRegionBroadcast {
                bestTier = .networkMatch
                bestReason = "\(broadcast.region.shortLabel) broadcast on \(broadcast.channelName)"
                tierBaseScore = MatchTier.networkMatch.baseScore
                matchedRegion = broadcast.region
            } else if let broadcast = untaggedChannelBroadcast {
                bestTier = .networkMatch
                bestReason = "Broadcast network \(broadcast.channelName)"
                tierBaseScore = 45
                matchedRegion = broadcast.region
            }
        }

        // Tier 4: Number-safe fuzzy token match against scheduled broadcasts
        if bestTier == nil, let channelProfile = channelEntry.fuzzyProfile {
            var bestFuzzy: (broadcast: EventBroadcast, score: Int)?
            for prepared in preparedBroadcasts {
                guard let targetProfile = prepared.fuzzyProfile else { continue }
                if let fuzzyScore = FuzzyChannelMatcher.score(
                    channel: channelProfile,
                    channelRegion: channel.region,
                    against: targetProfile,
                    targetRegion: prepared.broadcast.region
                ) {
                    if bestFuzzy == nil || fuzzyScore > (bestFuzzy?.score ?? 0) {
                        bestFuzzy = (prepared.broadcast, fuzzyScore)
                    }
                }
            }
            if let bestFuzzy {
                bestTier = .fuzzyNameMatch
                bestReason = "Fuzzy match: \(bestFuzzy.broadcast.region.shortLabel) \(bestFuzzy.broadcast.channelName)"
                tierBaseScore = bestFuzzy.score
                matchedRegion = bestFuzzy.broadcast.region
            }
        }

        guard let tier = bestTier else { return nil }

        var totalScore = tierBaseScore
        if (tier == .networkMatch || tier == .fuzzyNameMatch), !channelEntry.localEPGPrograms.isEmpty {
            let halfDuration = max(event.endAt.timeIntervalSince(event.startAt) / 2, 0)
            let coreTime = min(event.startAt.addingTimeInterval(900), event.startAt.addingTimeInterval(halfDuration))
            if let activeProgram = channelEntry.localEPGPrograms.first(where: {
                $0.program.startAt <= coreTime && $0.program.endAt > coreTime
            }), eventQuery.hasConflictingMatchup(
                epgTitle: activeProgram.program.title,
                normalizedEPGTitle: activeProgram.normalizedTitleOnly,
                epgHasMatchupSeparator: activeProgram.titleHasMatchupSeparator
            ) {
                totalScore -= 30
                bestReason += " (EPG: \(activeProgram.program.title))"
            }
        }

        if channel.isFavorite {
            totalScore += 20
        }
        if let regionRank = regionPriority[matchedRegion] {
            totalScore += regionRank * 2
        }
        totalScore += channel.resolutionTier.rawValue * 4
        if let fps = channel.fpsHint, fps >= 50 {
            totalScore += 3
        }
        if channel.isRaw {
            totalScore += 2
        }
        if channel.isBackup {
            totalScore -= 5
        }

        return (tier, bestReason, totalScore)
    }
}
