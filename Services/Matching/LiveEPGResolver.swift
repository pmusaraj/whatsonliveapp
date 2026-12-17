import Foundation
import SwiftData

enum LiveEPGResolver {
    private struct ScheduleIndex: Sendable {
        let schedules: [HeyWhatsOnChannelSchedule]
        let liveProgramByIndex: [LiveProgramSummary?]
        let byStrippedChannelID: [String: [Int]]
        let byCanonicalNetworkID: [String: [Int]]
        let tokenProfiles: [FuzzyChannelMatcher.TokenProfile?]
        let byCompact: [String: [Int]]
        let byIndexableToken: [String: [Int]]

        init(schedules: [HeyWhatsOnChannelSchedule], at now: Date) {
            self.schedules = schedules

            var livePrograms: [LiveProgramSummary?] = []
            livePrograms.reserveCapacity(schedules.count)

            var strippedIDMap: [String: [Int]] = [:]
            var networkIDMap: [String: [Int]] = [:]
            var profiles: [FuzzyChannelMatcher.TokenProfile?] = Array(repeating: nil, count: schedules.count)
            var compactMap: [String: [Int]] = [:]
            var tokenMap: [String: [Int]] = [:]

            for (index, schedule) in schedules.enumerated() {
                let liveSummary: LiveProgramSummary? = if let live = schedule.programs.first(where: { $0.isLive(at: now) }) {
                    {
                        let title = live.title.trimmingCharacters(in: .whitespacesAndNewlines)
                        return title.isEmpty ? nil : LiveProgramSummary(title: title, startAt: live.startAt, endAt: live.endAt)
                    }()
                } else {
                    nil
                }
                livePrograms.append(liveSummary)

                if !schedule.strippedChannelID.isEmpty {
                    strippedIDMap[schedule.strippedChannelID, default: []].append(index)
                }
                if let canonicalNetworkID = schedule.canonicalNetworkID, !canonicalNetworkID.isEmpty {
                    networkIDMap[canonicalNetworkID, default: []].append(index)
                }

                if liveSummary != nil,
                   let profile = FuzzyChannelMatcher.TokenProfile(rawName: schedule.normalizedName) {
                    profiles[index] = profile
                    compactMap[profile.compact, default: []].append(index)
                    for token in profile.indexableTokens {
                        tokenMap[token, default: []].append(index)
                    }
                }
            }

            self.liveProgramByIndex = livePrograms
            self.byStrippedChannelID = strippedIDMap
            self.byCanonicalNetworkID = networkIDMap
            self.tokenProfiles = profiles
            self.byCompact = compactMap
            self.byIndexableToken = tokenMap
        }

        func matchLiveProgram(
            epgChannelID: String,
            resolvedEPGChannelID: String,
            normalizedName: String,
            canonicalNetworkID: String?,
            region: BroadcastRegion
        ) -> LiveProgramSummary? {
            guard !schedules.isEmpty else { return nil }

            @inline(__always)
            func isCompatible(_ schedule: HeyWhatsOnChannelSchedule) -> Bool {
                region == .other || region == schedule.region
            }

            @inline(__always)
            func normalizeEPGID(_ raw: String) -> String {
                HeyWhatsOnClient.stripProviderPrefix(from: raw)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .lowercased()
            }

            func bestCandidate(from indices: [Int]) -> Int? {
                var best: Int?
                for index in indices {
                    let candidate = schedules[index]
                    guard isCompatible(candidate) else { continue }
                    if let currentIndex = best {
                        let current = schedules[currentIndex]
                        let candidateExact = candidate.region == region && region != .other
                        let currentExact = current.region == region && region != .other
                        if candidateExact != currentExact {
                            if candidateExact { best = index }
                        } else if candidate.programs.count != current.programs.count {
                            if candidate.programs.count > current.programs.count { best = index }
                        } else if candidate.id < current.id {
                            best = index
                        }
                    } else {
                        best = index
                    }
                }
                return best
            }

            // Tier 1: Exact stripped EPG ID (provider ID first, then resolved XMLTV ID)
            for candidateRaw in [epgChannelID, resolvedEPGChannelID] {
                let candidateID = normalizeEPGID(candidateRaw)
                guard !candidateID.isEmpty,
                      let indices = byStrippedChannelID[candidateID],
                      let bestIndex = bestCandidate(from: indices) else {
                    continue
                }
                return liveProgramByIndex[bestIndex]
            }

            // Tier 2: Remote alias targetXmltvId
            if let rawAliasID = NetworkAliasRegistry.resolveXMLTVChannelID(cleanedName: normalizedName, region: region) {
                let aliasID = normalizeEPGID(rawAliasID)
                if !aliasID.isEmpty,
                   let indices = byStrippedChannelID[aliasID],
                   let bestIndex = bestCandidate(from: indices) {
                    return liveProgramByIndex[bestIndex]
                }
            }

            // Tier 3: Canonical network ID
            if let effectiveNetwork = canonicalNetworkID ?? NetworkAliasRegistry.resolve(cleanedName: normalizedName, region: region),
               !effectiveNetwork.isEmpty,
               let indices = byCanonicalNetworkID[effectiveNetwork],
               let bestIndex = bestCandidate(from: indices) {
                return liveProgramByIndex[bestIndex]
            }

            // Tier 4: Inverted token + compact fuzzy match
            guard let channelProfile = FuzzyChannelMatcher.TokenProfile(rawName: normalizedName) else {
                return nil
            }

            var candidateIndices = Set<Int>()
            if let compactHits = byCompact[channelProfile.compact] {
                candidateIndices.formUnion(compactHits)
            }
            for token in channelProfile.indexableTokens {
                if let tokenHits = byIndexableToken[token] {
                    candidateIndices.formUnion(tokenHits)
                }
            }

            var bestFuzzy: (index: Int, score: Int)?
            for index in candidateIndices {
                let targetSchedule = schedules[index]
                guard isCompatible(targetSchedule),
                      let targetProfile = tokenProfiles[index],
                      let fuzzyScore = FuzzyChannelMatcher.score(
                          channel: channelProfile,
                          channelRegion: region,
                          against: targetProfile,
                          targetRegion: targetSchedule.region
                      ) else {
                    continue
                }
                if let current = bestFuzzy {
                    let currentSchedule = schedules[current.index]
                    let better: Bool
                    if fuzzyScore != current.score {
                        better = fuzzyScore > current.score
                    } else {
                        let lhsExact = targetSchedule.region == region && region != .other
                        let rhsExact = currentSchedule.region == region && region != .other
                        if lhsExact != rhsExact {
                            better = lhsExact
                        } else if targetSchedule.programs.count != currentSchedule.programs.count {
                            better = targetSchedule.programs.count > currentSchedule.programs.count
                        } else {
                            better = targetSchedule.id < currentSchedule.id
                        }
                    }
                    if better {
                        bestFuzzy = (index, fuzzyScore)
                    }
                } else {
                    bestFuzzy = (index, fuzzyScore)
                }
            }

            if let bestFuzzy {
                return liveProgramByIndex[bestFuzzy.index]
            }

            return nil
        }
    }

    static func fetchLiveLocalEPGByKey(
        from modelContext: ModelContext,
        at now: Date
    ) -> [String: [EPGProgramSnapshot]] {
        let descriptor = FetchDescriptor<EPGProgram>(
            predicate: #Predicate { $0.startAt <= now && $0.endAt > now },
            sortBy: [SortDescriptor(\.startAt)]
        )
        let programs = (try? modelContext.fetch(descriptor)) ?? []
        var grouped: [String: [EPGProgramSnapshot]] = [:]
        for program in programs {
            let key = "\(program.serverID.uuidString):\(program.channelEPGID)"
            grouped[key, default: []].append(program.toSnapshot())
        }
        return grouped
    }

    static func fetchLiveLocalEPGByKeyAsync(
        from container: ModelContainer,
        at now: Date
    ) async -> [String: [EPGProgramSnapshot]] {
        await Task.detached(priority: .userInitiated) {
            let context = ModelContext(container)
            context.autosaveEnabled = false
            return fetchLiveLocalEPGByKey(from: context, at: now)
        }.value
    }

    static func liveSportsEventsByChannelID(
        events: [SportsEvent],
        matchedChannelsByEventID: [String: [MatchedChannel]],
        at now: Date
    ) -> [String: SportsEvent] {
        let liveEventsByID = Dictionary(
            uniqueKeysWithValues: events
                .filter { $0.startAt <= now && $0.endAt > now }
                .map { ($0.id, $0) }
        )
        guard !liveEventsByID.isEmpty else { return [:] }

        var result: [String: SportsEvent] = [:]
        for eventID in matchedChannelsByEventID.keys.sorted() {
            guard let event = liveEventsByID[eventID],
                  let matches = matchedChannelsByEventID[eventID] else {
                continue
            }
            for matched in matches {
                if result[matched.channel.id] == nil {
                    result[matched.channel.id] = event
                }
            }
        }
        return result
    }

    static func resolveCurrentProgram(
        channelID: String,
        serverID: UUID,
        epgChannelID: String,
        resolvedEPGChannelID: String,
        normalizedName: String,
        canonicalNetworkID: String?,
        region: BroadcastRegion,
        localEPGByKey: [String: [EPGProgramSnapshot]],
        heyWhatsOnSchedules: [HeyWhatsOnChannelSchedule],
        liveEventsByChannelID: [String: SportsEvent],
        at now: Date
    ) -> LiveProgramSummary? {
        if let localLive = resolveLocalProgram(
            serverID: serverID,
            epgChannelID: epgChannelID,
            resolvedEPGChannelID: resolvedEPGChannelID,
            normalizedName: normalizedName,
            region: region,
            localEPGByKey: localEPGByKey,
            at: now
        ) {
            return localLive
        }

        if let match = ChannelScheduleMatcher.match(
            epgChannelID: epgChannelID,
            resolvedEPGChannelID: resolvedEPGChannelID,
            normalizedName: normalizedName,
            canonicalNetworkID: canonicalNetworkID,
            region: region,
            against: heyWhatsOnSchedules
        ),
           let liveProgram = match.schedule.programs.first(where: { $0.isLive(at: now) }) {
            let title = liveProgram.title.trimmingCharacters(in: .whitespacesAndNewlines)
            if !title.isEmpty {
                return LiveProgramSummary(title: title, startAt: liveProgram.startAt, endAt: liveProgram.endAt)
            }
        }

        return resolveEventProgram(
            channelID: channelID,
            liveEventsByChannelID: liveEventsByChannelID,
            at: now
        )
    }

    static func resolveCurrentPrograms(
        for items: [ChannelBrowserItem],
        localEPGByKey: [String: [EPGProgramSnapshot]],
        heyWhatsOnSchedules: [HeyWhatsOnChannelSchedule],
        liveEventsByChannelID: [String: SportsEvent],
        at now: Date
    ) -> [String: LiveProgramSummary] {
        guard !items.isEmpty else { return [:] }
        let scheduleIndex = ScheduleIndex(schedules: heyWhatsOnSchedules, at: now)
        var result: [String: LiveProgramSummary] = [:]
        result.reserveCapacity(items.count)

        for item in items {
            let effectiveNormalized = item.normalizedName.isEmpty
                ? ChannelNormalizer.normalize(
                    name: item.name,
                    categoryName: item.categoryName,
                    hintRegion: item.region == .other ? nil : item.region
                ).cleanedName
                : item.normalizedName

            if let local = resolveLocalProgram(
                serverID: item.serverID,
                epgChannelID: item.epgChannelID,
                resolvedEPGChannelID: item.resolvedEPGChannelID,
                normalizedName: effectiveNormalized,
                region: item.region,
                localEPGByKey: localEPGByKey,
                at: now
            ) {
                result[item.id] = local
                continue
            }

            if let hwo = scheduleIndex.matchLiveProgram(
                epgChannelID: item.epgChannelID,
                resolvedEPGChannelID: item.resolvedEPGChannelID,
                normalizedName: effectiveNormalized,
                canonicalNetworkID: item.canonicalNetworkID,
                region: item.region
            ) {
                result[item.id] = hwo
                continue
            }

            if let eventSummary = resolveEventProgram(
                channelID: item.id,
                liveEventsByChannelID: liveEventsByChannelID,
                at: now
            ) {
                result[item.id] = eventSummary
            }
        }
        return result
    }

    static func resolveCurrentProgramsAsync(
        for items: [ChannelBrowserItem],
        localEPGByKey: [String: [EPGProgramSnapshot]],
        heyWhatsOnSchedules: [HeyWhatsOnChannelSchedule],
        liveEventsByChannelID: [String: SportsEvent],
        at now: Date
    ) async -> [String: LiveProgramSummary] {
        guard !items.isEmpty else { return [:] }
        return await Task.detached(priority: .userInitiated) {
            resolveCurrentPrograms(
                for: items,
                localEPGByKey: localEPGByKey,
                heyWhatsOnSchedules: heyWhatsOnSchedules,
                liveEventsByChannelID: liveEventsByChannelID,
                at: now
            )
        }.value
    }

    static func resolveCurrentPrograms(
        for channels: [MatchedChannel],
        localEPGByKey: [String: [EPGProgramSnapshot]],
        heyWhatsOnSchedules: [HeyWhatsOnChannelSchedule],
        liveEventsByChannelID: [String: SportsEvent],
        at now: Date
    ) -> [String: LiveProgramSummary] {
        guard !channels.isEmpty else { return [:] }
        let scheduleIndex = ScheduleIndex(schedules: heyWhatsOnSchedules, at: now)
        var result: [String: LiveProgramSummary] = [:]
        result.reserveCapacity(channels.count)

        for matched in channels {
            let snapshot = matched.channel
            if result[snapshot.id] != nil {
                continue
            }

            if let local = resolveLocalProgram(
                serverID: snapshot.serverID,
                epgChannelID: snapshot.epgChannelID,
                resolvedEPGChannelID: snapshot.resolvedEPGChannelID,
                normalizedName: snapshot.normalizedName,
                region: snapshot.region,
                localEPGByKey: localEPGByKey,
                at: now
            ) {
                result[snapshot.id] = local
                continue
            }

            if let hwo = scheduleIndex.matchLiveProgram(
                epgChannelID: snapshot.epgChannelID,
                resolvedEPGChannelID: snapshot.resolvedEPGChannelID,
                normalizedName: snapshot.normalizedName,
                canonicalNetworkID: snapshot.canonicalNetworkID,
                region: snapshot.region
            ) {
                result[snapshot.id] = hwo
                continue
            }

            if let eventSummary = resolveEventProgram(
                channelID: snapshot.id,
                liveEventsByChannelID: liveEventsByChannelID,
                at: now
            ) {
                result[snapshot.id] = eventSummary
            }
        }
        return result
    }

    static func resolveCurrentProgramsAsync(
        for channels: [MatchedChannel],
        localEPGByKey: [String: [EPGProgramSnapshot]],
        heyWhatsOnSchedules: [HeyWhatsOnChannelSchedule],
        liveEventsByChannelID: [String: SportsEvent],
        at now: Date
    ) async -> [String: LiveProgramSummary] {
        guard !channels.isEmpty else { return [:] }
        return await Task.detached(priority: .userInitiated) {
            resolveCurrentPrograms(
                for: channels,
                localEPGByKey: localEPGByKey,
                heyWhatsOnSchedules: heyWhatsOnSchedules,
                liveEventsByChannelID: liveEventsByChannelID,
                at: now
            )
        }.value
    }

    static func targetRegions(
        for regions: [BroadcastRegion],
        preferredRegions: [BroadcastRegion]
    ) -> [BroadcastRegion] {
        var seen = Set<BroadcastRegion>()
        var resolved: [BroadcastRegion] = []
        var hasUntaggedRegion = false
        for region in regions {
            if BroadcastRegion.priorityRegions.contains(region) {
                if seen.insert(region).inserted {
                    resolved.append(region)
                }
            } else {
                hasUntaggedRegion = true
            }
        }
        if hasUntaggedRegion || resolved.isEmpty {
            for region in preferredRegions where BroadcastRegion.priorityRegions.contains(region) {
                if seen.insert(region).inserted {
                    resolved.append(region)
                }
            }
        }
        return resolved
    }

    private static func resolveLocalProgram(
        serverID: UUID,
        epgChannelID: String,
        resolvedEPGChannelID: String,
        normalizedName: String,
        region: BroadcastRegion,
        localEPGByKey: [String: [EPGProgramSnapshot]],
        at now: Date
    ) -> LiveProgramSummary? {
        guard !localEPGByKey.isEmpty,
              let localLive = ChannelScheduleMatcher.localEPGPrograms(
                  serverID: serverID,
                  epgChannelID: epgChannelID,
                  resolvedEPGChannelID: resolvedEPGChannelID,
                  normalizedName: normalizedName,
                  region: region,
                  in: localEPGByKey
              ).first(where: { $0.isLive(at: now) }) else {
            return nil
        }
        let title = localLive.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }
        return LiveProgramSummary(title: title, startAt: localLive.startAt, endAt: localLive.endAt)
    }

    private static func resolveEventProgram(
        channelID: String,
        liveEventsByChannelID: [String: SportsEvent],
        at now: Date
    ) -> LiveProgramSummary? {
        guard let event = liveEventsByChannelID[channelID],
              event.startAt <= now,
              event.endAt > now else {
            return nil
        }
        let title = event.displayTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }
        return LiveProgramSummary(title: title, startAt: event.startAt, endAt: event.endAt)
    }
}
