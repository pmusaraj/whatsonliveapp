import SwiftData
import SwiftUI

struct RootView: View {
    private static let normalizerVersionKey = "whatsonlive.normalizerVersion"
    private static let currentNormalizerVersion = 2
    private static let epgAutoSyncInterval: TimeInterval = 6 * 3600

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @Environment(AppStore.self) private var appStore
    @Environment(ServerStore.self) private var serverStore
    @Environment(CloudSyncStore.self) private var cloudSyncStore
    @Environment(SportsGridStore.self) private var sportsGridStore

    @Query(sort: \XtreamServer.createdAt) private var servers: [XtreamServer]

    @State private var hasCompletedInitialLoad = false
    #if !os(tvOS)
    @State private var navigationPath = NavigationPath()
    @State private var scrolledTab: AppTab? = .live
    @State private var scrollProgress: Double = 0

    private var isRegularWidth: Bool {
        horizontalSizeClass == .regular
    }

    private var serversByID: [UUID: XtreamServer] {
        Dictionary(uniqueKeysWithValues: servers.map { ($0.id, $0) })
    }
    #endif

    var body: some View {
        rootShell
            .task {
                cloudSyncStore.configure(modelContext: modelContext, appStore: appStore, serverStore: serverStore)

                let savedVersion = UserDefaults.standard.integer(forKey: Self.normalizerVersionKey)
                if savedVersion < Self.currentNormalizerVersion {
                    if !servers.isEmpty {
                        serverStore.reNormalizeStoredData(
                            modelContext: modelContext,
                            enableNewlyDetectedCategories: true
                        )
                    }
                    UserDefaults.standard.set(Self.currentNormalizerVersion, forKey: Self.normalizerVersionKey)
                }

                let inputs = serverStore.matchingInputs(modelContext: modelContext)
                let epgByKey = serverStore.epgProgramsByKey(modelContext: modelContext)
                await sportsGridStore.refreshFeed(
                    forceRefresh: false,
                    channels: inputs.channels,
                    serversByID: inputs.serversByID,
                    preferredRegions: appStore.preferredRegions,
                    epgProgramsByKey: epgByKey
                )
                hasCompletedInitialLoad = true

                await cloudSyncStore.syncNow(
                    modelContext: modelContext,
                    appStore: appStore,
                    serverStore: serverStore
                )
                await refreshStaleEPGIfNeeded()
            }
            .onChange(of: scenePhase) {
                guard scenePhase == .active, hasCompletedInitialLoad else { return }
                Task {
                    await cloudSyncStore.syncIfStale(
                        modelContext: modelContext,
                        appStore: appStore,
                        serverStore: serverStore
                    )
                }
            }
            .task(id: rematchKey) {
                guard hasCompletedInitialLoad else { return }
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled else { return }
                await rematchAll()
            }
    }

    @ViewBuilder
    private var rootShell: some View {
        #if os(tvOS)
        @Bindable var bindableAppStore = appStore

        TabView(selection: $bindableAppStore.selectedTab) {
            Tab(value: AppTab.live) {
                SportsGridView()
            } label: {
                Text("Live")
            }

            Tab(value: AppTab.schedule) {
                ScheduleView()
            } label: {
                Text("Schedule")
            }

            Tab(value: AppTab.favorites) {
                FavoritesGuideView()
            } label: {
                Text("Favorites")
            }

            Tab(value: AppTab.channels) {
                ChannelsBrowserView()
            } label: {
                Text("Channels")
            }

            Tab(value: AppTab.settings) {
                SettingsView()
            } label: {
                Text("Settings")
            }

            Tab(value: AppTab.search, role: .search) {
                TVSearchView()
            } label: {
                Image(systemName: "magnifyingglass")
                    .accessibilityLabel("Search")
            }
        }
        .tint(Theme.accentBlue)
        #else
        NavigationStack(path: $navigationPath) {
            VStack(spacing: 0) {
                if isRegularWidth {
                    FloatingLiquidGlassTabBar(
                        tabs: AppTab.iOSOrderedTabs,
                        selectedTab: appStore.selectedTab,
                        scrollProgress: scrollProgress,
                        isCompact: false,
                        onSelect: selectTab
                    )
                }

                GeometryReader { outerProxy in
                    let bottomClearance: CGFloat = isRegularWidth
                        ? 0
                        : (outerProxy.safeAreaInsets.bottom + FloatingLiquidGlassTabBar.compactBarHeight + 12)

                    ZStack(alignment: .bottom) {
                        GeometryReader { pagerProxy in
                            let pageWidth = pagerProxy.size.width
                            let pageHeight = pagerProxy.size.height

                            ScrollView(.horizontal) {
                                HStack(spacing: 0) {
                                    SportsGridView()
                                        .frame(width: pageWidth, height: pageHeight)
                                        .safeAreaPadding(.bottom, bottomClearance)
                                        .id(AppTab.live)

                                    ScheduleView()
                                        .frame(width: pageWidth, height: pageHeight)
                                        .safeAreaPadding(.bottom, bottomClearance)
                                        .id(AppTab.schedule)

                                    FavoritesGuideView(onOpenChannel: openChannel)
                                        .frame(width: pageWidth, height: pageHeight)
                                        .safeAreaPadding(.bottom, bottomClearance)
                                        .id(AppTab.favorites)

                                    ChannelsBrowserView()
                                        .frame(width: pageWidth, height: pageHeight)
                                        .safeAreaPadding(.bottom, bottomClearance)
                                        .id(AppTab.channels)

                                    SettingsView()
                                        .frame(width: pageWidth, height: pageHeight)
                                        .safeAreaPadding(.bottom, bottomClearance)
                                        .id(AppTab.settings)
                                }
                                .scrollTargetLayout()
                            }
                            .scrollTargetBehavior(.paging)
                            .scrollIndicators(.hidden)
                            .scrollPosition(id: $scrolledTab)
                            .onScrollGeometryChange(for: Double.self) { geo in
                                geo.containerSize.width > 0 ? geo.contentOffset.x / geo.containerSize.width : 0
                            } action: { _, newValue in
                                scrollProgress = newValue
                            }
                        }
                        .ignoresSafeArea(edges: isRegularWidth ? [] : .bottom)

                        if !isRegularWidth {
                            FloatingLiquidGlassTabBar(
                                tabs: AppTab.iOSOrderedTabs,
                                selectedTab: appStore.selectedTab,
                                scrollProgress: scrollProgress,
                                isCompact: true,
                                onSelect: selectTab
                            )
                        }
                    }
                }
            }
            .background(Theme.canvasBackground)
            .navigationTitle(appStore.selectedTab.title)
            .toolbar(.hidden, for: .navigationBar)
            .sensoryFeedback(.selection, trigger: appStore.selectedTab)
            .onAppear {
                scrolledTab = appStore.selectedTab
                scrollProgress = Double(appStore.selectedTab.pageIndex ?? 0)
            }
            .onChange(of: scrolledTab) {
                if let newTab = scrolledTab, appStore.selectedTab != newTab {
                    appStore.selectedTab = newTab
                }
            }
            .onChange(of: appStore.selectedTab) {
                if !navigationPath.isEmpty {
                    navigationPath = NavigationPath()
                }
                if scrolledTab != appStore.selectedTab {
                    animateScrolledTab(to: appStore.selectedTab)
                }
            }
            .navigationDestination(for: SportsEvent.self) { event in
                WatchEventView(initialEvent: event)
            }
            .navigationDestination(for: WatchChannelRoute.self) { route in
                if let channel = fetchChannel(id: route.channelID),
                   let server = serversByID[channel.serverID] {
                    WatchChannelView(
                        channel: channel,
                        server: server,
                        isPresentedModally: false
                    )
                } else {
                    ContentUnavailableView(
                        "Channel Unavailable",
                        systemImage: "tv.slash",
                        description: Text("This channel is no longer available on its server.")
                    )
                    .platformVisibleNavigationBar()
                }
            }
            .navigationDestination(for: SettingsRoute.self) { route in
                switch route {
                case .preferredRegions:
                    PreferredRegionsView()
                case .serverDetail(let serverID):
                    ServerDetailView(serverID: serverID)
                case .categories(let serverID):
                    CategorySelectionView(serverID: serverID)
                case .diagnostics:
                    MatchDiagnosticsView()
                }
            }
        }
        .tint(Theme.accentBlue)
        #endif
    }

    #if !os(tvOS)
    private func selectTab(_ tab: AppTab) {
        appStore.selectedTab = tab
        if scrolledTab != tab {
            animateScrolledTab(to: tab)
        }
    }

    private func animateScrolledTab(to tab: AppTab) {
        if reduceMotion {
            scrolledTab = tab
        } else {
            withAnimation(.spring(duration: 0.34, bounce: 0.12)) {
                scrolledTab = tab
            }
        }
    }

    private func openChannel(_ channelID: String) {
        navigationPath.append(WatchChannelRoute(channelID: channelID))
    }

    private func fetchChannel(id channelID: String) -> LiveChannel? {
        var descriptor = FetchDescriptor<LiveChannel>(
            predicate: #Predicate { $0.id == channelID }
        )
        descriptor.fetchLimit = 1
        return try? modelContext.fetch(descriptor).first
    }
    #endif

    private var rematchKey: String {
        let regions = appStore.preferredRegions.map(\.rawValue).joined(separator: ",")
        return "\(serverStore.matchingRevision)|\(regions)"
    }

    private func rematchAll() async {
        let inputs = serverStore.matchingInputs(modelContext: modelContext)
        let epgByKey = serverStore.epgProgramsByKey(modelContext: modelContext)
        await sportsGridStore.rematchChannels(
            channels: inputs.channels,
            serversByID: inputs.serversByID,
            preferredRegions: appStore.preferredRegions,
            epgProgramsByKey: epgByKey
        )
    }

    private func refreshStaleEPGIfNeeded() async {
        let now = Date.now
        for server in servers {
            guard server.lastSyncedAt != nil else { continue }
            let isStale = server.lastEPGSyncedAt.map { now.timeIntervalSince($0) > Self.epgAutoSyncInterval } ?? true
            guard isStale else { continue }
            _ = try? await serverStore.syncEPG(for: server, modelContext: modelContext)
        }
    }
}
