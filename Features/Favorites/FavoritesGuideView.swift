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

    var mode: ChannelGuideMode = .favorites

    @State private var viewModel = FavoritesGuideViewModel()
    #if os(tvOS)
    @State private var tvSession: TVChannelSession?
    #else
    @State private var playingChannelID: String?
    @State private var isInlineSurfaceSuppressed = false
    @State private var pipHandoffTask: Task<Void, Never>?
    @State private var fullscreenController = FullscreenPresentationController()

    private var activePlayingRow: FavoriteGuideRowData? {
        guard let playingChannelID else { return nil }
        return viewModel.rows.first(where: { $0.id == playingChannelID })
    }

    private var ownsInlinePlayback: Bool {
        guard let activeRow = activePlayingRow else { return false }
        return playerStore.restoreDestination == mode.restoreDestination(channelID: activeRow.channel.id)
    }
    #endif
    @State private var inspectedChannel: LiveChannel?
    @State private var selectedProgram: GuideProgram?
    @State private var horizontalScrollOffset: Double = 0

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

    private var isTabVisible: Bool {
        #if os(tvOS)
        true
        #else
        appStore.selectedTab == mode.tab
        #endif
    }

    private var reloadTrigger: String {
        "\(isTabVisible)|\(serverStore.catalogRevision)|\(serverStore.epgRevision)|\(serverStore.favoritesRevision)|\(mode == .recent ? serverStore.recentRevision : 0)|\(sportsGridStore.matchRevision)|\(servers.count)"
    }

    private var activePlayingChannelID: String? {
        #if os(tvOS)
        nil
        #else
        playingChannelID
        #endif
    }

    var body: some View {
        #if os(tvOS)
        NavigationStack {
            guideRootContent
                .tvPinTopTabBar()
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
                    Label("No Servers Connected", systemImage: "tv")
                } description: {
                    Text(
                        mode == .favorites
                            ? "Add a server or playlist in Settings to star favorite channels."
                            : "Add a server or playlist in Settings to start watching channels."
                    )
                } actions: {
                    Button("Go to Settings") {
                        appStore.selectedTab = .settings
                    }
                    .buttonStyle(.borderedProminent)
                }
            } else if viewModel.rows.isEmpty {
                ContentUnavailableView {
                    if mode == .favorites {
                        Label("No Favorite Channels", systemImage: "star")
                    } else {
                        Label("No Recently Watched Channels", systemImage: "clock")
                    }
                } description: {
                    Text(
                        mode == .favorites
                            ? "Star channels from Live games or the Channels tab to build your personal TV Guide."
                            : "Channels you watch from Live games, Favorites, or the Channels tab will appear here."
                    )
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
                        if let activeRow = activePlayingRow,
                           !isInlineSurfaceSuppressed {
                            let liveTitle = activeRow.programs.first(where: { $0.isLive(at: now) })?.title
                            ChannelInlinePlayerBar(
                                channel: activeRow.channel,
                                subtitle: liveTitle,
                                channels: viewModel.matchedChannels,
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

                        HStack(spacing: 0) {
                            cornerHeader(metrics: metrics)

                            GuideTimeRulerHeader(metrics: metrics, now: now)
                                .offset(x: -horizontalScrollOffset)
                                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                                .clipped()
                        }
                        .frame(height: metrics.headerHeight)

                        ScrollView(.vertical) {
                            HStack(alignment: .top, spacing: 0) {
                                LazyVStack(spacing: 0) {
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
                                            onToggleFavorite: {
                                                toggleFavorite(channelID: row.id)
                                            },
                                            onRemoveFromRecent: mode == .recent ? {
                                                removeFromRecent(channelID: row.id)
                                            } : nil
                                        )
                                    }
                                }
                                .frame(width: metrics.channelColumnWidth)

                                ScrollView(.horizontal) {
                                    LazyVStack(alignment: .leading, spacing: 0) {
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
                                                onToggleFavorite: {
                                                    toggleFavorite(channelID: row.id)
                                                },
                                                onRemoveFromRecent: mode == .recent ? {
                                                    removeFromRecent(channelID: row.id)
                                                } : nil
                                            )
                                        }
                                    }
                                    .frame(width: metrics.totalWidth)
                                }
                                .scrollIndicators(.hidden)
                                .contentMargins(.bottom, 0, for: .automatic)
                                .onScrollGeometryChange(for: Double.self) { geometry in
                                    max(0, geometry.contentOffset.x + geometry.contentInsets.leading)
                                } action: { _, newOffset in
                                    if abs(horizontalScrollOffset - newOffset) > 0.5 {
                                        horizontalScrollOffset = newOffset
                                    }
                                }
                            }
                            #if os(tvOS)
                            .padding(.top, 4)
                            #endif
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
                guard isTabVisible else { return }
                await reloadGuide(forceRefreshEPG: false)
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
            .onChange(of: playerStore.isDetachedAudioActive) {
                syncInlineStateWithPlayerStore()
            }
            .fullscreenPlaybackPresentation(
                controller: fullscreenController,
                ownsActivePlayback: ownsInlinePlayback,
                channels: viewModel.matchedChannels,
                eventTitle: activePlayingRow?.programs.first(where: { $0.isLive(at: .now) })?.title,
                competitionLabel: activePlayingRow?.channel.name,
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
            .background(Theme.surfacePrimary, ignoresSafeAreaEdges: [])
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
            contextTitle: mode.contextTitle,
            modelContext: modelContext,
            serversByID: serversByID
        )
        #else
        if let matched = viewModel.matchedChannels.first(where: { $0.channel.id == channelID }) {
            selectMatchedChannel(matched)
            return
        }
        guard let channel = fetchChannel(id: channelID),
              let server = serversByID[channel.serverID] else {
            return
        }
        selectMatchedChannel(makeMatchedChannel(for: channel, server: server))
        #endif
    }

    private func toggleFavorite(channelID: String) {
        #if !os(tvOS)
        if mode == .favorites && playingChannelID == channelID {
            stopInlinePlayback()
        }
        #endif
        serverStore.toggleFavorite(channelID: channelID, modelContext: modelContext)
        #if !os(tvOS)
        if let active = playerStore.activeChannel, active.channel.id == channelID {
            playerStore.activeChannel = active.withFavorite(!active.channel.isFavorite)
        }
        #endif
    }

    private func removeFromRecent(channelID: String) {
        #if !os(tvOS)
        if playingChannelID == channelID {
            stopInlinePlayback()
        }
        #endif
        serverStore.removeFromRecent(channelID: channelID, modelContext: modelContext)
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
            restoreDestination: mode.restoreDestination(channelID: matched.channel.id)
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

    private func playNextChannel() {
        let channels = viewModel.matchedChannels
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
        let targetTab = mode.tab
        if oldTab == targetTab && newTab != targetTab {
            guard let playingID = playingChannelID,
                  playerStore.activeChannel?.channel.id == playingID,
                  playerStore.restoreDestination == mode.restoreDestination(channelID: playingID) else {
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
        } else if oldTab != targetTab && newTab == targetTab {
            pipHandoffTask?.cancel()
            pipHandoffTask = nil
            guard let channelID = mode.restoredChannelID(from: playerStore.restoreDestination),
                  playerStore.activeChannel?.channel.id == channelID,
                  playerStore.playbackState != .idle else {
                return
            }
            setPlayingChannelID(channelID)
            isInlineSurfaceSuppressed = false
            if playerStore.isDetachedAudioActive {
                playerStore.restoreFromDetachedAudio()
            }
            if playerStore.isPiPActive || playerStore.isStartingPiP {
                pipHandoffTask = Task {
                    try? await Task.sleep(for: .milliseconds(60))
                    guard !Task.isCancelled, appStore.selectedTab == targetTab else { return }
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

        if let channelID = mode.restoredChannelID(from: playerStore.restoreDestination),
           active.channel.id == channelID {
            if appStore.selectedTab == mode.tab && !playerStore.isDetachedAudioActive {
                setPlayingChannelID(channelID)
                isInlineSurfaceSuppressed = false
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

    private func reloadGuide(forceRefreshEPG: Bool) async {
        await viewModel.loadChannels(
            mode: mode,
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
