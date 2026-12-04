import Foundation
import Observation

@Observable
@MainActor
final class SportsGridStore {
    private let feedClient: HeyWhatsOnClient
    private let matcher = EventChannelMatcher()

    var events: [SportsEvent] = []
    var feedGeneratedAt: Date?
    var matchedChannelsByEventID: [String: [MatchedChannel]] = [:]
    private(set) var heyWhatsOnChannelSchedules: [HeyWhatsOnChannelSchedule] = []
    private(set) var lastRefreshedAt: Date?
    var isLoading = false
    var errorMessage: String?
    private(set) var isMatchingChannels = false
    private(set) var isMatchingUpcomingChannels = false
    private(set) var hasCompletedInitialMatch = false
    private(set) var resolvedEventIDs: Set<String> = []

    var isResolvingChannels: Bool {
        isMatchingChannels || isMatchingUpcomingChannels || !hasCompletedInitialMatch
    }

    func isResolvingChannels(for eventID: String) -> Bool {
        guard isResolvingChannels else { return false }
        return !resolvedEventIDs.contains(eventID)
    }

    private var baseEditorsPicks: [SportsEvent] = []
    private var basePremiumEvents: [SportsEvent] = []
    private var hasLoadedRemoteAliases = false
    @ObservationIgnored private var lastAutoRefreshFailureAt: Date?
    @ObservationIgnored private var matchGeneration = 0
    @ObservationIgnored private var upcomingMatchTask: Task<Void, Never>?

    init(feedClient: HeyWhatsOnClient = HeyWhatsOnClient()) {
        self.feedClient = feedClient
    }

    func refreshFeed(
        forceRefresh: Bool,
        channels: [LiveChannelSnapshot],
        serversByID: [UUID: ServerSummary],
        preferredRegions: [BroadcastRegion],
        epgProgramsByKey: [String: [EPGProgramSnapshot]] = [:],
        prioritizeLiveEvents: Bool = false,
        homeFilter: HomeFeedFilter = .all,
        now: Date = .now
    ) async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            async let aliasesTask = feedClient.fetchChannelAliases(forceRefresh: forceRefresh)
            async let liveSportsTask = feedClient.fetchLiveSportsFeed(forceRefresh: forceRefresh)
            async let picksOutcome = fetchPicksSafely(forceRefresh: forceRefresh)

            let (aliases, liveSports, picksResult) = await (aliasesTask, liveSportsTask, picksOutcome)
            if !aliases.isEmpty {
                NetworkAliasRegistry.installRemoteAliases(aliases)
                hasLoadedRemoteAliases = true
            }

            if let liveSports, !liveSports.events.isEmpty {
                let picks = try? picksResult.get()
                baseEditorsPicks = picks?.events ?? []
                basePremiumEvents = liveSports.events
                feedGeneratedAt = liveSports.generatedAt ?? picks?.generatedAt
            } else {
                let result = try picksResult.get()
                let premium = await feedClient.fetchPremiumSportsEvents(
                    for: preferredRegions,
                    forceRefresh: forceRefresh
                )
                baseEditorsPicks = result.events
                basePremiumEvents = premium
                feedGeneratedAt = result.generatedAt
            }

            await rematchChannels(
                channels: channels,
                serversByID: serversByID,
                preferredRegions: preferredRegions,
                epgProgramsByKey: epgProgramsByKey,
                prioritizeLiveEvents: prioritizeLiveEvents,
                homeFilter: homeFilter,
                now: now
            )
            lastRefreshedAt = .now
            lastAutoRefreshFailureAt = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @discardableResult
    func refreshFeedIfStale(
        policy: AutoRefreshPolicy = AutoRefreshPolicy(),
        now: Date = .now,
        channels: [LiveChannelSnapshot],
        serversByID: [UUID: ServerSummary],
        preferredRegions: [BroadcastRegion],
        epgProgramsByKey: [String: [EPGProgramSnapshot]] = [:]
    ) async -> Bool {
        guard !isLoading else { return false }
        if let lastFailure = lastAutoRefreshFailureAt {
            let elapsed = now.timeIntervalSince(lastFailure)
            if elapsed >= 0 && elapsed < 60 && !events.isEmpty {
                return false
            }
        }
        guard policy.shouldRefreshSportsFeed(lastRefreshedAt: lastRefreshedAt, now: now) else {
            return false
        }

        await refreshFeed(
            forceRefresh: false,
            channels: channels,
            serversByID: serversByID,
            preferredRegions: preferredRegions,
            epgProgramsByKey: epgProgramsByKey
        )

        if errorMessage != nil {
            lastAutoRefreshFailureAt = now
            return false
        }
        return true
    }

    private func fetchPicksSafely(forceRefresh: Bool) async -> Result<SportsFeedResult, any Error> {
        do {
            return .success(try await feedClient.fetchSportsFeed(forceRefresh: forceRefresh))
        } catch {
            return .failure(error)
        }
    }

    func rematchChannels(
        channels: [LiveChannelSnapshot],
        serversByID: [UUID: ServerSummary],
        preferredRegions: [BroadcastRegion],
        epgProgramsByKey: [String: [EPGProgramSnapshot]] = [:],
        prioritizeLiveEvents: Bool = false,
        homeFilter: HomeFeedFilter = .all,
        now: Date = .now
    ) async {
        matchGeneration += 1
        let generation = matchGeneration
        upcomingMatchTask?.cancel()
        upcomingMatchTask = nil
        isMatchingUpcomingChannels = false
        isMatchingChannels = true

        let resolvedChannels = resolveChannels(channels)
        let aggregated = SportsEventAggregator.aggregate(
            editorsPicks: baseEditorsPicks,
            premiumEvents: basePremiumEvents,
            ppvEvents: []
        )
        events = aggregated

        if aggregated.isEmpty || resolvedChannels.isEmpty {
            guard matchGeneration == generation else { return }
            matchedChannelsByEventID = [:]
            resolvedEventIDs = Set(aggregated.map(\.id))
            isMatchingChannels = false
            hasCompletedInitialMatch = true
            return
        }

        if prioritizeLiveEvents {
            let liveSectionEvents = aggregated.filter {
                $0.isLive(at: now) && matchesHomeFilter($0, filter: homeFilter)
            }
            if !liveSectionEvents.isEmpty {
                let liveEventIDs = Set(liveSectionEvents.map(\.id))
                let remainingEvents = aggregated.filter { !liveEventIDs.contains($0.id) }
                if !remainingEvents.isEmpty {
                    let liveComputed = await matcher.match(
                        events: liveSectionEvents,
                        channels: resolvedChannels,
                        serversByID: serversByID,
                        preferredRegions: preferredRegions,
                        epgProgramsByKey: epgProgramsByKey
                    )
                    guard matchGeneration == generation else { return }
                    guard !Task.isCancelled else {
                        isMatchingChannels = false
                        return
                    }

                    matchedChannelsByEventID = liveComputed
                    resolvedEventIDs = liveEventIDs
                    isMatchingChannels = false
                    isMatchingUpcomingChannels = true

                    upcomingMatchTask = Task(priority: .utility) { [weak self] in
                        await Task.yield()
                        guard !Task.isCancelled, let self, self.matchGeneration == generation else { return }
                        defer {
                            if self.matchGeneration == generation {
                                self.isMatchingUpcomingChannels = false
                                self.upcomingMatchTask = nil
                            }
                        }

                        let remainingComputed = await self.matcher.match(
                            events: remainingEvents,
                            channels: resolvedChannels,
                            serversByID: serversByID,
                            preferredRegions: preferredRegions,
                            epgProgramsByKey: epgProgramsByKey
                        )
                        guard !Task.isCancelled, self.matchGeneration == generation else { return }

                        var merged = self.matchedChannelsByEventID
                        for (eventID, matched) in remainingComputed {
                            merged[eventID] = matched
                        }
                        self.matchedChannelsByEventID = merged
                        self.resolvedEventIDs.formUnion(remainingEvents.map(\.id))
                        self.hasCompletedInitialMatch = true
                    }
                    return
                }
            }
        }

        let computed = await matcher.match(
            events: aggregated,
            channels: resolvedChannels,
            serversByID: serversByID,
            preferredRegions: preferredRegions,
            epgProgramsByKey: epgProgramsByKey
        )
        guard matchGeneration == generation else { return }
        guard !Task.isCancelled else {
            isMatchingChannels = false
            return
        }

        matchedChannelsByEventID = computed
        resolvedEventIDs = Set(aggregated.map(\.id))
        isMatchingChannels = false
        hasCompletedInitialMatch = true
    }

    func waitForPendingUpcomingMatch() async {
        await upcomingMatchTask?.value
    }

    private func resolveChannels(_ channels: [LiveChannelSnapshot]) -> [LiveChannelSnapshot] {
        channels.map { channel -> LiveChannelSnapshot in
            guard channel.canonicalNetworkID == nil,
                  let resolvedID = NetworkAliasRegistry.resolve(
                      cleanedName: channel.normalizedName,
                      region: channel.region
                  ) else {
                return channel
            }
            return LiveChannelSnapshot(
                id: channel.id,
                serverID: channel.serverID,
                streamID: channel.streamID,
                name: channel.name,
                normalizedName: channel.normalizedName,
                canonicalNetworkID: resolvedID,
                region: channel.region,
                resolutionTier: channel.resolutionTier,
                fpsHint: channel.fpsHint,
                isRaw: channel.isRaw,
                isBackup: channel.isBackup,
                isEventChannel: channel.isEventChannel,
                categoryID: channel.categoryID,
                categoryName: channel.categoryName,
                epgChannelID: channel.epgChannelID,
                iconURL: channel.iconURL,
                isFavorite: channel.isFavorite,
                directStreamURL: channel.directStreamURL,
                streamUserAgent: channel.streamUserAgent,
                resolvedEPGChannelID: channel.resolvedEPGChannelID
            )
        }
    }

    private func matchesHomeFilter(_ event: SportsEvent, filter: HomeFeedFilter) -> Bool {
        switch filter {
        case .editorsPicks:
            event.isEditorsPick
        case .all:
            true
        case .sport(let sportFilter):
            event.sportCategoryLabel == sportFilter
        }
    }

    func matchedChannels(for eventID: String) -> [MatchedChannel] {
        matchedChannelsByEventID[eventID] ?? []
    }

    func loadChannelSchedules(
        for regions: [BroadcastRegion],
        forceRefresh: Bool = false
    ) async -> [HeyWhatsOnChannelSchedule] {
        if forceRefresh || !hasLoadedRemoteAliases {
            let aliases = await feedClient.fetchChannelAliases(forceRefresh: forceRefresh)
            if !aliases.isEmpty {
                NetworkAliasRegistry.installRemoteAliases(aliases)
                hasLoadedRemoteAliases = true
            }
        }
        let schedules = await feedClient.fetchChannelSchedules(
            for: regions,
            forceRefresh: forceRefresh
        )
        if !schedules.isEmpty || forceRefresh {
            heyWhatsOnChannelSchedules = HeyWhatsOnClient.mergeChannelSchedules([
                forceRefresh ? [] : heyWhatsOnChannelSchedules,
                schedules
            ])
        }
        return heyWhatsOnChannelSchedules
    }

    func matchedChannelSchedule(for channel: LiveChannelSnapshot) -> ChannelScheduleMatch? {
        ChannelScheduleMatcher.match(channel: channel, against: heyWhatsOnChannelSchedules)
    }

    func editorsPicksCount(at now: Date, watchableOnly: Bool) -> Int {
        visibleEvents(at: now, filter: .editorsPicks, watchableOnly: watchableOnly, searchText: "").count
    }

    func allVisibleEventsCount(at now: Date, watchableOnly: Bool) -> Int {
        visibleEvents(at: now, filter: .all, watchableOnly: watchableOnly, searchText: "").count
    }

    func sportFilterCounts(at now: Date, watchableOnly: Bool) -> [(sport: String, count: Int)] {
        let activeEvents = visibleEvents(at: now, filter: .all, watchableOnly: watchableOnly, searchText: "")
        var counts: [String: Int] = [:]
        for event in activeEvents {
            guard event.sportCategoryLabel != "PPV" else { continue }
            counts[event.sportCategoryLabel, default: 0] += 1
        }
        return counts
            .map { (sport: $0.key, count: $0.value) }
            .sorted { lhs, rhs in
                if lhs.count != rhs.count {
                    return lhs.count > rhs.count
                }
                return lhs.sport < rhs.sport
            }
    }

    func liveNowEvents(
        at now: Date,
        filter: HomeFeedFilter,
        watchableOnly: Bool,
        searchText: String
    ) -> [SportsEvent] {
        visibleEvents(at: now, filter: filter, watchableOnly: watchableOnly, searchText: searchText)
            .filter { $0.isLive(at: now) }
    }

    func startingSoonEvents(
        at now: Date,
        filter: HomeFeedFilter,
        watchableOnly: Bool,
        searchText: String
    ) -> [SportsEvent] {
        visibleEvents(at: now, filter: filter, watchableOnly: watchableOnly, searchText: searchText)
            .filter { $0.isStartingSoon(at: now, withinHours: 3) }
    }

    func laterEvents(
        at now: Date,
        filter: HomeFeedFilter,
        watchableOnly: Bool,
        searchText: String
    ) -> [SportsEvent] {
        visibleEvents(at: now, filter: filter, watchableOnly: watchableOnly, searchText: searchText)
            .filter { !$0.isLive(at: now) && !$0.isStartingSoon(at: now, withinHours: 3) && $0.isUpcoming(at: now) }
    }

    func otherLiveEvents(excluding eventID: String, at now: Date) -> [SportsEvent] {
        events.filter { $0.id != eventID && $0.isLive(at: now) }
    }

    private func visibleEvents(
        at now: Date,
        filter: HomeFeedFilter,
        watchableOnly: Bool,
        searchText: String
    ) -> [SportsEvent] {
        let trimmedQuery = searchText.trimmingCharacters(in: .whitespacesAndNewlines)

        return events.filter { event in
            guard event.endAt > now else { return false }

            switch filter {
            case .editorsPicks:
                if trimmedQuery.isEmpty && !event.isEditorsPick {
                    return false
                }
            case .all:
                break
            case .sport(let sportFilter):
                guard event.sportCategoryLabel == sportFilter else { return false }
            }

            if watchableOnly && matchedChannels(for: event.id).isEmpty {
                return false
            }

            if !trimmedQuery.isEmpty {
                let titleHit = event.title.localizedStandardContains(trimmedQuery)
                let compHit = event.competition?.localizedStandardContains(trimmedQuery) ?? false
                let sportHit = event.sportType?.localizedStandardContains(trimmedQuery) ?? false
                let broadcastHit = event.broadcasts.contains { $0.channelName.localizedStandardContains(trimmedQuery) }
                guard titleHit || compHit || sportHit || broadcastHit else {
                    return false
                }
            }

            return true
        }
    }
}
