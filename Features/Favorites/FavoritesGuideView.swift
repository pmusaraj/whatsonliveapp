import SwiftData
import SwiftUI

struct FavoritesGuideView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.modelContext) private var modelContext
    @Environment(AppStore.self) private var appStore
    @Environment(ServerStore.self) private var serverStore
    @Environment(SportsGridStore.self) private var sportsGridStore

    @Query(sort: \XtreamServer.createdAt) private var servers: [XtreamServer]

    @State private var viewModel = FavoritesGuideViewModel()
    #if os(tvOS)
    @State private var tvSession: TVChannelSession?
    #else
    @State private var playingChannel: LiveChannel?
    #endif
    @State private var inspectedChannel: LiveChannel?
    @State private var selectedProgram: GuideProgram?
    #if !os(tvOS)
    @State private var scrollToNowTrigger = 0
    #endif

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
        "\(serverStore.catalogRevision)|\(serverStore.favoritesRevision)|\(servers.count)"
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                #if !os(tvOS)
                EditorialScreenHeader(title: "Favorites") {
                    if !servers.isEmpty && !viewModel.rows.isEmpty {
                        HStack(spacing: 8) {
                            EditorialHeaderPillButton(title: "Now") {
                                scrollToNowTrigger += 1
                            }

                            EditorialHeaderIconButton(
                                title: "Refresh Guide",
                                systemImage: "arrow.clockwise",
                                isLoading: viewModel.isRefreshingEPG,
                                isDisabled: viewModel.isRefreshingEPG,
                                action: refreshFavoritesGuide
                            )
                        }
                    }
                }
                #endif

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

                            ScrollViewReader { scrollProxy in
                                ScrollView(.vertical) {
                                    HStack(alignment: .top, spacing: 0) {
                                        LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                                            Section {
                                                ForEach(viewModel.rows) { row in
                                                    FavoriteGuideChannelCell(
                                                        row: row,
                                                        metrics: metrics,
                                                        onPlay: {
                                                            playChannel(id: row.id)
                                                        },
                                                        onInspect: {
                                                            inspectedChannel = fetchChannel(id: row.id)
                                                        },
                                                        onRemoveFavorite: {
                                                            serverStore.toggleFavorite(channelID: row.id, modelContext: modelContext)
                                                        }
                                                    )
                                                }
                                            } header: {
                                                cornerHeader(metrics: metrics, now: now)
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
                                    }
                                }
                                #if os(tvOS)
                                .toolbar {
                                    ToolbarItem(placement: .topBarLeading) {
                                        Button("Now") {
                                            scrollToNow(using: scrollProxy)
                                        }
                                    }
                                }
                                #else
                                .onChange(of: scrollToNowTrigger) {
                                    scrollToNow(using: scrollProxy)
                                }
                                #endif
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(Theme.canvasBackground)
            #if os(tvOS)
            .navigationTitle("Favorites Guide")
            .toolbar {
                if !servers.isEmpty && !viewModel.rows.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(action: refreshFavoritesGuide) {
                            if viewModel.isRefreshingEPG {
                                ProgressView()
                                    .platformSmallControlSize()
                            } else {
                                Label("Refresh Guide", systemImage: "arrow.clockwise")
                            }
                        }
                        .disabled(viewModel.isRefreshingEPG)
                    }
                }
            }
            #else
            .toolbar(.hidden, for: .navigationBar)
            #endif
            .task(id: reloadTrigger) {
                await viewModel.loadFavorites(
                    from: modelContext,
                    sportsEvents: sportsGridStore.events,
                    matchedChannelsByEventID: sportsGridStore.matchedChannelsByEventID,
                    now: .now,
                    forceRefreshEPG: false
                )
            }
            .onChange(of: sportsGridStore.matchedChannelsByEventID) {
                Task {
                    await viewModel.loadFavorites(
                        from: modelContext,
                        sportsEvents: sportsGridStore.events,
                        matchedChannelsByEventID: sportsGridStore.matchedChannelsByEventID,
                        now: .now,
                        forceRefreshEPG: false
                    )
                }
            }
            #if os(tvOS)
            .fullScreenCover(item: $tvSession) { session in
                TVDirectChannelPlayerView(
                    session: session,
                    serversByID: serversByID.mapValues { $0.toSummary() },
                    onDismiss: { tvSession = nil }
                )
            }
            #else
            .sheet(item: $playingChannel) { channel in
                if let server = serversByID[channel.serverID] {
                    WatchChannelSheet(channel: channel, server: server)
                }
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
                            playChannel(id: row.id)
                        }
                    )
                }
            }
        }
    }

    private func cornerHeader(metrics: GuideTimelineMetrics, now: Date) -> some View {
        HStack(spacing: 6) {
            Circle()
                .fill(Theme.liveRed)
                .frame(width: 6, height: 6)

            Text(now, format: .dateTime.hour().minute())
                .font(.caption2)
                .monospacedDigit()
                .fontWeight(.semibold)
                .foregroundStyle(Theme.textPrimary)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .frame(width: metrics.channelColumnWidth, height: metrics.headerHeight, alignment: .leading)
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
        playingChannel = fetchChannel(id: channelID)
        #endif
    }

    private func fetchChannel(id channelID: String) -> LiveChannel? {
        var descriptor = FetchDescriptor<LiveChannel>(
            predicate: #Predicate { $0.id == channelID }
        )
        descriptor.fetchLimit = 1
        return try? modelContext.fetch(descriptor).first
    }

    private func refreshFavoritesGuide() {
        Task {
            await viewModel.loadFavorites(
                from: modelContext,
                sportsEvents: sportsGridStore.events,
                matchedChannelsByEventID: sportsGridStore.matchedChannelsByEventID,
                now: .now,
                forceRefreshEPG: true
            )
        }
    }

    private func scrollToNow(using scrollProxy: ScrollViewProxy) {
        if reduceMotion {
            scrollProxy.scrollTo("guide-now-anchor", anchor: .leading)
        } else {
            withAnimation(.snappy(duration: 0.25)) {
                scrollProxy.scrollTo("guide-now-anchor", anchor: .leading)
            }
        }
    }
}
