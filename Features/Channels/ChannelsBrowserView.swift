import SwiftData
import SwiftUI

struct ChannelsBrowserView: View {
    private static var defaultBrowserPageSize: Int {
        #if os(tvOS)
        100
        #else
        ChannelsBrowserViewModel.defaultPageSize
        #endif
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.modelContext) private var modelContext
    @Environment(AppStore.self) private var appStore
    @Environment(ServerStore.self) private var serverStore
    @Environment(SportsGridStore.self) private var sportsGridStore
    @Environment(PlayerStore.self) private var playerStore

    @Query(sort: \XtreamServer.createdAt) private var servers: [XtreamServer]

    @State private var viewModel = ChannelsBrowserViewModel(pageSize: defaultBrowserPageSize)
    @State private var searchText = ""
    #if os(tvOS)
    @State private var tvSession: TVChannelSession?
    @State private var liveProgramsByChannelID: [String: LiveProgramSummary] = [:]
    @State private var cachedLocalEPG: (epgRevision: Int, minuteBucket: Int, map: [String: [EPGProgramSnapshot]])?
    @State private var currentTime = Date.now
    @State private var epgRefreshTick = 0
    #else
    @State private var isSearchPresented = false
    @State private var playingItem: ChannelBrowserItem?
    @State private var inlineDrawerChannels: [MatchedChannel] = []
    @State private var isInlineSurfaceSuppressed = false
    @State private var pipHandoffTask: Task<Void, Never>?
    @State private var fullscreenController = FullscreenPresentationController()
    #endif
    @State private var inspectedChannel: LiveChannel?

    private var serversByID: [UUID: XtreamServer] {
        Dictionary(uniqueKeysWithValues: servers.map { ($0.id, $0) })
    }

    private var activePlayingChannelID: String? {
        #if os(tvOS)
        nil
        #else
        playingItem?.id
        #endif
    }

    #if !os(tvOS)
    private var usesRegularWidthMetrics: Bool {
        horizontalSizeClass == .regular
    }

    private var ownsInlinePlayback: Bool {
        guard let playingItem else { return false }
        return playerStore.restoreDestination == .channels(channelID: playingItem.id)
    }

    private var activeInlineSubtitle: String? {
        guard let playingItem else { return nil }
        return playingItem.categoryName.isEmpty
            ? playingItem.serverName
            : "\(playingItem.serverName) · \(playingItem.categoryName)"
    }

    private var activeDrawerChannels: [MatchedChannel] {
        guard let playingItem else { return [] }
        return inlineDrawerChannels.isEmpty
            ? fallbackDrawerChannels(for: playingItem.id)
            : inlineDrawerChannels
    }
    #endif

    private var shouldLoadCatalog: Bool {
        #if os(tvOS)
        true
        #else
        appStore.selectedTab == .channels
        #endif
    }

    private var catalogLoadTrigger: String {
        "\(serverStore.catalogRevision)|\(serverStore.epgRevision)|\(shouldLoadCatalog)"
    }

    private var listScrollResetToken: String {
        "\(viewModel.selectedServerID?.uuidString ?? "all")|\(viewModel.scope.id)"
    }

    #if os(tvOS)
    private var tvEPGTrigger: String {
        let firstID = viewModel.displayedItems.first?.id ?? ""
        let lastID = viewModel.displayedItems.last?.id ?? ""
        return "\(serverStore.catalogRevision)|\(serverStore.epgRevision)|\(sportsGridStore.matchRevision)|\(viewModel.displayedItems.count)|\(firstID)|\(lastID)|\(epgRefreshTick)"
    }
    #endif

    var body: some View {
        #if os(tvOS)
        NavigationStack {
            browserContent
                .tvPinTopTabBar()
                .toolbar(.hidden, for: .navigationBar)
        }
        #else
        browserContent
        #endif
    }

    private var browserContent: some View {
        VStack(spacing: 0) {
            #if !os(tvOS)
            EditorialScreenHeader(title: "Channels") {
                if !servers.isEmpty {
                    EditorialHeaderIconButton(
                        title: "Search Channels",
                        systemImage: "magnifyingglass",
                        isActive: isSearchPresented || !searchText.isEmpty,
                        action: toggleSearch
                    )
                }
            } filterBar: {
                if !servers.isEmpty {
                    if isSearchPresented || !searchText.isEmpty {
                        EditorialSearchBar(
                            text: $searchText,
                            prompt: "Search channels, categories, EPG",
                            isPresented: $isSearchPresented
                        )
                    }

                    ChannelFilterBar(
                        serverOptions: viewModel.serverOptions,
                        selectedServerID: viewModel.selectedServerID,
                        scope: viewModel.scope,
                        visibleCount: viewModel.visibleCount,
                        categoryOptions: viewModel.categoryOptions,
                        onSelectServer: viewModel.updateServer,
                        onSelectScope: viewModel.updateScope
                    )
                }
            }
            #endif

            Group {
                if servers.isEmpty {
                    ContentUnavailableView {
                        Label("No Xtream Servers", systemImage: "tv")
                    } description: {
                        Text("Add an Xtream server in Settings to browse your live channels.")
                    } actions: {
                        Button("Go to Settings") {
                            appStore.selectedTab = .settings
                        }
                        .buttonStyle(.borderedProminent)
                    }
                } else {
                    #if os(tvOS)
                    let listSpacing: CGFloat = 10
                    #else
                    let listSpacing: CGFloat = 0
                    #endif

                    VStack(spacing: listSpacing) {
                        #if os(tvOS)
                        TVChannelsFilterBar(
                            serverOptions: viewModel.serverOptions,
                            selectedServerID: viewModel.selectedServerID,
                            scope: viewModel.scope,
                            visibleCount: viewModel.visibleCount,
                            categoryOptions: viewModel.categoryOptions,
                            onSelectServer: viewModel.updateServer,
                            onSelectScope: viewModel.updateScope,
                            onOpenSearch: { appStore.selectedTab = .search }
                        )
                        #else
                        if let playingItem, !isInlineSurfaceSuppressed {
                            ChannelInlinePlayerBar(
                                channel: playingItem,
                                subtitle: activeInlineSubtitle,
                                channels: activeDrawerChannels,
                                isRegularWidth: usesRegularWidthMetrics,
                                ownsActivePlayback: ownsInlinePlayback,
                                onSelectChannel: selectMatchedChannel,
                                onToggleFavorite: toggleFavoriteFromDrawer,
                                onRetry: retryInlinePlayback,
                                onNextChannel: playNextChannel,
                                onClose: stopInlinePlayback,
                                onEnterFullscreen: {
                                    fullscreenController.enterFullscreen(playerStore: playerStore, isManual: true)
                                },
                                onOpenSettings: {
                                    appStore.selectedTab = .settings
                                }
                            )
                        }
                        #endif

                        if viewModel.displayedItems.isEmpty {
                            if viewModel.isLoading {
                                ProgressView("Loading channels...")
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                            } else if !searchText.isEmpty {
                                ContentUnavailableView.search(text: searchText)
                            } else {
                                ContentUnavailableView {
                                    Label("No Channels in Filter", systemImage: "line.3.horizontal.decrease.circle")
                                } description: {
                                    Text("No channels match this filter.")
                                }
                            }
                        } else {
                            ChannelBrowserListView(
                                items: viewModel.displayedItems,
                                playingChannelID: activePlayingChannelID,
                                scrollResetToken: listScrollResetToken,
                                currentProgramsByChannelID: tvCurrentProgramsByChannelID,
                                now: tvCurrentTime,
                                onPlay: { item in
                                    #if os(tvOS)
                                    tvSession = TVChannelSession.build(
                                        initialChannelID: item.id,
                                        orderedChannelIDs: viewModel.windowChannelIDs(around: item.id),
                                        contextTitle: viewModel.playbackContextTitle,
                                        modelContext: modelContext,
                                        serversByID: serversByID
                                    )
                                    #else
                                    playBrowserItem(item)
                                    #endif
                                },
                                onInspect: { item in
                                    inspectedChannel = fetchChannel(id: item.id)
                                },
                                onToggleFavorite: { item in
                                    let nextFavorite = !item.isFavorite
                                    viewModel.applyFavorite(channelID: item.id, isFavorite: nextFavorite)
                                    serverStore.toggleFavorite(channelID: item.id, modelContext: modelContext)
                                    #if !os(tvOS)
                                    syncFavoriteState(channelID: item.id, isFavorite: nextFavorite)
                                    #endif
                                },
                                onRowAppear: { id in
                                    viewModel.loadMoreIfNeeded(currentItemID: id)
                                }
                            )
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Theme.canvasBackground)
        #if !os(tvOS)
        .animation(.snappy(duration: 0.2), value: isSearchPresented)
        #endif
        .task(id: catalogLoadTrigger) {
            guard shouldLoadCatalog else { return }
            #if os(tvOS)
            let includeSearchText = false
            #else
            let includeSearchText = true
            #endif
            await viewModel.loadIfNeeded(
                from: modelContext,
                catalogRevision: serverStore.catalogRevision,
                epgRevision: serverStore.epgRevision,
                showAdultContent: appStore.showAdultContent,
                includeSearchText: includeSearchText
            )
        }
        #if os(tvOS)
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                guard !Task.isCancelled else { break }
                currentTime = .now
                epgRefreshTick &+= 1
            }
        }
        .task(id: tvEPGTrigger) {
            await resolveDisplayedLivePrograms()
        }
        #endif
        .task(id: searchText) {
            if !searchText.isEmpty {
                try? await Task.sleep(for: .milliseconds(120))
                guard !Task.isCancelled else { return }
            }
            viewModel.updateSearchQuery(searchText)
        }
        .onChange(of: appStore.showAdultContent) {
            viewModel.updateShowAdultContent(appStore.showAdultContent)
        }
        .onChange(of: serverStore.favoritesRevision) {
            if let change = serverStore.lastFavoriteChange {
                viewModel.applyFavorite(channelID: change.channelID, isFavorite: change.isFavorite)
                #if !os(tvOS)
                syncFavoriteState(channelID: change.channelID, isFavorite: change.isFavorite)
                #endif
            }
        }
        #if os(tvOS)
        .fullScreenCover(item: $tvSession) { session in
            TVDirectChannelPlayerView(
                session: session,
                serversByID: serversByID.mapValues { $0.toSummary() },
                onFavoriteToggled: { channelID, isFavorite in
                    viewModel.applyFavorite(channelID: channelID, isFavorite: isFavorite)
                },
                onDismiss: { tvSession = nil }
            )
        }
        #else
        .onChange(of: appStore.selectedTab) { oldTab, newTab in
            handleTabChange(from: oldTab, to: newTab)
        }
        .onChange(of: playerStore.activeChannel?.id) {
            syncInlineStateWithPlayerStore()
        }
        .onChange(of: playerStore.playbackState) {
            syncInlineStateWithPlayerStore()
        }
        .onChange(of: playerStore.isDetachedAudioActive) {
            syncInlineStateWithPlayerStore()
        }
        .fullscreenPlaybackPresentation(
            controller: fullscreenController,
            ownsActivePlayback: ownsInlinePlayback,
            channels: activeDrawerChannels,
            eventTitle: activeInlineSubtitle,
            competitionLabel: playingItem?.name,
            onSelectChannel: selectMatchedChannel,
            onToggleFavorite: toggleFavoriteFromDrawer,
            onRetry: retryInlinePlayback,
            onNextChannel: playNextChannel
        )
        #endif
        .sheet(item: $inspectedChannel) { channel in
            ChannelInspectorSheet(
                channel: channel,
                serverName: serversByID[channel.serverID]?.name ?? "Xtream Server"
            )
        }
    }

    private func fetchChannel(id channelID: String) -> LiveChannel? {
        var descriptor = FetchDescriptor<LiveChannel>(
            predicate: #Predicate { $0.id == channelID }
        )
        descriptor.fetchLimit = 1
        return try? modelContext.fetch(descriptor).first
    }

    #if os(tvOS)
    private var tvCurrentProgramsByChannelID: [String: LiveProgramSummary] {
        liveProgramsByChannelID
    }

    private var tvCurrentTime: Date {
        currentTime
    }

    private func resolveDisplayedLivePrograms() async {
        let items = viewModel.displayedItems
        guard !items.isEmpty else {
            liveProgramsByChannelID = [:]
            return
        }
        let now = Date.now
        currentTime = now
        let epgRevision = serverStore.epgRevision
        let minuteBucket = Int(now.timeIntervalSince1970 / 60)

        let localEPGByKey: [String: [EPGProgramSnapshot]]
        if let cachedLocalEPG,
           cachedLocalEPG.epgRevision == epgRevision,
           cachedLocalEPG.minuteBucket == minuteBucket {
            localEPGByKey = cachedLocalEPG.map
        } else {
            if modelContext.hasChanges {
                try? modelContext.save()
            }
            let fetched = await LiveEPGResolver.fetchLiveLocalEPGByKeyAsync(
                from: modelContext.container,
                at: now
            )
            guard !Task.isCancelled else { return }
            cachedLocalEPG = (epgRevision: epgRevision, minuteBucket: minuteBucket, map: fetched)
            localEPGByKey = fetched
        }

        let liveEventsByChannelID = LiveEPGResolver.liveSportsEventsByChannelID(
            events: sportsGridStore.events,
            matchedChannelsByEventID: sportsGridStore.matchedChannelsByEventID,
            at: now
        )
        let schedulesSnapshot = sportsGridStore.heyWhatsOnChannelSchedules
        let initial = await LiveEPGResolver.resolveCurrentProgramsAsync(
            for: items,
            localEPGByKey: localEPGByKey,
            heyWhatsOnSchedules: schedulesSnapshot,
            liveEventsByChannelID: liveEventsByChannelID,
            at: now
        )
        guard !Task.isCancelled else { return }
        liveProgramsByChannelID = initial

        let hasUnmatchedItems = items.contains { initial[$0.id] == nil }
        if hasUnmatchedItems && sportsGridStore.heyWhatsOnChannelSchedules.isEmpty {
            let targetRegions = LiveEPGResolver.targetRegions(
                for: items.map(\.region),
                preferredRegions: appStore.preferredRegions
            )
            let schedules = await sportsGridStore.loadChannelSchedules(for: targetRegions)
            guard !Task.isCancelled, !schedules.isEmpty else { return }
            let updatedNow = Date.now
            currentTime = updatedNow
            let updated = await LiveEPGResolver.resolveCurrentProgramsAsync(
                for: viewModel.displayedItems,
                localEPGByKey: localEPGByKey,
                heyWhatsOnSchedules: schedules,
                liveEventsByChannelID: liveEventsByChannelID,
                at: updatedNow
            )
            guard !Task.isCancelled else { return }
            liveProgramsByChannelID = updated
        }
    }
    #else
    private var tvCurrentProgramsByChannelID: [String: LiveProgramSummary] {
        [:]
    }

    private var tvCurrentTime: Date {
        .now
    }
    #endif

    #if !os(tvOS)
    private func toggleSearch() {
        if isSearchPresented || !searchText.isEmpty {
            searchText = ""
            isSearchPresented = false
        } else {
            isSearchPresented = true
        }
    }

    private func fallbackDrawerChannels(for channelID: String) -> [MatchedChannel] {
        if let active = playerStore.activeChannel, active.channel.id == channelID {
            return [active]
        }
        return []
    }

    private func playBrowserItem(_ item: ChannelBrowserItem) {
        guard let channel = fetchChannel(id: item.id),
              let server = serversByID[channel.serverID] else {
            return
        }
        let matched = makeMatchedChannel(for: channel, server: server)
        let drawer = buildDrawerChannels(around: item, activeMatched: matched)
        startInlinePlayback(item: item, matched: matched, drawerChannels: drawer)
    }

    private func selectMatchedChannel(_ matched: MatchedChannel) {
        let item = viewModel.item(for: matched.channel.id) ?? makeBrowserItem(from: matched)
        let drawer = inlineDrawerChannels.contains(where: { $0.id == matched.id })
            ? inlineDrawerChannels
            : buildDrawerChannels(around: item, activeMatched: matched)
        startInlinePlayback(item: item, matched: matched, drawerChannels: drawer)
    }

    private func startInlinePlayback(
        item: ChannelBrowserItem,
        matched: MatchedChannel,
        drawerChannels: [MatchedChannel]
    ) {
        guard let server = serversByID[matched.channel.serverID] else { return }
        pipHandoffTask?.cancel()
        pipHandoffTask = nil
        isInlineSurfaceSuppressed = false
        setPlayingItem(item)
        inlineDrawerChannels = drawerChannels
        playerStore.zap(
            to: matched,
            server: server.toSummary(),
            engineType: appStore.preferredEngine,
            autoDeinterlace: appStore.hardwareDeinterlace,
            allowsPiP: appStore.backgroundPiPEnabled,
            restoreDestination: .channels(channelID: matched.channel.id)
        )
    }

    private func stopInlinePlayback() {
        pipHandoffTask?.cancel()
        pipHandoffTask = nil
        isInlineSurfaceSuppressed = false
        setPlayingItem(nil)
        inlineDrawerChannels = []
        playerStore.stop()
    }

    private func retryInlinePlayback() {
        playerStore.retryCurrentChannel(
            serversByID: serversByID.mapValues { $0.toSummary() },
            engineType: appStore.preferredEngine,
            autoDeinterlace: appStore.hardwareDeinterlace,
            allowsPiP: appStore.backgroundPiPEnabled
        )
    }

    private func playNextChannel() {
        let candidates = inlineDrawerChannels
        guard !candidates.isEmpty,
              let next = playerStore.healthTracker.nextHealthyChannel(
                  after: playerStore.activeChannel?.channel.id,
                  in: candidates
              ) else {
            return
        }
        selectMatchedChannel(next)
    }

    private func toggleFavoriteFromDrawer(_ matched: MatchedChannel) {
        let nextFavorite = !matched.channel.isFavorite
        viewModel.applyFavorite(channelID: matched.channel.id, isFavorite: nextFavorite)
        serverStore.toggleFavorite(channelID: matched.channel.id, modelContext: modelContext)
        syncFavoriteState(channelID: matched.channel.id, isFavorite: nextFavorite)
    }

    private func syncFavoriteState(channelID: String, isFavorite: Bool) {
        if var current = playingItem, current.id == channelID, current.isFavorite != isFavorite {
            current.isFavorite = isFavorite
            playingItem = current
        }
        if let index = inlineDrawerChannels.firstIndex(where: { $0.channel.id == channelID }),
           inlineDrawerChannels[index].channel.isFavorite != isFavorite {
            inlineDrawerChannels[index] = inlineDrawerChannels[index].withFavorite(isFavorite)
        }
        if let active = playerStore.activeChannel,
           active.channel.id == channelID,
           active.channel.isFavorite != isFavorite {
            playerStore.activeChannel = active.withFavorite(isFavorite)
        }
    }

    private func setPlayingItem(_ item: ChannelBrowserItem?) {
        if reduceMotion {
            playingItem = item
        } else {
            withAnimation(.snappy(duration: 0.25)) {
                playingItem = item
            }
        }
    }

    private func handleTabChange(from oldTab: AppTab, to newTab: AppTab) {
        if oldTab == .channels && newTab != .channels {
            guard let playingID = playingItem?.id,
                  playerStore.activeChannel?.channel.id == playingID,
                  playerStore.restoreDestination == .channels(channelID: playingID) else {
                return
            }

            pipHandoffTask?.cancel()
            pipHandoffTask = nil
            let startedPiP = playerStore.transitionToPiPOnScreenExit()
            if startedPiP {
                isInlineSurfaceSuppressed = true
            } else {
                setPlayingItem(nil)
                inlineDrawerChannels = []
                isInlineSurfaceSuppressed = false
            }
        } else if oldTab != .channels && newTab == .channels {
            pipHandoffTask?.cancel()
            pipHandoffTask = nil
            guard case .channels(let channelID) = playerStore.restoreDestination,
                  let active = playerStore.activeChannel,
                  active.channel.id == channelID,
                  playerStore.playbackState != .idle else {
                return
            }

            if playingItem?.id != channelID {
                let resolved = viewModel.item(for: channelID) ?? makeBrowserItem(from: active)
                setPlayingItem(resolved)
                if inlineDrawerChannels.isEmpty {
                    inlineDrawerChannels = [active]
                }
            }
            isInlineSurfaceSuppressed = false
            if playerStore.isDetachedAudioActive {
                playerStore.restoreFromDetachedAudio()
            }
            if playerStore.isPiPActive || playerStore.isStartingPiP {
                pipHandoffTask = Task {
                    try? await Task.sleep(for: .milliseconds(60))
                    guard !Task.isCancelled, appStore.selectedTab == .channels else { return }
                    playerStore.restoreFromPiPToInline()
                }
            }
        }
    }

    private func syncInlineStateWithPlayerStore() {
        guard let active = playerStore.activeChannel, playerStore.playbackState != .idle else {
            pipHandoffTask?.cancel()
            pipHandoffTask = nil
            setPlayingItem(nil)
            inlineDrawerChannels = []
            isInlineSurfaceSuppressed = false
            return
        }

        if case .channels(let channelID) = playerStore.restoreDestination,
           active.channel.id == channelID {
            if appStore.selectedTab == .channels && !playerStore.isDetachedAudioActive {
                if playingItem?.id != channelID {
                    let resolved = viewModel.item(for: channelID) ?? makeBrowserItem(from: active)
                    setPlayingItem(resolved)
                    if inlineDrawerChannels.isEmpty {
                        inlineDrawerChannels = [active]
                    }
                }
                isInlineSurfaceSuppressed = false
            }
        } else {
            pipHandoffTask?.cancel()
            pipHandoffTask = nil
            setPlayingItem(nil)
            inlineDrawerChannels = []
            isInlineSurfaceSuppressed = false
        }
    }

    private func buildDrawerChannels(
        around item: ChannelBrowserItem,
        activeMatched: MatchedChannel
    ) -> [MatchedChannel] {
        let sourceItems = viewModel.filteredItems
        let windowItems: [ChannelBrowserItem]
        if let index = sourceItems.firstIndex(where: { $0.id == item.id }) {
            let halfWindow = 20
            let start = max(0, index - halfWindow)
            let end = min(sourceItems.count, index + halfWindow)
            windowItems = Array(sourceItems[start..<end])
        } else {
            windowItems = [item]
        }

        let targetIDs = Array(Set(windowItems.map(\.id)))
        let descriptor = FetchDescriptor<LiveChannel>(
            predicate: #Predicate { targetIDs.contains($0.id) }
        )

        let fetchedChannels = (try? modelContext.fetch(descriptor)) ?? []
        var channelsByID: [String: LiveChannel] = [:]
        channelsByID.reserveCapacity(targetIDs.count)
        for fetched in fetchedChannels {
            channelsByID[fetched.id] = fetched
        }

        var matchedList = windowItems.compactMap { windowItem -> MatchedChannel? in
            if windowItem.id == activeMatched.channel.id {
                return activeMatched
            }
            guard let fetched = channelsByID[windowItem.id],
                  let server = serversByID[fetched.serverID] else {
                return nil
            }
            return makeMatchedChannel(for: fetched, server: server)
        }

        if !matchedList.contains(where: { $0.id == activeMatched.id }) {
            matchedList.insert(activeMatched, at: 0)
        }
        return matchedList
    }

    private func makeMatchedChannel(for channel: LiveChannel, server: XtreamServer) -> MatchedChannel {
        MatchedChannel(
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

    private func makeBrowserItem(from matched: MatchedChannel) -> ChannelBrowserItem {
        let snapshot = matched.channel
        return ChannelBrowserItem(
            id: snapshot.id,
            serverID: snapshot.serverID,
            serverName: matched.serverName,
            serverColorToken: matched.serverColorToken,
            name: snapshot.name,
            categoryID: snapshot.categoryID,
            categoryKey: "\(snapshot.serverID.uuidString):\(snapshot.categoryID)",
            categoryName: snapshot.categoryName,
            epgChannelID: snapshot.epgChannelID,
            iconURL: snapshot.iconURL,
            region: snapshot.region,
            resolutionLabel: snapshot.resolutionTier.badgeLabel,
            fpsLabel: snapshot.fpsHint.map { "\($0)fps" },
            isAdult: false,
            isFavorite: snapshot.isFavorite,
            searchableText: ""
        )
    }
    #endif
}
