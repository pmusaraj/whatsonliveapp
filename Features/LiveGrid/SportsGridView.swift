import SwiftData
import SwiftUI

struct SportsGridView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(AppStore.self) private var appStore
    @Environment(ServerStore.self) private var serverStore
    @Environment(SportsGridStore.self) private var sportsGridStore

    @Query private var servers: [XtreamServer]

    @State private var searchText = ""
    @State private var showingAddServer = false

    var body: some View {
        #if os(tvOS)
        NavigationStack {
            gridContent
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
                let editorsPicksCount = sportsGridStore.editorsPicksCount(
                    at: now,
                    watchableOnly: appStore.watchableOnly
                )
                let allEventsCount = sportsGridStore.allVisibleEventsCount(
                    at: now,
                    watchableOnly: appStore.watchableOnly
                )
                let allLiveCount = sportsGridStore.liveNowEvents(
                    at: now,
                    filter: .all,
                    watchableOnly: appStore.watchableOnly,
                    searchText: ""
                ).count
                let sportCounts = sportsGridStore.sportFilterCounts(
                    at: now,
                    watchableOnly: appStore.watchableOnly
                )
                let liveEvents = sportsGridStore.liveNowEvents(
                    at: now,
                    filter: appStore.selectedHomeFilter,
                    watchableOnly: appStore.watchableOnly,
                    searchText: searchText
                )
                let soonEvents = sportsGridStore.startingSoonEvents(
                    at: now,
                    filter: appStore.selectedHomeFilter,
                    watchableOnly: appStore.watchableOnly,
                    searchText: searchText
                )
                let laterEvents = sportsGridStore.laterEvents(
                    at: now,
                    filter: appStore.selectedHomeFilter,
                    watchableOnly: appStore.watchableOnly,
                    searchText: searchText
                )

                VStack(spacing: 0) {
                    #if !os(tvOS)
                    EditorialScreenHeader(title: .masthead(hasLiveEvents: allLiveCount > 0)) {
                        if appStore.watchableOnly {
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
                        if allEventsCount > 0 {
                            SportFilterBar(
                                editorsPicksCount: editorsPicksCount,
                                allEventsCount: allEventsCount,
                                sportCounts: sportCounts,
                                selectedFilter: $bindableAppStore.selectedHomeFilter
                            )
                        }
                    }
                    #endif

                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            #if os(tvOS)
                            HStack(spacing: 12) {
                                if allEventsCount > 0 {
                                    SportFilterBar(
                                        editorsPicksCount: editorsPicksCount,
                                        allEventsCount: allEventsCount,
                                        sportCounts: sportCounts,
                                        selectedFilter: $bindableAppStore.selectedHomeFilter,
                                        horizontalPadding: 0
                                    )
                                } else {
                                    Spacer(minLength: 0)
                                }

                                tvUtilityControls
                            }
                            .padding(.horizontal, Theme.screenPadding)
                            .focusSection()
                            #endif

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
                            } else if liveEvents.isEmpty && soonEvents.isEmpty && laterEvents.isEmpty {
                                if !searchText.isEmpty {
                                    ContentUnavailableView.search
                                        .frame(maxWidth: .infinity, minHeight: 260)
                                } else if appStore.selectedHomeFilter == .editorsPicks && allEventsCount > 0 {
                                    ContentUnavailableView {
                                        Label("No Editor's Picks Right Now", systemImage: "sparkles")
                                    } description: {
                                        Text("There are ^[\(allEventsCount) live and upcoming event](inflect: true) available in All Sports.")
                                    } actions: {
                                        Button("Show All Sports") {
                                            appStore.selectedHomeFilter = .all
                                        }
                                        .buttonStyle(.borderedProminent)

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
                                        now: now
                                    )
                                }

                                if !laterEvents.isEmpty {
                                    SportsGridSection(
                                        title: "UPCOMING",
                                        showsLiveIndicator: false,
                                        events: laterEvents,
                                        matchedChannelsByEventID: sportsGridStore.matchedChannelsByEventID,
                                        isResolvingChannels: sportsGridStore.isResolvingChannels,
                                        now: now
                                    )
                                }
                            }
                        }
                        #if os(tvOS)
                        .padding(.top, 4)
                        .padding(.bottom, 24)
                        #else
                        .padding(.top, 10)
                        .padding(.bottom, 16)
                        #endif
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .platformVisibleScrollBackground()
                    .platformRefreshable {
                        await reloadFeed(force: true)
                    }
                }
                .background(Theme.canvasBackground)
            }
    }

    #if os(tvOS)
    @ViewBuilder
    private var tvUtilityControls: some View {
        HStack(spacing: 8) {
            if !servers.isEmpty {
                NavigationLink {
                    PPVChannelsView()
                } label: {
                    Label("PPV", systemImage: "ticket")
                        .font(.subheadline)
                        .foregroundStyle(Theme.textPrimary)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .frame(minHeight: 48)
                        .background(Theme.surfacePrimary, in: Capsule())
                        .overlay {
                            Capsule()
                                .strokeBorder(Theme.borderHairline, lineWidth: 0.5)
                        }
                }
                .buttonStyle(TVPillFocusButtonStyle())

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
        let inputs = serverStore.matchingInputs(modelContext: modelContext)
        let epgByKey = serverStore.epgProgramsByKey(modelContext: modelContext)
        await sportsGridStore.refreshFeed(
            forceRefresh: force,
            channels: inputs.channels,
            serversByID: inputs.serversByID,
            preferredRegions: appStore.preferredRegions,
            epgProgramsByKey: epgByKey
        )
    }
}
