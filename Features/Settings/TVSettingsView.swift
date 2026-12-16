#if os(tvOS)
import SwiftUI

struct TVSettingsView: View {
    @Environment(AppStore.self) private var appStore
    @Environment(CloudSyncStore.self) private var cloudSyncStore
    @Environment(ServerStore.self) private var serverStore
    @Environment(SportsGridStore.self) private var sportsGridStore

    let servers: [XtreamServer]
    let totalChannelsByServerID: [UUID: Int]
    let enabledChannelsByServerID: [UUID: Int]
    let appVersionLabel: String
    let onAddServer: () -> Void
    let onTriggerCloudSync: () -> Void
    let onRefreshFeed: () -> Void
    let onRateApp: () -> Void

    private var preferredRegionsSummary: String {
        let regions = appStore.preferredRegions
        if regions.count <= 3 {
            return regions.map(\.shortLabel).joined(separator: ", ")
        }
        let head = regions.prefix(3).map(\.shortLabel).joined(separator: ", ")
        return "\(head) +\(regions.count - 3)"
    }

    private var cloudSyncTrailingText: String {
        if case .synced = cloudSyncStore.status,
           let lastSyncedAt = cloudSyncStore.lastSyncedAt {
            return "Synced \(lastSyncedAt.formatted(.relative(presentation: .named)))"
        }
        return cloudSyncStore.status.label
    }

    private var scheduleTrailingText: String {
        if let generatedAt = sportsGridStore.feedGeneratedAt {
            return "Updated \(generatedAt.formatted(.relative(presentation: .named)))"
        }
        return "heywhatson.tv"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                serversSection
                iCloudSyncSection
                regionsSection
                playbackSection
                scheduleAndAboutSection
                footerView
            }
            .frame(maxWidth: 920, alignment: .leading)
            .padding(.horizontal, 24)
            .padding(.top, 28)
            .padding(.bottom, 56)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .clipped()
        .tvPinTopTabBar()
        .background(Theme.canvasBackground)
    }

    private var serversSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader("Servers & Playlists") {
                if !servers.isEmpty {
                    Button(action: onAddServer) {
                        Label("Add Server", systemImage: "plus")
                            .font(.caption)
                            .bold()
                            .foregroundStyle(Theme.accentBlue)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(Theme.accentBlue.opacity(0.14), in: Capsule())
                            .overlay {
                                Capsule()
                                    .strokeBorder(Theme.accentBlue.opacity(0.32), lineWidth: 0.75)
                            }
                    }
                    .buttonStyle(TVPillFocusButtonStyle())
                }
            }

            if servers.isEmpty {
                TVSettingsActionRow(
                    title: "+ Add Server or Playlist",
                    titleColor: Theme.accentBlue,
                    action: onAddServer
                )
            } else {
                VStack(spacing: 10) {
                    ForEach(servers) { server in
                        NavigationLink(value: SettingsRoute.serverDetail(server.id)) {
                            TVSettingsRowSurface(
                                title: server.name,
                                leadingDotToken: server.colorToken,
                                leadingDotServerName: server.name,
                                trailingText: serverSummary(for: server),
                                showsChevron: true,
                                isLoading: serverStore.isSyncing(server.id)
                            )
                        }
                        .buttonStyle(CardPressButtonStyle(focusedScale: 1.018, cornerRadius: 15))
                    }
                }
            }
        }
        .focusSection()
    }

    private var iCloudSyncSection: some View {
        @Bindable var bindableCloudSyncStore = cloudSyncStore

        return VStack(alignment: .leading, spacing: 10) {
            sectionHeader("iCloud Sync")

            VStack(spacing: 10) {
                TVSettingsToggleRow(
                    title: "iCloud Sync",
                    isOn: $bindableCloudSyncStore.isSyncEnabled
                )

                if cloudSyncStore.isSyncEnabled {
                    TVSettingsActionRow(
                        title: "Sync Now",
                        trailingText: cloudSyncTrailingText,
                        trailingColor: Theme.textTertiary,
                        isLoading: cloudSyncStore.status == .syncing,
                        action: onTriggerCloudSync
                    )
                }
            }
        }
        .focusSection()
    }

    private var regionsSection: some View {
        @Bindable var bindableAppStore = appStore

        return VStack(alignment: .leading, spacing: 10) {
            sectionHeader("Regions & Guide")

            VStack(spacing: 10) {
                NavigationLink(value: SettingsRoute.preferredRegions) {
                    TVSettingsRowSurface(
                        title: "Preferred Regions",
                        trailingText: preferredRegionsSummary,
                        showsChevron: true
                    )
                }
                .buttonStyle(CardPressButtonStyle(focusedScale: 1.018, cornerRadius: 15))

                TVSettingsToggleRow(
                    title: "Watchable Events Only",
                    isOn: $bindableAppStore.watchableOnly
                )
            }
        }
        .focusSection()
    }

    private var playbackSection: some View {
        @Bindable var bindableAppStore = appStore

        return VStack(alignment: .leading, spacing: 10) {
            sectionHeader("Playback")

            VStack(spacing: 10) {
                TVSettingsActionRow(
                    title: "Player Engine",
                    trailingText: appStore.preferredEngine.shortName,
                    action: cyclePlayerEngine
                )

                TVSettingsToggleRow(
                    title: "Auto-Play Best Channel",
                    isOn: $bindableAppStore.autoPlayTopChannel
                )

                TVSettingsToggleRow(
                    title: "Hardware Deinterlacing",
                    isOn: $bindableAppStore.hardwareDeinterlace
                )
            }
        }
        .focusSection()
    }

    private var scheduleAndAboutSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader("Schedule & About")

            VStack(spacing: 10) {
                NavigationLink(value: SettingsRoute.diagnostics) {
                    TVSettingsRowSurface(
                        title: "Match Diagnostics",
                        showsChevron: true
                    )
                }
                .buttonStyle(CardPressButtonStyle(focusedScale: 1.018, cornerRadius: 15))

                TVSettingsActionRow(
                    title: "Refresh Sports Schedule",
                    trailingText: scheduleTrailingText,
                    trailingColor: Theme.textSecondary,
                    isLoading: sportsGridStore.isLoading,
                    action: onRefreshFeed
                )

                TVSettingsActionRow(
                    title: "Rate What's On Live",
                    trailingText: "QR Code",
                    trailingColor: Theme.textSecondary,
                    action: onRateApp
                )
            }
        }
        .focusSection()
    }

    private var footerView: some View {
        VStack(spacing: 6) {
            Text("What's On Live \(appVersionLabel)   ·   heywhatson.tv/privacy   ·   heywhatson.tv/support")
                .font(.caption)
                .foregroundStyle(Theme.textTertiary)
                .multilineTextAlignment(.center)

            Text("Does not provide, host, or include TV channels, playlists, or media streams. Connect your own authorized server or playlist.")
                .font(.caption2)
                .foregroundStyle(Theme.textTertiary.opacity(0.75))
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 12)
    }

    private func sectionHeader(
        _ title: String,
        @ViewBuilder trailing: () -> some View = { EmptyView() }
    ) -> some View {
        HStack {
            Text(title.uppercased())
                .font(.caption)
                .bold()
                .tracking(1.4)
                .foregroundStyle(Theme.textTertiary)

            Spacer(minLength: 12)

            trailing()
        }
        .padding(.horizontal, 6)
    }

    private func serverSummary(for server: XtreamServer) -> String {
        let enabled = enabledChannelsByServerID[server.id] ?? 0
        let total = totalChannelsByServerID[server.id] ?? 0
        let kindOrStatus = server.sourceKind == .m3u ? "M3U" : server.accountStatus
        if enabled == 0 && total > 0 {
            return "\(kindOrStatus) · 0/\(total.formatted()) ch"
        }
        return "\(kindOrStatus) · \(enabled.formatted()) ch"
    }

    private func cyclePlayerEngine() {
        let all = PlaybackEngineType.allCases
        guard let currentIndex = all.firstIndex(of: appStore.preferredEngine) else {
            appStore.preferredEngine = .vlc
            return
        }
        let nextIndex = (currentIndex + 1) % all.count
        appStore.preferredEngine = all[nextIndex]
    }
}
#endif
