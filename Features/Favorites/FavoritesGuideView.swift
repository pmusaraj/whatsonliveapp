import SwiftData
import SwiftUI

struct FavoritesGuideView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.modelContext) private var modelContext
    @Environment(AppStore.self) private var appStore
    @Environment(ServerStore.self) private var serverStore
    @Environment(SportsGridStore.self) private var sportsGridStore
    @Environment(PlayerStore.self) private var playerStore

    @Query(sort: \XtreamServer.createdAt) private var servers: [XtreamServer]
    #if !os(tvOS)
    @Query(filter: #Predicate<LiveChannel> { $0.isFavorite == true }, sort: \LiveChannel.name)
    private var favoriteChannels: [LiveChannel]
    #endif

    @State private var viewModel = FavoritesGuideViewModel()
    #if os(tvOS)
    @State private var tvSession: TVChannelSession?
    #else
    @State private var playingChannelID: String?
    @State private var isInlineSurfaceSuppressed = false
    @State private var pipHandoffTask: Task<Void, Never>?
    #endif
    @State private var inspectedChannel: LiveChannel?
    @State private var selectedProgram: GuideProgram?

    private var usesRegularWidthMetrics: Bool {
        #if os(tvOS)
        true
        #else
        horizontalSizeClass == .regular
        #endif
    }

    private var serversByID: [UUID: XtreamServer] {
        Dictionary(uniqueKeysWithValues: servers.map { ($0.id, $0) })
    }

    private var reloadTrigger: String {
        "\(serverStore.catalogRevision)|\(serverStore.epgRevision)|\(serverStore.favoritesRevision)|\(servers.count)"
    }

    private var activePlayingChannelID: String? {
        #if os(tvOS)
        nil
        #else
        playingChannelID
        #endif
    }

    #if !os(tvOS)
    private var favoriteChannelsByID: [String: LiveChannel] {
        Dictionary(uniqueKeysWithValues: favoriteChannels.map { ($0.id, $0) })
    }

    private var favoriteMatchedChannels: [MatchedChannel] {
        viewModel.rows.compactMap { row in
            guard let channel = favoriteChannelsByID[row.id],
                  let server = serversByID[channel.serverID] else {
                return nil
            }
            return makeMatchedChannel(for: channel, server: server)
        }
    }
    #endif

    var body: some View {
        #if os(tvOS)
        NavigationStack {
            guideRootContent
                .toolbar(.hidden, for: .navigationBar)
                .fullScreenCover(item: $tvSession) { session in
                    TVDirectChannelPlayerView(
                        session: session,
                        serversByID: serversByID.mapValues { $0.toSummary() },
                        onDismiss: { tvSession = nil }
                    )
                }
        }
        #else
        guideRootContent
        #endif
    }

    private var guideRootContent: some View {
        Group {
            if servers.isEmpty {
                ContentUnavailableView {
                    Label("No Xtream Servers", systemImage: "tv")
                } description: {
                    Text("Add an Xtream server in Settings to star favorite channels.")
                } actions: {
                    Button("Go to Settings") {
                        appStore.selectedTab = .settings
                    }
                    .buttonStyle(.borderedProminent)
                }
            } else if viewModel.rows.isEmpty {
                ContentUnavailableView {
                    Label("No Favorite Channels", systemImage: "star")
                } description: {
                    Text("Star channels from Live games or the Channels tab to build your personal TV Guide.")
                } actions: {
                    Button("Browse Channels") {
                        appStore.selectedTab = .channels
                    }
                    .buttonStyle(.borderedProminent)
                }
            } else {
                TimelineView(.everyMinute) { context in
                    let now = context.date
                    let metrics = GuideTimelineMetrics(
                        referenceDate: now,
                        isRegularWidth: usesRegularWidthMetrics
                    )

                    VStack(spacing: 0) {
                        #if !os(tvOS)
                        if let playingID = playingChannelID,
                           !isInlineSurfaceSuppressed,
                           let activeRow = viewModel.rows.first(where: { $0.id == playingID }) {
                            let liveTitle = activeRow.programs.first(where: { $0.isLive(at: now) })?.title
                            ChannelInlinePlayerBar(
                                channel: activeRow.channel,
                                subtitle: liveTitle,
                                channels: favoriteMatchedChannels,
                                isRegularWidth: usesRegularWidthMetrics,
                                ownsActivePlayback: playerStore.restoreDestination == .favorites(channelID: activeRow.channel.id),
                                onSelectChannel: selectMatchedChannel,
                                onToggleFavorite: toggleFavoriteFromDrawer,
                                onRetry: retryInlinePlayback,
                                onNextChannel: playNextFavoriteChannel,
                                onClose: stopInlinePlayback,
                                onOpenSettings: {
                                    appStore.selectedTab = .settings
                                }
                            )
                        }
                        #endif

                        ScrollView(.vertical) {
                            HStack(alignment: .top, spacing: 0) {
                                LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                                    Section {
                                        ForEach(viewModel.rows) { row in
                                            FavoriteGuideChannelCell(
                                                row: row,
                                                metrics: metrics,
                                                isPlaying: activePlayingChannelID == row.id,
                                                onPlay: {
                                                    playChannel(id: row.id)
                                                },
                                                onInspect: {
                                                    inspectedChannel = fetchChannel(id: row.id)
                                                },
                                                onRemoveFavorite: {
                                                    removeFavorite(channelID: row.id)
                                                }
                                            )
                                        }
                                    } header: {
                                        cornerHeader(metrics: metrics)
                                    }
                                }
                                .frame(width: metrics.channelColumnWidth)

                                ScrollView(.horizontal) {
                                    LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                                        Section {
                                            ForEach(viewModel.rows) { row in
                                                FavoriteGuideTimelineRow(
                                                    row: row,
                                                    metrics: metrics,
                                                    now: now,
                                                    onSelectProgram: { program in
                                                        if program.isLive(at: now) {
                                                            playChannel(id: row.id)
                                                        } else {
                                                            selectedProgram = program
                                                        }
                                                    },
                                                    onPlayChannel: {
                                                        playChannel(id: row.id)
                                                    },
                                                    onInspectChannel: {
                                                        inspectedChannel = fetchChannel(id: row.id)
                                                    },
                                                    onRemoveFavorite: {
                                                        removeFavorite(channelID: row.id)
                                                    }
                                                )
                                            }
                                        } header: {
                                            GuideTimeRulerHeader(metrics: metrics, now: now)
                                        }
                                    }
                                    .frame(width: metrics.totalWidth)
                                }
                                .scrollIndicators(.hidden)
                                .contentMargins(.bottom, 0, for: .automatic)
                            }
                        }
                        .clipped()
                        .platformTabBarBottomClearance()
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.canvasBackground)
            .task(id: reloadTrigger) {
                await reloadFavorites(forceRefreshEPG: false)
            }
            .onChange(of: sportsGridStore.matchedChannelsByEventID) {
                Task {
                    await reloadFavorites(forceRefreshEPG: false)
                }
            }
            #if !os(tvOS)
            .onChange(of: appStore.selectedTab) { oldTab, newTab in
                handleTabChange(from: oldTab, to: newTab)
            }
            .onChange(of: playerStore.activeChannel?.id) {
                syncInlineStateWithPlayerStore()
            }
            .onChange(of: playerStore.playbackState) {
                syncInlineStateWithPlayerStore()
            }
            #endif
            .sheet(item: $inspectedChannel) { channel in
                ChannelInspectorSheet(
                    channel: channel,
                    serverName: serversByID[channel.serverID]?.name ?? "Xtream Server"
                )
            }
            .sheet(item: $selectedProgram) { program in
                if let row = viewModel.rows.first(where: { $0.id == program.channelID }) {
                    GuideProgramDetailSheet(
                        program: program,
                        channel: row.channel,
                        onWatchNow: {
                            selectedProgram = nil
                            playChannel(id: row.id)
                        }
                    )
                }
            }
    }

    private func cornerHeader(metrics: GuideTimelineMetrics) -> some View {
        Color.clear
            .frame(width: metrics.channelColumnWidth, height: metrics.headerHeight)
            .background(Theme.surfacePrimary)
            .overlay(alignment: .trailing) {
                Rectangle()
                    .fill(Theme.borderHairline)
                    .frame(width: 0.5)
            }
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(Theme.borderHairline)
                    .frame(height: 0.5)
            }
    }

    private func playChannel(id channelID: String) {
        #if os(tvOS)
        tvSession = TVChannelSession.build(
            initialChannelID: channelID,
            orderedChannelIDs: viewModel.rows.map(\.id),
            contextTitle: "Favorites",
            modelContext: modelContext,
            serversByID: serversByID
        )
        #else
        guard let channel = favoriteChannelsByID[channelID] ?? fetchChannel(id: channelID),
              let server = serversByID[channel.serverID] else {
            return
        }
        selectMatchedChannel(makeMatchedChannel(for: channel, server: server))
        #endif
    }

    private func removeFavorite(channelID: String) {
        #if !os(tvOS)
        if playingChannelID == channelID {
            stopInlinePlayback()
        }
        #endif
        serverStore.toggleFavorite(channelID: channelID, modelContext: modelContext)
    }

    #if !os(tvOS)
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

    private func selectMatchedChannel(_ matched: MatchedChannel) {
        guard let server = serversByID[matched.channel.serverID] else { return }
        pipHandoffTask?.cancel()
        pipHandoffTask = nil
        isInlineSurfaceSuppressed = false
        setPlayingChannelID(matched.channel.id)
        playerStore.zap(
            to: matched,
            server: server.toSummary(),
            engineType: appStore.preferredEngine,
            autoDeinterlace: appStore.hardwareDeinterlace,
            allowsPiP: appStore.backgroundPiPEnabled,
            restoreDestination: .favorites(channelID: matched.channel.id)
        )
    }

    private func stopInlinePlayback() {
        pipHandoffTask?.cancel()
        pipHandoffTask = nil
        isInlineSurfaceSuppressed = false
        setPlayingChannelID(nil)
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

    private func playNextFavoriteChannel() {
        let channels = favoriteMatchedChannels
        guard let next = playerStore.healthTracker.nextHealthyChannel(
            after: playerStore.activeChannel?.channel.id,
            in: channels
        ) else {
            return
        }
        selectMatchedChannel(next)
    }

    private func toggleFavoriteFromDrawer(_ matched: MatchedChannel) {
        serverStore.toggleFavorite(channelID: matched.channel.id, modelContext: modelContext)
        if let active = playerStore.activeChannel, active.channel.id == matched.channel.id {
            playerStore.activeChannel = active.withFavorite(!active.channel.isFavorite)
        }
    }

    private func setPlayingChannelID(_ channelID: String?) {
        if reduceMotion {
            playingChannelID = channelID
        } else {
            withAnimation(.snappy(duration: 0.25)) {
                playingChannelID = channelID
            }
        }
    }

    private func handleTabChange(from oldTab: AppTab, to newTab: AppTab) {
        if oldTab == .favorites && newTab != .favorites {
            guard let playingID = playingChannelID,
                  playerStore.activeChannel?.channel.id == playingID,
                  playerStore.restoreDestination == .favorites(channelID: playingID) else {
                return
            }

            pipHandoffTask?.cancel()
            pipHandoffTask = nil
            let startedPiP = playerStore.transitionToPiPOnScreenExit()
            if startedPiP {
                isInlineSurfaceSuppressed = true
            } else {
                setPlayingChannelID(nil)
                isInlineSurfaceSuppressed = false
            }
        } else if oldTab != .favorites && newTab == .favorites {
            pipHandoffTask?.cancel()
            pipHandoffTask = nil
            guard case .favorites(let channelID) = playerStore.restoreDestination,
                  playerStore.activeChannel?.channel.id == channelID,
                  playerStore.playbackState != .idle else {
                return
            }
            setPlayingChannelID(channelID)
            isInlineSurfaceSuppressed = false
            if playerStore.isPiPActive || playerStore.isStartingPiP {
                pipHandoffTask = Task {
                    try? await Task.sleep(for: .milliseconds(60))
                    guard !Task.isCancelled, appStore.selectedTab == .favorites else { return }
                    playerStore.restoreFromPiPToInline()
                }
            }
        }
    }

    private func syncInlineStateWithPlayerStore() {
        guard let active = playerStore.activeChannel, playerStore.playbackState != .idle else {
            pipHandoffTask?.cancel()
            pipHandoffTask = nil
            setPlayingChannelID(nil)
            isInlineSurfaceSuppressed = false
            return
        }

        if case .favorites(let channelID) = playerStore.restoreDestination,
           active.channel.id == channelID {
            if appStore.selectedTab == .favorites {
                setPlayingChannelID(channelID)
            }
        } else {
            pipHandoffTask?.cancel()
            pipHandoffTask = nil
            setPlayingChannelID(nil)
            isInlineSurfaceSuppressed = false
        }
    }
    #endif

    private func fetchChannel(id channelID: String) -> LiveChannel? {
        var descriptor = FetchDescriptor<LiveChannel>(
            predicate: #Predicate { $0.id == channelID }
        )
        descriptor.fetchLimit = 1
        return try? modelContext.fetch(descriptor).first
    }

    private func reloadFavorites(forceRefreshEPG: Bool) async {
        await viewModel.loadFavorites(
            from: modelContext,
            sportsEvents: sportsGridStore.events,
            matchedChannelsByEventID: sportsGridStore.matchedChannelsByEventID,
            now: .now,
            forceRefreshEPG: forceRefreshEPG,
            preferredRegions: appStore.preferredRegions,
            initialHeyWhatsOnSchedules: sportsGridStore.heyWhatsOnChannelSchedules,
            fetchHeyWhatsOnSchedules: { regions, force in
                await sportsGridStore.loadChannelSchedules(for: regions, forceRefresh: force)
            }
        )
    }
}
