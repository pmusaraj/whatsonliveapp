import SwiftData
import SwiftUI

struct SettingsView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(AppStore.self) private var appStore
    @Environment(ServerStore.self) private var serverStore
    @Environment(CloudSyncStore.self) private var cloudSyncStore
    @Environment(SportsGridStore.self) private var sportsGridStore
    @Environment(RadioGridStore.self) private var radioGridStore

    @Query(sort: \XtreamServer.createdAt) private var servers: [XtreamServer]

    @State private var showingAddServer = false
    #if os(tvOS)
    @State private var showingRateApp = false
    #else
    @State private var syncError: String?
    @State private var isShowingSyncError = false
    #endif
    @State private var totalChannelsByServerID: [UUID: Int] = [:]
    @State private var enabledChannelsByServerID: [UUID: Int] = [:]

    private var countsReloadKey: String {
        "\(serverStore.catalogRevision)|\(serverStore.matchingRevision)|\(servers.count)"
    }

    private var appVersionLabel: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "1.0.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }

    var body: some View {
        #if os(tvOS)
        NavigationStack {
            TVSettingsView(
                servers: servers,
                totalChannelsByServerID: totalChannelsByServerID,
                enabledChannelsByServerID: enabledChannelsByServerID,
                appVersionLabel: appVersionLabel,
                onAddServer: { showingAddServer = true },
                onTriggerCloudSync: triggerCloudSync,
                onRefreshFeed: refreshFeed,
                onRateApp: { showingRateApp = true }
            )
            .toolbar(.hidden, for: .navigationBar)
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
        .fullScreenCover(isPresented: $showingAddServer) {
            AddXtreamServerView(editingServer: nil)
        }
        .fullScreenCover(isPresented: $showingRateApp) {
            TVRateAppView()
        }
        .task(id: countsReloadKey) {
            refreshServerCounts()
        }
        #else
        settingsContent
        #endif
    }

    #if !os(tvOS)
    private var settingsContent: some View {
        @Bindable var bindableAppStore = appStore
        @Bindable var bindableCloudSyncStore = cloudSyncStore

        return VStack(spacing: 0) {
                EditorialScreenHeader(title: "Settings") {
                    EditorialHeaderIconButton(
                        title: "Add Server",
                        systemImage: "plus",
                        action: { showingAddServer = true }
                    )
                }

                List {
                    Section("Servers & Playlists") {
                        if servers.isEmpty {
                            Button {
                                showingAddServer = true
                            } label: {
                                Label("Add Server or Playlist", systemImage: "plus.circle.fill")
                                    .foregroundStyle(Theme.accentBlue)
                            }
                            .listRowBackground(Theme.surfacePrimary)
                        } else {
                            ForEach(servers) { server in
                                NavigationLink(value: SettingsRoute.serverDetail(server.id)) {
                                    ServerStatusCard(
                                        server: server,
                                        totalChannels: totalChannelsByServerID[server.id] ?? 0,
                                        enabledChannels: enabledChannelsByServerID[server.id] ?? 0,
                                        isSyncing: serverStore.isSyncing(server.id),
                                        onSyncNow: { syncServer(server) }
                                    )
                                }
                                .listRowBackground(Theme.surfacePrimary)
                            }
                        }
                    }

                    Section {
                        Toggle("iCloud Sync", isOn: $bindableCloudSyncStore.isSyncEnabled)
                            .tint(Theme.statusGreen)
                            .listRowBackground(Theme.surfacePrimary)

                        if cloudSyncStore.isSyncEnabled {
                            LabeledContent("Status", value: cloudSyncStore.status.label)
                                .listRowBackground(Theme.surfacePrimary)

                            if let lastSyncedAt = cloudSyncStore.lastSyncedAt {
                                LabeledContent("Last Synced") {
                                    Text(lastSyncedAt, format: .relative(presentation: .named))
                                        .foregroundStyle(Theme.textSecondary)
                                }
                                .listRowBackground(Theme.surfacePrimary)
                            }

                            Button {
                                triggerCloudSync()
                            } label: {
                                HStack {
                                    Text("Sync Now")
                                    Spacer()
                                    if cloudSyncStore.status == .syncing {
                                        ProgressView()
                                            .platformSmallControlSize()
                                    }
                                }
                            }
                            .disabled(cloudSyncStore.status == .syncing)
                            .listRowBackground(Theme.surfacePrimary)
                        }
                    } header: {
                        Text("iCloud Sync")
                    } footer: {
                        Text("Syncs your servers (with encrypted credentials), enabled categories, favorites, recently watched channels, and preferences across iPhone, iPad, and Apple TV.")
                    }

                    Section("Regions & Grid") {
                        NavigationLink(value: SettingsRoute.preferredRegions) {
                            LabeledContent(
                                "Preferred Regions",
                                value: appStore.preferredRegions.map(\.shortLabel).joined(separator: ", ")
                            )
                        }
                        .listRowBackground(Theme.surfacePrimary)

                        Toggle("Watchable Events Only", isOn: $bindableAppStore.watchableOnly)
                            .tint(Theme.statusGreen)
                            .listRowBackground(Theme.surfacePrimary)
                    }

                    Section {
                        NavigationLink(value: SettingsRoute.radioLanguages) {
                            LabeledContent(
                                "Radio Languages",
                                value: appStore.preferredRadioLanguages.map(\.shortLabel).joined(separator: ", ")
                            )
                        }
                        .listRowBackground(Theme.surfacePrimary)

                        LabeledContent("Matched Stations", value: "\(radioGridStore.playableStations(for: appStore.preferredRadioLanguages).count)")
                            .listRowBackground(Theme.surfacePrimary)
                    } header: {
                        Text("CarPlay & Radio")
                    } footer: {
                        Text("CarPlay streams globally available live soccer radio multiplexes matched from your connected playlists.")
                    }

                    Section {
                        Picker("Player Engine", selection: $bindableAppStore.preferredEngine) {
                            ForEach(PlaybackEngineType.allCases) { engine in
                                Text(engine.displayName).tag(engine)
                            }
                        }
                        .listRowBackground(Theme.surfacePrimary)

                        Toggle("Auto-Play Best Channel", isOn: $bindableAppStore.autoPlayTopChannel)
                            .tint(Theme.statusGreen)
                            .listRowBackground(Theme.surfacePrimary)

                        Toggle("Hardware Deinterlacing", isOn: $bindableAppStore.hardwareDeinterlace)
                            .tint(Theme.statusGreen)
                            .listRowBackground(Theme.surfacePrimary)
                    } header: {
                        Text("Playback")
                    } footer: {
                        #if !os(tvOS)
                        Text("Automatically moves playback into Picture in Picture when minimizing or backgrounding the app.")
                        #endif
                    }

                    Section("Schedule Data Source") {
                        LabeledContent("Provider", value: "heywhatson.tv")
                            .listRowBackground(Theme.surfacePrimary)

                        if let generatedAt = sportsGridStore.feedGeneratedAt {
                            LabeledContent("Last Updated") {
                                Text(generatedAt, format: .relative(presentation: .named))
                                    .foregroundStyle(Theme.textSecondary)
                            }
                            .listRowBackground(Theme.surfacePrimary)
                        }

                        NavigationLink(value: SettingsRoute.diagnostics) {
                            Label("Match Diagnostics", systemImage: "waveform.path.ecg")
                        }
                        .listRowBackground(Theme.surfacePrimary)

                        Button {
                            refreshFeed()
                        } label: {
                            HStack {
                                Text("Refresh Sports Schedule")
                                Spacer()
                                if sportsGridStore.isLoading {
                                    ProgressView()
                                        .platformSmallControlSize()
                                }
                            }
                        }
                        .disabled(sportsGridStore.isLoading)
                        .listRowBackground(Theme.surfacePrimary)
                    }

                    Section {
                        LabeledContent("Version", value: appVersionLabel)
                            .listRowBackground(Theme.surfacePrimary)

                        #if !os(tvOS)
                        if let writeReviewURL = AppStoreLinks.writeReviewURL {
                            Link(destination: writeReviewURL) {
                                Label("Rate What's On Live", systemImage: "star")
                            }
                            .listRowBackground(Theme.surfacePrimary)
                        }

                        if let privacyURL = AppStoreLinks.privacyURL {
                            Link(destination: privacyURL) {
                                Label("Privacy Policy", systemImage: "hand.raised")
                            }
                            .listRowBackground(Theme.surfacePrimary)
                        }

                        if let supportURL = AppStoreLinks.supportURL {
                            Link(destination: supportURL) {
                                Label("Support & FAQ", systemImage: "questionmark.circle")
                            }
                            .listRowBackground(Theme.surfacePrimary)
                        }
                        #else
                        LabeledContent("Privacy Policy", value: "heywhatson.tv/privacy")
                            .listRowBackground(Theme.surfacePrimary)

                        LabeledContent("Support", value: "heywhatson.tv/support")
                            .listRowBackground(Theme.surfacePrimary)
                        #endif
                    } header: {
                        Text("About")
                    } footer: {
                        Text("What's On Live is a live sports schedule guide and media player. It does not provide, host, or include any TV channels, playlists, or media streams. You must connect your own authorized Xtream server or M3U playlist.")
                    }
                }
                .platformGroupedListStyle()
                .platformHideScrollBackground()
                .platformCompactListTopMargin()
                .platformTabBarBottomClearance()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(Theme.canvasBackground)
            .sheet(isPresented: $showingAddServer) {
                AddXtreamServerView(editingServer: nil)
            }
            .task(id: countsReloadKey) {
                refreshServerCounts()
            }
            .alert("Sync Error", isPresented: $isShowingSyncError) {
            } message: {
                Text(syncError ?? "")
            }
    }
    #endif

    private func refreshServerCounts() {
        let categories = (try? modelContext.fetch(FetchDescriptor<LiveCategory>())) ?? []
        let enabledKeys = Set(
            categories
                .filter(\.isEnabled)
                .map { "\($0.serverID.uuidString):\($0.categoryID)" }
        )

        var channelDescriptor = FetchDescriptor<LiveChannel>()
        channelDescriptor.propertiesToFetch = [\.serverID, \.categoryID]
        let channels = (try? modelContext.fetch(channelDescriptor)) ?? []

        var totals: [UUID: Int] = [:]
        var enabledTotals: [UUID: Int] = [:]
        for channel in channels {
            totals[channel.serverID, default: 0] += 1
            if enabledKeys.contains("\(channel.serverID.uuidString):\(channel.categoryID)") {
                enabledTotals[channel.serverID, default: 0] += 1
            }
        }
        totalChannelsByServerID = totals
        enabledChannelsByServerID = enabledTotals
    }

    #if !os(tvOS)
    private func syncServer(_ server: XtreamServer) {
        Task {
            do {
                try await serverStore.syncServer(server, modelContext: modelContext)
            } catch {
                syncError = error.localizedDescription
                isShowingSyncError = true
            }
        }
    }
    #endif

    private func triggerCloudSync() {
        Task {
            await cloudSyncStore.syncNow(
                modelContext: modelContext,
                appStore: appStore,
                serverStore: serverStore
            )
        }
    }

    private func refreshFeed() {
        Task {
            let bundle = serverStore.matchingInputsBundle(modelContext: modelContext)
            let epgByKey = serverStore.epgProgramsByKey(modelContext: modelContext)
            await sportsGridStore.refreshFeed(
                forceRefresh: true,
                channels: bundle.tvChannels,
                serversByID: bundle.serversByID,
                preferredRegions: appStore.preferredRegions,
                epgProgramsByKey: epgByKey
            )
            await radioGridStore.refreshFeed(
                forceRefresh: true,
                channels: bundle.radioChannels,
                serversByID: bundle.serversByID,
                preferredLanguages: appStore.preferredRadioLanguages
            )
        }
    }
}
