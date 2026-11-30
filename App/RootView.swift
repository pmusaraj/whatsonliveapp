import SwiftData
import SwiftUI

struct RootView: View {
    private static let normalizerVersionKey = "whatsonlive.normalizerVersion"
    private static let currentNormalizerVersion = 2
    private static let epgAutoSyncInterval: TimeInterval = 6 * 3600

    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @Environment(AppStore.self) private var appStore
    @Environment(ServerStore.self) private var serverStore
    @Environment(CloudSyncStore.self) private var cloudSyncStore
    @Environment(SportsGridStore.self) private var sportsGridStore

    @Query private var servers: [XtreamServer]

    @State private var hasCompletedInitialLoad = false

    var body: some View {
        @Bindable var bindableAppStore = appStore

        TabView(selection: $bindableAppStore.selectedTab) {
            #if os(tvOS)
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
            #else
            Tab("Live", systemImage: "dot.radiowaves.left.and.right", value: AppTab.live) {
                SportsGridView()
            }

            Tab("Schedule", systemImage: "calendar", value: AppTab.schedule) {
                ScheduleView()
            }

            Tab("Favorites", systemImage: "star.fill", value: AppTab.favorites) {
                FavoritesGuideView()
            }

            Tab("Channels", systemImage: "tv", value: AppTab.channels) {
                ChannelsBrowserView()
            }

            Tab("Settings", systemImage: "gearshape", value: AppTab.settings) {
                SettingsView()
            }
            #endif
        }
        .tint(Theme.accentBlue)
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
