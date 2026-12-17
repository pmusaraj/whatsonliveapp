import SwiftData
import SwiftUI

struct SportsGridView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(AppStore.self) private var appStore
    @Environment(ServerStore.self) private var serverStore
    @Environment(SportsGridStore.self) private var sportsGridStore
    @Environment(RadioGridStore.self) private var radioGridStore

    @Query private var servers: [XtreamServer]

    @State private var searchText = ""
    @State private var showingAddServer = false
    @State private var upcomingExpandedOverride: Bool?

    static func defaultUpcomingCollapsed(liveEventCount: Int) -> Bool {
        liveEventCount >= 2
    }

    var body: some View {
        #if os(tvOS)
        NavigationStack {
            gridContent
                .tvPinTopTabBar()
                .toolbar(.hidden, for: .navigationBar)
                .navigationDestination(for: SportsEvent.self) { event in
                    WatchEventView(initialEvent: event)
                }
        }
        .fullScreenCover(isPresented: $showingAddServer) {
            AddXtreamServerView(editingServer: nil)
        }
        #else
        gridContent
            .sheet(isPresented: $showingAddServer) {
                AddXtreamServerView(editingServer: nil)
            }
        #endif
    }

    private var gridContent: some View {
        @Bindable var bindableAppStore = appStore

        return TimelineView(.everyMinute) { context in
                let now = context.date
                let snapshot = sportsGridStore.displaySnapshot(
                    at: now,
                    filter: appStore.selectedHomeFilter,
                    watchableOnly: appStore.watchableOnly,
                    searchText: searchText,
                    upcomingExpandedOverride: upcomingExpandedOverride
                )
                let editorsPicksCount = snapshot.editorsPicksCount
                let allEventsCount = snapshot.allEventsCount
                let allLiveCount = snapshot.allLiveCount
                let sportCounts = snapshot.sportCounts
                let liveEvents = snapshot.liveEvents
                let soonEvents = snapshot.soonEvents
                let isUpcomingCollapsed = snapshot.isUpcomingCollapsed
                let laterEvents = snapshot.laterEvents
                let laterEventsCount = snapshot.laterEventsCount
                let needsUpcomingResolved = !isUpcomingCollapsed || appStore.watchableOnly
                let radioStations: [MatchedRadioStation] = servers.isEmpty
                    ? []
                    : radioGridStore.playableStations(for: appStore.preferredRadioLanguages)

                VStack(spacing: 0) {
                    #if os(tvOS)
                    HStack(spacing: 12) {
                        if allEventsCount > 0 {
                            SportFilterBar(
                                editorsPicksCount: editorsPicksCount,
                                sports: snapshot.sports,
                                selectedFilter: $bindableAppStore.selectedHomeFilter,
                                horizontalPadding: 0
                            )
                        } else {
                            Spacer(minLength: 0)
                        }

                        tvUtilityControls
                    }
                    .padding(.horizontal, Theme.screenPadding)
                    .padding(.top, 4)
                    .padding(.bottom, 6)
                    .background(Theme.canvasBackground)
                    .focusSection()
                    #else
                    EditorialScreenHeader(title: .masthead(hasLiveEvents: allLiveCount > 0)) {
                        if appStore.watchableOnly && appStore.selectedHomeFilter != .sportsRadio {
                            HStack(spacing: 4) {
                                Circle()
                                    .fill(Theme.statusGreen)
                                    .frame(width: 4.5, height: 4.5)

                                Text("WATCHABLE")
                                    .font(.system(size: 9, weight: .semibold))
                                    .tracking(0.9)
                                    .foregroundStyle(Theme.statusGreen)
                            }
                        }
                    } filterBar: {
                        if allEventsCount > 0 || !radioStations.isEmpty {
                            SportFilterBar(
                                editorsPicksCount: editorsPicksCount,
                                radioStationCount: radioStations.count,
                                sports: snapshot.sports,
                                selectedFilter: $bindableAppStore.selectedHomeFilter
                            )
                        }
                    }
                    #endif

                    if appStore.selectedHomeFilter == .sportsRadio && !radioStations.isEmpty {
                        SportsRadioView(stations: radioStations)
                    } else {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 16) {

                                if servers.isEmpty {
                                    ConnectServerBannerView {
                                        showingAddServer = true
                                    }
                                    .padding(.horizontal, Theme.screenPadding)
                                }

                                if sportsGridStore.isLoading && sportsGridStore.events.isEmpty {
                                    ProgressView("Loading live sports schedule...")
                                        .frame(maxWidth: .infinity, minHeight: 220)
                                } else if let error = sportsGridStore.errorMessage, sportsGridStore.events.isEmpty {
                                    ContentUnavailableView {
                                        Label("Could Not Load Schedule", systemImage: "wifi.exclamationmark")
                                    } description: {
                                        Text(error)
                                    } actions: {
                                        Button("Retry") {
                                            Task {
                                                await reloadFeed(force: true)
                                            }
                                        }
                                        .buttonStyle(.borderedProminent)
                                    }
                                    .frame(maxWidth: .infinity, minHeight: 260)
                                } else if liveEvents.isEmpty && soonEvents.isEmpty && laterEventsCount == 0 {
                                    if !searchText.isEmpty {
                                        ContentUnavailableView.search
                                            .frame(maxWidth: .infinity, minHeight: 260)
                                    } else if appStore.selectedHomeFilter == .editorsPicks && allEventsCount > 0 {
                                        ContentUnavailableView {
                                            Label("No Editor's Picks Right Now", systemImage: "sparkles")
                                        } description: {
                                            if let topSport = sportCounts.first {
                                                Text("There are ^[\(allEventsCount) live and upcoming event](inflect: true) available across sport tabs starting with \(topSport.sport).")
                                            } else {
                                                Text("Turn off Watchable Only or switch tabs to browse live and upcoming events.")
                                            }
                                        } actions: {
                                            if let topSport = sportCounts.first {
                                                Button("Browse \(topSport.sport)") {
                                                    appStore.selectedHomeFilter = .sport(topSport.sport)
                                                }
                                                .buttonStyle(.borderedProminent)
                                            }

                                            if appStore.watchableOnly {
                                                Button("Show All Events") {
                                                    appStore.watchableOnly = false
                                                }
                                                .buttonStyle(.bordered)
                                            }
                                        }
                                        .frame(maxWidth: .infinity, minHeight: 260)
                                    } else {
                                        ContentUnavailableView {
                                            Label("No Events Available", systemImage: "sportscourt")
                                        } description: {
                                            Text(appStore.watchableOnly
                                                ? "Turn off Watchable Only or sync more server categories to see upcoming sports."
                                                : {
                                                    #if os(tvOS)
                                                    "Select Refresh to update the live sports guide."
                                                    #else
                                                    "Pull down to refresh the live sports guide."
                                                    #endif
                                                }())
                                        } actions: {
                                            if appStore.watchableOnly {
                                                Button("Show All Events") {
                                                    appStore.watchableOnly = false
                                                }
                                                .buttonStyle(.bordered)
                                            }
                                        }
                                        .frame(maxWidth: .infinity, minHeight: 260)
                                    }
                                } else {
                                    if !liveEvents.isEmpty {
                                        SportsGridSection(
                                            title: "LIVE NOW",
                                            showsLiveIndicator: true,
                                            events: liveEvents,
                                            matchedChannelsByEventID: sportsGridStore.matchedChannelsByEventID,
                                            isResolvingChannels: sportsGridStore.isResolvingChannels,
                                            resolvedEventIDs: sportsGridStore.resolvedEventIDs,
                                            now: now
                                        )
                                    }

                                    if !soonEvents.isEmpty {
                                        SportsGridSection(
                                            title: "STARTING SOON",
                                            showsLiveIndicator: false,
                                            events: soonEvents,
                                            matchedChannelsByEventID: sportsGridStore.matchedChannelsByEventID,
                                            isResolvingChannels: sportsGridStore.isResolvingChannels,
                                            resolvedEventIDs: sportsGridStore.resolvedEventIDs,
                                            now: now
                                        )
                                    }

                                    if laterEventsCount > 0 {
                                        SportsGridSection(
                                            title: "UPCOMING",
                                            showsLiveIndicator: false,
                                            events: laterEvents,
                                            matchedChannelsByEventID: sportsGridStore.matchedChannelsByEventID,
                                            isResolvingChannels: sportsGridStore.isResolvingChannels,
                                            resolvedEventIDs: sportsGridStore.resolvedEventIDs,
                                            now: now,
                                            eventCountOverride: laterEventsCount,
                                            isCollapsible: true,
                                            isCollapsed: isUpcomingCollapsed,
                                            onToggleCollapse: {
                                                let currentlyExpanded = !isUpcomingCollapsed
                                                withAnimation(.snappy(duration: 0.22)) {
                                                    upcomingExpandedOverride = !currentlyExpanded
                                                }
                                                if !currentlyExpanded {
                                                    sportsGridStore.matchDeferredUpcomingIfNeeded()
                                                }
                                            }
                                        )
                                    }
                                }
                            }
                            #if os(tvOS)
                            .padding(.top, 16)
                            .padding(.bottom, 24)
                            #else
                            .padding(.top, 10)
                            .padding(.bottom, 16)
                            #endif
                        }
                        #if os(tvOS)
                        .clipped()
                        #endif
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .platformVisibleScrollBackground()
                        .platformTabBarBottomClearance()
                        .platformRefreshable {
                            await reloadFeed(force: true)
                        }
                    }
                }
                .background(Theme.canvasBackground)
                .onAppear {
                    if needsUpcomingResolved {
                        sportsGridStore.matchDeferredUpcomingIfNeeded()
                    }
                }
                .onChange(of: needsUpcomingResolved) { _, shouldResolve in
                    if shouldResolve {
                        sportsGridStore.matchDeferredUpcomingIfNeeded()
                    }
                }
                .onChange(of: sportsGridStore.hasDeferredUpcomingMatches) { _, hasDeferred in
                    if hasDeferred && needsUpcomingResolved {
                        sportsGridStore.matchDeferredUpcomingIfNeeded()
                    }
                }
                .onChange(of: sportCounts.map(\.sport)) { _, available in
                    if case .sport(let selected) = appStore.selectedHomeFilter, !available.contains(selected) {
                        appStore.selectedHomeFilter = .editorsPicks
                    }
                }
                .onChange(of: radioStations.isEmpty, initial: true) { _, isEmpty in
                    if isEmpty && appStore.selectedHomeFilter == .sportsRadio {
                        appStore.selectedHomeFilter = .editorsPicks
                    }
                }
                .onChange(of: appStore.selectedHomeFilter) {
                    upcomingExpandedOverride = nil
                }
            }
    }

    #if os(tvOS)
    @ViewBuilder
    private var tvUtilityControls: some View {
        HStack(spacing: 8) {
            if !servers.isEmpty {
                Button {
                    appStore.watchableOnly.toggle()
                } label: {
                    Label(
                        "Watchable",
                        systemImage: appStore.watchableOnly ? "checkmark.circle.fill" : "line.3.horizontal.decrease.circle"
                    )
                    .font(.subheadline)
                    .bold(appStore.watchableOnly)
                    .foregroundStyle(appStore.watchableOnly ? Theme.statusGreen : Theme.textPrimary)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .frame(minHeight: 48)
                    .background(
                        appStore.watchableOnly ? Theme.statusGreen.opacity(0.16) : Theme.surfacePrimary,
                        in: Capsule()
                    )
                    .overlay {
                        Capsule()
                            .strokeBorder(
                                appStore.watchableOnly ? Theme.statusGreen.opacity(0.6) : Theme.borderHairline,
                                lineWidth: 0.75
                            )
                    }
                }
                .buttonStyle(TVPillFocusButtonStyle())
                .accessibilityValue(appStore.watchableOnly ? "On" : "Off")
            }

            Button {
                Task {
                    await reloadFeed(force: true)
                }
            } label: {
                Group {
                    if sportsGridStore.isLoading {
                        ProgressView()
                    } else {
                        Image(systemName: "arrow.clockwise")
                            .font(.subheadline)
                    }
                }
                .foregroundStyle(Theme.textPrimary)
                .frame(width: 48, height: 48)
                .background(Theme.surfacePrimary, in: Circle())
                .overlay {
                    Circle()
                        .strokeBorder(Theme.borderHairline, lineWidth: 0.5)
                }
            }
            .buttonStyle(TVPillFocusButtonStyle())
            .accessibilityLabel("Refresh")
        }
    }
    #endif

    private func reloadFeed(force: Bool) async {
        let bundle = serverStore.matchingInputsBundle(modelContext: modelContext)
        let epgByKey = serverStore.epgProgramsByKey(modelContext: modelContext)
        async let sportsRefresh: Void = sportsGridStore.refreshFeed(
            forceRefresh: force,
            channels: bundle.tvChannels,
            serversByID: bundle.serversByID,
            preferredRegions: appStore.preferredRegions,
            epgProgramsByKey: epgByKey,
            prioritizeLiveEvents: true,
            homeFilter: appStore.selectedHomeFilter,
            deferCollapsedUpcoming: !appStore.watchableOnly
        )
        async let radioRefresh: Void = radioGridStore.refreshFeed(
            forceRefresh: force,
            channels: bundle.radioChannels,
            serversByID: bundle.serversByID,
            preferredLanguages: appStore.preferredRadioLanguages
        )
        _ = await (sportsRefresh, radioRefresh)
    }
}
