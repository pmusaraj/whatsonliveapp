import Foundation

actor EventChannelMatcher {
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

        var results: [String: [MatchedChannel]] = [:]

        for event in events {
            if Task.isCancelled {
                return [:]
            }
            var matched: [MatchedChannel] = []
            var seenChannelIDs = Set<String>()

            for channel in channels {
                guard let server = serversByID[channel.serverID] else { continue }
                guard let evaluation = evaluate(
                    event: event,
                    channel: channel,
                    regionPriority: regionPriority,
                    epgProgramsByKey: epgProgramsByKey
                ) else {
                    continue
                }

                guard seenChannelIDs.insert(channel.id).inserted else { continue }

                matched.append(
                    MatchedChannel(
                        id: "\(event.id):\(channel.id)",
                        channel: channel,
                        serverName: server.name,
                        serverColorToken: server.colorToken,
                        preferredFormat: server.preferredFormat,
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
        channel: LiveChannelSnapshot,
        regionPriority: [BroadcastRegion: Int],
        epgProgramsByKey: [String: [EPGProgramSnapshot]]
    ) -> (tier: MatchTier, reason: String, score: Int)? {
        var bestTier: MatchTier?
        var bestReason = ""
        var tierBaseScore = 0
        var matchedRegion: BroadcastRegion = channel.region

        let strippedEPGID = HeyWhatsOnClient.stripProviderPrefix(from: channel.epgChannelID)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        let channelPrograms = ChannelScheduleMatcher.localEPGPrograms(
            for: channel,
            in: epgProgramsByKey
        )

        // Tier 1: Direct Event / PPV feed name match
        if channel.isEventChannel {
            let matchesName = MatchupTextParser.matchesEventTitle(event.displayTitle, againstChannelName: channel.name)
            let matchesPPVKey: Bool = if event.isPPV {
                PPVChannelClassifier.extractEventInfo(
                    from: channel.name,
                    categoryName: channel.categoryName
                )?.canonicalKey == String(event.id.dropFirst("ppv:".count))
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
        if bestTier == nil && !channelPrograms.isEmpty {
            let epgWindowStart = event.startAt.addingTimeInterval(-900)
            if let matchingProgram = channelPrograms.first(where: { prog in
                prog.overlaps(start: epgWindowStart, end: event.endAt) &&
                    MatchupTextParser.matchesEventTitle(
                        event.displayTitle,
                        againstChannelName: "\(prog.title) \(prog.subtitle ?? "")"
                    )
            }) {
                bestTier = .epgProgramMatch
                bestReason = "Live EPG: \(matchingProgram.title)"
                tierBaseScore = MatchTier.epgProgramMatch.baseScore
            }
        }

        // Tier 2b: Channel XMLTV / EPG ID matches one of the event's broadcasts
        if bestTier == nil, !strippedEPGID.isEmpty {
            if let matchingBroadcast = event.broadcasts.first(where: { broadcast in
                let broadcastEPG = broadcast.strippedChannelID.lowercased()
                guard !broadcastEPG.isEmpty, broadcastEPG == strippedEPGID else {
                    return false
                }
                return channel.region == .other || channel.region == broadcast.region
            }) {
                bestTier = .epgIDMatch
                bestReason = "EPG ID matches \(matchingBroadcast.region.shortLabel) \(matchingBroadcast.channelName)"
                tierBaseScore = MatchTier.epgIDMatch.baseScore
                matchedRegion = matchingBroadcast.region
            }
        }

        // Tier 3: Canonical broadcast network + compatible region match
        if bestTier == nil, let channelNetwork = channel.canonicalNetworkID {
            let exactRegionBroadcast = event.broadcasts.first { broadcast in
                broadcast.canonicalNetworkID == channelNetwork && broadcast.region == channel.region
            }
            let untaggedChannelBroadcast = channel.region == .other
                ? event.broadcasts.first { $0.canonicalNetworkID == channelNetwork }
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
        if bestTier == nil {
            var bestFuzzy: (broadcast: EventBroadcast, score: Int)?
            for broadcast in event.broadcasts {
                if let fuzzyScore = FuzzyChannelMatcher.score(
                    channelName: channel.normalizedName,
                    channelRegion: channel.region,
                    against: broadcast
                ) {
                    if bestFuzzy == nil || fuzzyScore > (bestFuzzy?.score ?? 0) {
                        bestFuzzy = (broadcast, fuzzyScore)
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
        if (tier == .networkMatch || tier == .fuzzyNameMatch), !channelPrograms.isEmpty {
            let halfDuration = max(event.endAt.timeIntervalSince(event.startAt) / 2, 0)
            let coreTime = min(event.startAt.addingTimeInterval(900), event.startAt.addingTimeInterval(halfDuration))
            if let activeProgram = channelPrograms.first(where: { $0.startAt <= coreTime && $0.endAt > coreTime }),
               MatchupTextParser.hasConflictingMatchup(eventTitle: event.displayTitle, epgTitle: activeProgram.title) {
                totalScore -= 30
                bestReason += " (EPG: \(activeProgram.title))"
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
