import SwiftData
import SwiftUI

struct RootView: View {
    private static let normalizerVersionKey = "whatsonlive.normalizerVersion"
    private static let currentNormalizerVersion = 3
    private static let autoRefreshPolicy = AutoRefreshPolicy()

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @Environment(AppStore.self) private var appStore
    @Environment(ServerStore.self) private var serverStore
    @Environment(CloudSyncStore.self) private var cloudSyncStore
    @Environment(SportsGridStore.self) private var sportsGridStore
    @Environment(RadioGridStore.self) private var radioGridStore
    @Environment(RadioPlaybackController.self) private var radioPlaybackController
    @Environment(PlayerStore.self) private var playerStore

    @Query(sort: \XtreamServer.createdAt) private var servers: [XtreamServer]

    @State private var hasCompletedInitialLoad = false
    @State private var hasDeferredStaleRefresh = false
    @State private var foregroundRefreshTask: Task<Void, Never>?

    private var isPlaybackActiveForAutoRefresh: Bool {
        playerStore.playbackState.isActiveSession
            || playerStore.isPiPActive
            || playerStore.isFullscreen
            || radioPlaybackController.playbackState.isActiveSession
    }

    private var serversByID: [UUID: XtreamServer] {
        Dictionary(uniqueKeysWithValues: servers.map { ($0.id, $0) })
    }

    private var showsDetachedPlayerRadio: Bool {
        playerStore.isDetachedAudioActive
            && playerStore.activeChannel != nil
            && playerStore.playbackState != .idle
            && !playerStore.isFullscreen
            && !playerStore.isTransitioningFullscreen
    }

    private var showsStreamingRadio: Bool {
        #if os(iOS)
        !showsDetachedPlayerRadio
            && radioPlaybackController.activeStation != nil
            && radioPlaybackController.playbackState != .idle
        #else
        false
        #endif
    }

    private var showsPersistentRadioBar: Bool {
        showsDetachedPlayerRadio || showsStreamingRadio
    }

    private var supportsMuteButtonOnRadioBar: Bool {
        #if os(tvOS)
        false
        #else
        isRegularWidth
        #endif
    }
    #if !os(tvOS)
    @State private var navigationPath = NavigationPath()
    @State private var scrolledTab: AppTab? = .live
    @State private var pagerScrollState = PagerScrollState()
    @State private var lastPagerWidth: CGFloat = 0
    @State private var suppressScrollTabSyncUntil: ContinuousClock.Instant?

    private var isRegularWidth: Bool {
        horizontalSizeClass == .regular
    }

    private var shouldIgnorePagerScrollSync: Bool {
        if !navigationPath.isEmpty || playerStore.isFullscreen || playerStore.isTransitioningFullscreen {
            return true
        }
        if let suppressScrollTabSyncUntil, ContinuousClock.now < suppressScrollTabSyncUntil {
            return true
        }
        return false
    }
    #endif

    var body: some View {
        rootShell
            .task {
                cloudSyncStore.configure(modelContext: modelContext, appStore: appStore, serverStore: serverStore)
                playerStore.onPlaybackStarted = { channelID in
                    serverStore.recordChannelWatched(channelID: channelID, modelContext: modelContext)
                }

                let savedVersion = UserDefaults.standard.integer(forKey: Self.normalizerVersionKey)
                if savedVersion < Self.currentNormalizerVersion {
                    if !servers.isEmpty {
                        if savedVersion < 2 {
                            await serverStore.reNormalizeStoredData(
                                modelContext: modelContext,
                                enableNewlyDetectedCategories: true,
                                notifyChanges: false
                            )
                        } else {
                            await serverStore.backfillRadioMetadata(
                                modelContext: modelContext,
                                notifyChanges: false
                            )
                        }
                    }
                    UserDefaults.standard.set(Self.currentNormalizerVersion, forKey: Self.normalizerVersionKey)
                }

                let bundle = serverStore.matchingInputsBundle(modelContext: modelContext)
                let epgByKey = serverStore.epgProgramsByKey(modelContext: modelContext)
                async let sportsRefresh: Void = sportsGridStore.refreshFeed(
                    forceRefresh: false,
                    channels: bundle.tvChannels,
                    serversByID: bundle.serversByID,
                    preferredRegions: appStore.preferredRegions,
                    epgProgramsByKey: epgByKey,
                    prioritizeLiveEvents: true,
                    homeFilter: appStore.selectedHomeFilter,
                    deferCollapsedUpcoming: !appStore.watchableOnly
                )
                async let radioRefresh: Void = radioGridStore.refreshFeed(
                    forceRefresh: false,
                    channels: bundle.radioChannels,
                    serversByID: bundle.serversByID,
                    preferredLanguages: appStore.preferredRadioLanguages
                )
                _ = await (sportsRefresh, radioRefresh)
                hasCompletedInitialLoad = true

                await cloudSyncStore.syncNow(
                    modelContext: modelContext,
                    appStore: appStore,
                    serverStore: serverStore
                )
                await refreshStaleServerDataIfAllowed()
            }
            .onChange(of: scenePhase) {
                if scenePhase == .background {
                    #if !os(tvOS)
                    playerStore.handleAppDidEnterBackground()
                    #endif
                    BackgroundRefreshManager.shared.scheduleDailyHomeRefresh()
                    return
                }
                guard scenePhase == .active, hasCompletedInitialLoad else { return }
                scheduleForegroundRefresh()
            }
            .onChange(of: isPlaybackActiveForAutoRefresh) { _, isActive in
                guard !isActive, hasDeferredStaleRefresh, scenePhase == .active, hasCompletedInitialLoad else {
                    return
                }
                scheduleForegroundRefresh()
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

        ZStack(alignment: .bottomTrailing) {
            PiPAnchorContainerView(playerStore: playerStore)
                .frame(width: 1, height: 1)
                .opacity(0.01)
                .allowsHitTesting(false)
                .accessibilityHidden(true)

            TabView(selection: $bindableAppStore.selectedTab) {
                Tab(value: AppTab.live) {
                    SportsGridView()
                } label: {
                    Text("Live")
                }

                Tab(value: AppTab.recent) {
                    RecentGuideView()
                } label: {
                    Text("Recent")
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

            if showsPersistentRadioBar {
                persistentRadioBarOverlay
                    .frame(maxWidth: 560)
                    .padding(.horizontal, 48)
                    .padding(.bottom, 32)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: showsPersistentRadioBar)
        .onPlayPauseCommand {
            if showsDetachedPlayerRadio {
                playerStore.togglePlayPause()
            }
        }
        #else
        ZStack {
            PiPAnchorContainerView(playerStore: playerStore)
                .frame(width: 320, height: 180)
                .allowsHitTesting(false)
                .accessibilityHidden(true)

            Theme.canvasBackground
                .ignoresSafeArea()

            NavigationStack(path: $navigationPath) {
            VStack(spacing: 0) {
                if isRegularWidth {
                    FloatingLiquidGlassTabBar(
                        tabs: AppTab.iOSOrderedTabs,
                        selectedTab: appStore.selectedTab,
                        scrollState: pagerScrollState,
                        isCompact: false,
                        onSelect: selectTab
                    )
                }

                GeometryReader { outerProxy in
                    let baseBottomClearance: CGFloat = isRegularWidth
                        ? 0
                        : FloatingLiquidGlassTabBar.compactBottomClearance(
                            safeAreaBottom: outerProxy.safeAreaInsets.bottom
                        )
                    let persistentBarClearance: CGFloat = showsPersistentRadioBar
                        ? (isRegularWidth
                            ? PersistentRadioPlayerBar.regularClearanceHeight
                            : PersistentRadioPlayerBar.compactClearanceHeight)
                        : 0
                    let bottomClearance = baseBottomClearance + persistentBarClearance

                    ZStack(alignment: .bottom) {
                        GeometryReader { pagerProxy in
                            let pageWidth = pagerProxy.size.width
                            let pageHeight = pagerProxy.size.height

                            ScrollView(.horizontal) {
                                HStack(spacing: 0) {
                                    SportsGridView()
                                        .frame(width: pageWidth, height: pageHeight)
                                        .id(AppTab.live)

                                    RecentGuideView()
                                        .frame(width: pageWidth, height: pageHeight)
                                        .id(AppTab.recent)

                                    FavoritesGuideView()
                                        .frame(width: pageWidth, height: pageHeight)
                                        .id(AppTab.favorites)

                                    ChannelsBrowserView()
                                        .frame(width: pageWidth, height: pageHeight)
                                        .id(AppTab.channels)

                                    SettingsView()
                                        .frame(width: pageWidth, height: pageHeight)
                                        .id(AppTab.settings)
                                }
                                .scrollTargetLayout()
                                .environment(\.tabBarBottomClearance, bottomClearance)
                            }
                            .scrollTargetBehavior(.paging)
                            .scrollIndicators(.hidden)
                            .scrollPosition(id: $scrolledTab)
                            .onScrollGeometryChange(for: Double.self) { geo in
                                geo.containerSize.width > 0 ? geo.contentOffset.x / geo.containerSize.width : 0
                            } action: { _, newValue in
                                guard !shouldIgnorePagerScrollSync else { return }
                                pagerScrollState.progress = newValue
                            }
                            .onAppear {
                                if pageWidth > 0 {
                                    lastPagerWidth = pageWidth
                                }
                            }
                            .onChange(of: pageWidth) { _, newWidth in
                                guard newWidth > 0 else { return }
                                if lastPagerWidth > 0 && abs(newWidth - lastPagerWidth) > 0.5 {
                                    suppressScrollTabSyncUntil = ContinuousClock.now + .milliseconds(400)
                                    scrolledTab = appStore.selectedTab
                                    pagerScrollState.progress = Double(appStore.selectedTab.pageIndex ?? 0)
                                }
                                lastPagerWidth = newWidth
                            }
                        }
                        .ignoresSafeArea(edges: isRegularWidth ? [] : .bottom)

                        if !isRegularWidth {
                            FloatingLiquidGlassTabBar(
                                tabs: AppTab.iOSOrderedTabs,
                                selectedTab: appStore.selectedTab,
                                scrollState: pagerScrollState,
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
                pagerScrollState.progress = Double(appStore.selectedTab.pageIndex ?? 0)
            }
            .onChange(of: scrolledTab) {
                if shouldIgnorePagerScrollSync {
                    if scrolledTab != appStore.selectedTab {
                        scrolledTab = appStore.selectedTab
                    }
                    return
                }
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
            .onChange(of: playerStore.pendingPiPRestore) {
                handlePendingPiPRestore()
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
                case .radioLanguages:
                    RadioLanguagesView()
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
        }
        .overlay(alignment: .bottom) {
            if showsPersistentRadioBar {
                persistentRadioBarOverlay
                    .frame(maxWidth: isRegularWidth ? 520 : .infinity)
                    .padding(.horizontal, 16)
                    .padding(.bottom, radioBarBottomPadding)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: showsPersistentRadioBar)
        #endif
    }

    @ViewBuilder
    private var persistentRadioBarOverlay: some View {
        if showsDetachedPlayerRadio, let active = playerStore.activeChannel {
            let subtitle = active.channel.categoryName.isEmpty
                ? active.serverName
                : "\(active.serverName) · \(active.channel.categoryName)"
            PersistentRadioPlayerBar(
                title: active.channel.name,
                subtitle: subtitle,
                playbackState: playerStore.playbackState,
                isMuted: playerStore.isMuted,
                showsMuteButton: supportsMuteButtonOnRadioBar,
                onOpenSource: openDetachedRadioSource,
                onTogglePlayPause: playerStore.togglePlayPause,
                onToggleMute: playerStore.toggleMute,
                onRetry: retryDetachedRadio,
                onStop: { playerStore.stop() }
            )
        } else if showsStreamingRadio, let station = radioPlaybackController.activeStation {
            let context = radioPlaybackController.activeContextTitle?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let subtitle = context.flatMap { $0.isEmpty ? nil : $0 } ?? station.station.showName
            PersistentRadioPlayerBar(
                title: station.station.name,
                subtitle: subtitle,
                playbackState: radioPlaybackController.playbackState,
                showsMuteButton: false,
                onOpenSource: streamingRadioOpenSource,
                onTogglePlayPause: radioPlaybackController.togglePlayPause,
                onToggleMute: nil,
                onRetry: { radioPlaybackController.play() },
                onStop: { radioPlaybackController.stop() }
            )
        }
    }

    private var streamingRadioOpenSource: (() -> Void)? {
        #if !os(tvOS)
        guard !servers.isEmpty,
              !radioGridStore.playableStations(for: appStore.preferredRadioLanguages).isEmpty else {
            return nil
        }
        return openStreamingRadioSource
        #else
        nil
        #endif
    }

    private func retryDetachedRadio() {
        playerStore.retryCurrentChannel(
            serversByID: serversByID.mapValues { $0.toSummary() },
            engineType: appStore.preferredEngine,
            autoDeinterlace: appStore.hardwareDeinterlace,
            allowsPiP: appStore.backgroundPiPEnabled
        )
    }

    private func openDetachedRadioSource() {
        #if !os(tvOS)
        guard let destination = playerStore.restoreDestination else { return }
        switch destination {
        case .event(let event):
            var path = NavigationPath()
            path.append(event)
            navigationPath = path
            playerStore.restoreFromDetachedAudio()
        case .channel(let channelID):
            var path = NavigationPath()
            path.append(WatchChannelRoute(channelID: channelID))
            navigationPath = path
            playerStore.restoreFromDetachedAudio()
        case .channels:
            navigationPath = NavigationPath()
            selectTab(.channels)
            playerStore.restoreFromDetachedAudio()
        case .favorites:
            navigationPath = NavigationPath()
            selectTab(.favorites)
            playerStore.restoreFromDetachedAudio()
        case .recent:
            navigationPath = NavigationPath()
            selectTab(.recent)
            playerStore.restoreFromDetachedAudio()
        }
        #else
        guard let destination = playerStore.restoreDestination else { return }
        switch destination {
        case .channels:
            appStore.selectedTab = .channels
        case .favorites:
            appStore.selectedTab = .favorites
        case .recent:
            appStore.selectedTab = .recent
        case .event, .channel:
            appStore.selectedTab = .live
        }
        #endif
    }

    #if !os(tvOS)
    private func openStreamingRadioSource() {
        guard !servers.isEmpty,
              !radioGridStore.playableStations(for: appStore.preferredRadioLanguages).isEmpty else {
            return
        }
        navigationPath = NavigationPath()
        appStore.selectedHomeFilter = .sportsRadio
        selectTab(.live)
    }

    private var radioBarBottomPadding: CGFloat {
        if !isRegularWidth && navigationPath.isEmpty {
            return FloatingLiquidGlassTabBar.compactBarHeight
                + FloatingLiquidGlassTabBar.compactBottomPadding
                + 8
        }
        return 12
    }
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

    private func handlePendingPiPRestore() {
        guard let destination = playerStore.consumePendingPiPRestore() else { return }
        switch destination {
        case .event(let event):
            var path = NavigationPath()
            path.append(event)
            navigationPath = path
        case .channel(let channelID):
            var path = NavigationPath()
            path.append(WatchChannelRoute(channelID: channelID))
            navigationPath = path
        case .channels:
            navigationPath = NavigationPath()
            selectTab(.channels)
        case .favorites:
            navigationPath = NavigationPath()
            selectTab(.favorites)
        case .recent:
            navigationPath = NavigationPath()
            selectTab(.recent)
        }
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
        let radioLangs = appStore.preferredRadioLanguages.map(\.rawValue).joined(separator: ",")
        return "\(serverStore.matchingRevision)|\(regions)|\(radioLangs)"
    }

    private func rematchAll() async {
        let bundle = serverStore.matchingInputsBundle(modelContext: modelContext)
        let epgByKey = serverStore.epgProgramsByKey(modelContext: modelContext)
        await sportsGridStore.rematchChannels(
            channels: bundle.tvChannels,
            serversByID: bundle.serversByID,
            preferredRegions: appStore.preferredRegions,
            epgProgramsByKey: epgByKey,
            prioritizeLiveEvents: true,
            homeFilter: appStore.selectedHomeFilter,
            deferCollapsedUpcoming: !appStore.watchableOnly
        )
        await radioGridStore.rematch(
            channels: bundle.radioChannels,
            serversByID: bundle.serversByID,
            preferredLanguages: appStore.preferredRadioLanguages
        )
    }

    private func scheduleForegroundRefresh() {
        guard foregroundRefreshTask == nil else { return }
        foregroundRefreshTask = Task {
            defer { foregroundRefreshTask = nil }
            await handleForegroundResume()
        }
    }

    private func handleForegroundResume() async {
        await cloudSyncStore.syncIfStale(
            modelContext: modelContext,
            appStore: appStore,
            serverStore: serverStore
        )

        let now = Date.now
        let needsSportsRefresh = sportsGridStore.shouldRefreshFeed(policy: Self.autoRefreshPolicy, now: now)
        let needsRadioRefresh = radioGridStore.isStale(now: now)

        if needsSportsRefresh || needsRadioRefresh {
            let bundle = serverStore.matchingInputsBundle(modelContext: modelContext)
            if needsSportsRefresh {
                let epgByKey = serverStore.epgProgramsByKey(modelContext: modelContext)
                await sportsGridStore.refreshFeedIfStale(
                    policy: Self.autoRefreshPolicy,
                    now: now,
                    channels: bundle.tvChannels,
                    serversByID: bundle.serversByID,
                    preferredRegions: appStore.preferredRegions,
                    epgProgramsByKey: epgByKey,
                    prioritizeLiveEvents: true,
                    homeFilter: appStore.selectedHomeFilter,
                    deferCollapsedUpcoming: !appStore.watchableOnly
                )
            }
            if needsRadioRefresh {
                await radioGridStore.refreshIfStale(
                    now: now,
                    channels: bundle.radioChannels,
                    serversByID: bundle.serversByID,
                    preferredLanguages: appStore.preferredRadioLanguages
                )
            }
        }

        await refreshStaleServerDataIfAllowed()
    }

    private func refreshStaleServerDataIfAllowed() async {
        guard !isPlaybackActiveForAutoRefresh else {
            hasDeferredStaleRefresh = true
            return
        }
        hasDeferredStaleRefresh = false
        await serverStore.refreshStaleDataIfNeeded(
            modelContext: modelContext,
            policy: Self.autoRefreshPolicy
        )
    }
}
