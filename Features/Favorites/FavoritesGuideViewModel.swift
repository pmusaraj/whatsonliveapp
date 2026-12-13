import Foundation
import Observation
import SwiftData

@Observable
@MainActor
final class FavoritesGuideViewModel {
    private static let epgRefreshInterval: TimeInterval = 600
    private nonisolated static let maxConcurrentEPGRequests = 5

    private let xtreamClient = XtreamClient()

    private(set) var rows: [FavoriteGuideRowData] = []
    private(set) var matchedChannels: [MatchedChannel] = []
    private(set) var isRefreshingEPG = false

    private var epgCacheByChannelID: [String: (fetchedAt: Date, programs: [GuideProgram])] = [:]
    private var heyWhatsOnSchedules: [HeyWhatsOnChannelSchedule] = []
    private var refreshGeneration = 0

    func loadFavorites(
        from modelContext: ModelContext,
        sportsEvents: [SportsEvent],
        matchedChannelsByEventID: [String: [MatchedChannel]],
        now: Date,
        forceRefreshEPG: Bool,
        preferredRegions: [BroadcastRegion] = BroadcastRegion.priorityRegions,
        initialHeyWhatsOnSchedules: [HeyWhatsOnChannelSchedule] = [],
        fetchHeyWhatsOnSchedules: (@MainActor @Sendable (_ regions: [BroadcastRegion], _ forceRefresh: Bool) async -> [HeyWhatsOnChannelSchedule])? = nil
    ) async {
        await loadChannels(
            mode: .favorites,
            from: modelContext,
            sportsEvents: sportsEvents,
            matchedChannelsByEventID: matchedChannelsByEventID,
            now: now,
            forceRefreshEPG: forceRefreshEPG,
            preferredRegions: preferredRegions,
            initialHeyWhatsOnSchedules: initialHeyWhatsOnSchedules,
            fetchHeyWhatsOnSchedules: fetchHeyWhatsOnSchedules
        )
    }

    func loadChannels(
        mode: ChannelGuideMode,
        from modelContext: ModelContext,
        sportsEvents: [SportsEvent],
        matchedChannelsByEventID: [String: [MatchedChannel]],
        now: Date,
        forceRefreshEPG: Bool,
        preferredRegions: [BroadcastRegion] = BroadcastRegion.priorityRegions,
        initialHeyWhatsOnSchedules: [HeyWhatsOnChannelSchedule] = [],
        fetchHeyWhatsOnSchedules: (@MainActor @Sendable (_ regions: [BroadcastRegion], _ forceRefresh: Bool) async -> [HeyWhatsOnChannelSchedule])? = nil
    ) async {
        refreshGeneration += 1
        let generation = refreshGeneration

        if !initialHeyWhatsOnSchedules.isEmpty {
            heyWhatsOnSchedules = HeyWhatsOnClient.mergeChannelSchedules([
                heyWhatsOnSchedules,
                initialHeyWhatsOnSchedules
            ])
        }

        let channels: [LiveChannel] = switch mode {
        case .favorites:
            (try? modelContext.fetch(
                FetchDescriptor<LiveChannel>(
                    predicate: #Predicate { $0.isFavorite == true },
                    sortBy: [SortDescriptor(\.name)]
                )
            )) ?? []
        case .recent:
            Array(
                ((try? modelContext.fetch(
                    FetchDescriptor<LiveChannel>(
                        predicate: #Predicate { $0.lastWatchedAt != nil }
                    )
                )) ?? [])
                .sorted { lhs, rhs in
                    let lhsDate = lhs.lastWatchedAt ?? .distantPast
                    let rhsDate = rhs.lastWatchedAt ?? .distantPast
                    if lhsDate != rhsDate {
                        return lhsDate > rhsDate
                    }
                    return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
                }
                .prefix(ServerStore.maxRecentChannels)
            )
        }

        guard !channels.isEmpty else {
            matchedChannels = []
            rows = []
            isRefreshingEPG = false
            return
        }

        let servers = (try? modelContext.fetch(FetchDescriptor<XtreamServer>())) ?? []
        let serversByID = Dictionary(uniqueKeysWithValues: servers.map { ($0.id, $0.toSummary()) })

        matchedChannels = channels.compactMap { channel in
            guard let server = serversByID[channel.serverID] else { return nil }
            return MatchedChannel(
                id: "direct:\(channel.id)",
                channel: channel.toSnapshot(),
                serverName: server.name,
                serverColorToken: server.colorToken,
                preferredFormat: server.preferredFormat,
                matchTier: .networkMatch,
                matchReason: channel.categoryName.isEmpty ? "Live channel" : channel.categoryName,
                score: 0
            )
        }

        let windowStart = GuideTimelineMetrics.floorToHalfHour(now)
        let windowEnd = windowStart.addingTimeInterval(16 * 1800)

        var candidateEPGIDSet = Set<String>()
        for channel in channels {
            for candidateID in ChannelScheduleMatcher.candidateEPGIDs(
                epgChannelID: channel.epgChannelID,
                resolvedEPGChannelID: channel.resolvedEPGChannelID,
                normalizedName: channel.normalizedName,
                region: channel.region
            ) {
                candidateEPGIDSet.insert(candidateID)
            }
        }
        let candidateEPGIDs = Array(candidateEPGIDSet)

        let storedPrograms: [EPGProgram]
        if candidateEPGIDs.isEmpty {
            storedPrograms = []
        } else if candidateEPGIDs.count <= 400 {
            let localDescriptor = FetchDescriptor<EPGProgram>(
                predicate: #Predicate {
                    candidateEPGIDs.contains($0.channelEPGID) && $0.endAt > windowStart && $0.startAt < windowEnd
                },
                sortBy: [SortDescriptor(\.startAt)]
            )
            storedPrograms = (try? modelContext.fetch(localDescriptor)) ?? []
        } else {
            let localDescriptor = FetchDescriptor<EPGProgram>(
                predicate: #Predicate { $0.endAt > windowStart && $0.startAt < windowEnd },
                sortBy: [SortDescriptor(\.startAt)]
            )
            storedPrograms = (try? modelContext.fetch(localDescriptor)) ?? []
        }
        var localEPGByKey: [String: [EPGProgramSnapshot]] = [:]
        for program in storedPrograms {
            let key = "\(program.serverID.uuidString):\(program.channelEPGID)"
            localEPGByKey[key, default: []].append(program.toSnapshot())
        }

        let eventsByID = Dictionary(uniqueKeysWithValues: sportsEvents.map { ($0.id, $0) })
        var eventsByChannelID: [String: [SportsEvent]] = [:]
        for (eventID, matches) in matchedChannelsByEventID {
            guard let event = eventsByID[eventID] else { continue }
            for matched in matches {
                eventsByChannelID[matched.channel.id, default: []].append(event)
            }
        }

        struct PreparedFavorite {
            let item: ChannelBrowserItem
            let streamID: Int
            let server: ServerSummary?
            let normalizedName: String
            let canonicalNetworkID: String?
            let epgChannelID: String
            let resolvedEPGChannelID: String
            let matchedEvents: [SportsEvent]
            let localGuidePrograms: [GuideProgram]
        }

        let prepared: [PreparedFavorite] = channels.map { channel in
            let server = serversByID[channel.serverID]
            let categoryKey = "\(channel.serverID.uuidString):\(channel.categoryID)"
            let localGuidePrograms = ChannelScheduleMatcher.localEPGPrograms(
                serverID: channel.serverID,
                epgChannelID: channel.epgChannelID,
                resolvedEPGChannelID: channel.resolvedEPGChannelID,
                normalizedName: channel.normalizedName,
                region: channel.region,
                in: localEPGByKey
            ).map { $0.toGuideProgram(channelID: channel.id) }

            let browserItem = ChannelBrowserItem(
                id: channel.id,
                serverID: channel.serverID,
                serverName: server?.name ?? "Xtream Server",
                serverColorToken: server?.colorToken ?? .blue,
                name: channel.name,
                categoryID: channel.categoryID,
                categoryKey: categoryKey,
                categoryName: channel.categoryName,
                epgChannelID: channel.epgChannelID,
                iconURL: channel.iconURL,
                region: channel.region,
                resolutionLabel: channel.resolutionTier.badgeLabel,
                fpsLabel: channel.fpsHint.map { "\($0)fps" },
                isAdult: false,
                isFavorite: channel.isFavorite,
                searchableText: ""
            )
            return PreparedFavorite(
                item: browserItem,
                streamID: channel.streamID,
                server: server,
                normalizedName: channel.normalizedName,
                canonicalNetworkID: channel.canonicalNetworkID,
                epgChannelID: channel.epgChannelID,
                resolvedEPGChannelID: channel.resolvedEPGChannelID,
                matchedEvents: eventsByChannelID[channel.id] ?? [],
                localGuidePrograms: localGuidePrograms
            )
        }

        func buildRows() -> [FavoriteGuideRowData] {
            prepared.map { entry in
                let sourceEPG = entry.localGuidePrograms.isEmpty
                    ? (epgCacheByChannelID[entry.item.id]?.programs ?? [])
                    : entry.localGuidePrograms
                let heyWhatsOnPrograms: [GuideProgram] = if let match = ChannelScheduleMatcher.match(
                    epgChannelID: entry.epgChannelID,
                    resolvedEPGChannelID: entry.resolvedEPGChannelID,
                    normalizedName: entry.normalizedName,
                    canonicalNetworkID: entry.canonicalNetworkID,
                    region: entry.item.region,
                    against: heyWhatsOnSchedules
                ) {
                    match.schedule.programs.map { $0.toGuideProgram(channelID: entry.item.id, sourcePrefix: "hwo") }
                } else {
                    []
                }
                let merged = Self.mergePrograms(
                    epgPrograms: sourceEPG,
                    heyWhatsOnPrograms: heyWhatsOnPrograms,
                    matchedEvents: entry.matchedEvents,
                    channelID: entry.item.id,
                    windowStart: windowStart,
                    windowEnd: windowEnd
                )
                return FavoriteGuideRowData(
                    id: entry.item.id,
                    channel: entry.item,
                    streamID: entry.streamID,
                    programs: merged
                )
            }
        }

        rows = buildRows()

        let staleEntries: [PreparedFavorite] = prepared.filter { entry in
            guard let server = entry.server, server.sourceKind == .xtream else { return false }
            if forceRefreshEPG {
                return true
            }
            if !entry.localGuidePrograms.isEmpty {
                return false
            }
            guard let cached = epgCacheByChannelID[entry.item.id] else { return true }
            return now.timeIntervalSince(cached.fetchedAt) > Self.epgRefreshInterval
        }

        let needsHeyWhatsOn = fetchHeyWhatsOnSchedules != nil && (
            forceRefreshEPG || prepared.contains { $0.localGuidePrograms.isEmpty }
        )

        guard needsHeyWhatsOn || !staleEntries.isEmpty else {
            isRefreshingEPG = false
            return
        }

        var seenRegions = Set<BroadcastRegion>()
        var heyWhatsOnRegions: [BroadcastRegion] = []
        var hasUntaggedRegion = false
        for entry in prepared {
            let region = entry.item.region
            if BroadcastRegion.priorityRegions.contains(region) {
                if seenRegions.insert(region).inserted {
                    heyWhatsOnRegions.append(region)
                }
            } else {
                hasUntaggedRegion = true
            }
        }
        if hasUntaggedRegion || heyWhatsOnRegions.isEmpty {
            for region in preferredRegions where BroadcastRegion.priorityRegions.contains(region) {
                if seenRegions.insert(region).inserted {
                    heyWhatsOnRegions.append(region)
                }
            }
        }

        isRefreshingEPG = true
        defer {
            if generation == refreshGeneration {
                isRefreshingEPG = false
            }
        }

        let client = xtreamClient
        async let shortEPGTask: [(String, [GuideProgram])] = {
            guard !staleEntries.isEmpty else { return [] }
            return await withTaskGroup(of: (String, [GuideProgram]).self) { group in
                var iterator = staleEntries.makeIterator()
                var activeCount = 0

                while activeCount < Self.maxConcurrentEPGRequests, let next = iterator.next(), let server = next.server {
                    activeCount += 1
                    let channelID = next.item.id
                    let streamID = next.streamID
                    group.addTask {
                        let fetched = (try? await client.fetchShortEPG(
                            baseURL: server.baseURL,
                            username: server.username,
                            password: server.password,
                            userAgent: server.userAgent,
                            streamID: streamID,
                            channelID: channelID
                        )) ?? []
                        return (channelID, fetched)
                    }
                }

                var collected: [(String, [GuideProgram])] = []
                while let pair = await group.next() {
                    collected.append(pair)
                    if !Task.isCancelled, let next = iterator.next(), let server = next.server {
                        let channelID = next.item.id
                        let streamID = next.streamID
                        group.addTask {
                            let fetched = (try? await client.fetchShortEPG(
                                baseURL: server.baseURL,
                                username: server.username,
                                password: server.password,
                                userAgent: server.userAgent,
                                streamID: streamID,
                                channelID: channelID
                            )) ?? []
                            return (channelID, fetched)
                        }
                    }
                }
                return collected
            }
        }()

        let fetchedHeyWhatsOn: [HeyWhatsOnChannelSchedule]?
        if needsHeyWhatsOn, let fetchHeyWhatsOnSchedules {
            fetchedHeyWhatsOn = await fetchHeyWhatsOnSchedules(heyWhatsOnRegions, forceRefreshEPG)
        } else {
            fetchedHeyWhatsOn = nil
        }

        let results = await shortEPGTask

        guard !Task.isCancelled, generation == refreshGeneration else { return }

        if let fetchedHeyWhatsOn, !fetchedHeyWhatsOn.isEmpty {
            heyWhatsOnSchedules = HeyWhatsOnClient.mergeChannelSchedules([
                forceRefreshEPG ? [] : heyWhatsOnSchedules,
                fetchedHeyWhatsOn
            ])
        }

        let fetchedAt = Date.now
        for (channelID, programs) in results {
            epgCacheByChannelID[channelID] = (fetchedAt: fetchedAt, programs: programs)
        }
        rows = buildRows()
    }

    static func mergePrograms(
        epgPrograms: [GuideProgram],
        heyWhatsOnPrograms: [GuideProgram] = [],
        matchedEvents: [SportsEvent],
        channelID: String,
        windowStart: Date,
        windowEnd: Date
    ) -> [GuideProgram] {
        let overlappingEPG = epgPrograms.filter { $0.endAt > windowStart && $0.startAt < windowEnd }
        if !overlappingEPG.isEmpty {
            return resolveOverlaps(overlappingEPG)
        }

        let overlappingHeyWhatsOn = heyWhatsOnPrograms.filter { $0.endAt > windowStart && $0.startAt < windowEnd }
        if !overlappingHeyWhatsOn.isEmpty {
            return resolveOverlaps(overlappingHeyWhatsOn)
        }

        var seenEventIDs = Set<String>()
        var eventPrograms: [GuideProgram] = []
        for event in matchedEvents {
            guard seenEventIDs.insert(event.id).inserted,
                  event.endAt > windowStart && event.startAt < windowEnd else {
                continue
            }
            eventPrograms.append(
                GuideProgram(
                    id: "\(channelID):sport:\(event.id)",
                    channelID: channelID,
                    title: event.displayTitle,
                    subtitle: event.competitionLabel,
                    descriptionText: event.description,
                    startAt: event.startAt,
                    endAt: event.endAt,
                    isFromSportsFeed: true
                )
            )
        }
        return resolveOverlaps(eventPrograms)
    }

    private static func resolveOverlaps(_ programs: [GuideProgram]) -> [GuideProgram] {
        let sorted = programs.sorted {
            if $0.startAt != $1.startAt {
                return $0.startAt < $1.startAt
            }
            return $0.endAt < $1.endAt
        }

        var result: [GuideProgram] = []
        result.reserveCapacity(sorted.count)
        var previousEnd: Date?

        for program in sorted {
            let effectiveStart = if let previousEnd, program.startAt < previousEnd {
                previousEnd
            } else {
                program.startAt
            }
            guard program.endAt > effectiveStart else { continue }

            let adjusted = GuideProgram(
                id: program.id,
                channelID: program.channelID,
                title: program.title,
                subtitle: program.subtitle,
                descriptionText: program.descriptionText,
                startAt: effectiveStart,
                endAt: program.endAt,
                isFromSportsFeed: program.isFromSportsFeed
            )
            result.append(adjusted)
            previousEnd = adjusted.endAt
        }

        return result
    }
}
