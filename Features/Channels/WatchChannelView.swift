import SwiftData
import SwiftUI

struct WatchChannelView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.modelContext) private var modelContext
    @Environment(AppStore.self) private var appStore
    @Environment(ServerStore.self) private var serverStore
    @Environment(SportsGridStore.self) private var sportsGridStore
    @Environment(PlayerStore.self) private var playerStore

    let channel: LiveChannel
    let server: XtreamServer
    var isPresentedModally = false

    @Query private var servers: [XtreamServer]
    @State private var upcomingPrograms: [GuideProgram] = []
    @State private var fullscreenController = FullscreenPresentationController()

    private var usesSplitLayout: Bool {
        #if os(tvOS)
        false
        #else
        !isPresentedModally && !OrientationManager.isPhone && horizontalSizeClass == .regular
        #endif
    }

    private var channelSubtitle: String {
        channel.categoryName.isEmpty ? server.name : "\(server.name) · \(channel.categoryName)"
    }

    private var matchedChannel: MatchedChannel {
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

    private var serversByID: [UUID: ServerSummary] {
        Dictionary(uniqueKeysWithValues: servers.map { ($0.id, $0.toSummary()) })
    }

    private var isCurrentChannelOwningPlayback: Bool {
        playerStore.hasActiveSession(forChannelID: channel.id)
    }

    var body: some View {
        applyNavigationChrome(mainContent)
            .background(Theme.canvasBackground)
            .navigationTitle(channel.normalizedName)
            .platformInlineNavigationTitle()
            .task(id: channel.id) {
                startPlaybackIfNeeded()
            }
            .task(id: "\(channel.id)|\(serverStore.epgRevision)") {
                await loadUpcomingSchedule()
            }
            .fullscreenPlaybackPresentation(
                controller: fullscreenController,
                ownsActivePlayback: isCurrentChannelOwningPlayback,
                channels: [matchedChannel],
                onSelectChannel: { _ in },
                onToggleFavorite: { _ in toggleFavorite() },
                onRetry: retryPlayback,
                onNextChannel: {}
            )
    }

    @ViewBuilder
    private var mainContent: some View {
        if usesSplitLayout {
            HStack(alignment: .top, spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        playerView

                        VStack(alignment: .leading, spacing: 4) {
                            Text(channel.normalizedName)
                                .font(.title2)
                                .bold()
                                .foregroundStyle(Theme.textPrimary)

                            Text(channelSubtitle)
                                .font(.subheadline)
                                .foregroundStyle(Theme.textSecondary)
                        }
                    }
                    .padding(.horizontal, Theme.screenPadding)
                    .padding(.vertical, 12)
                }
                .frame(maxWidth: .infinity)

                channelDetailsList
                    .padding(.top, 12)
                    .containerRelativeFrame(.horizontal) { width, _ in
                        min(max(width * 0.33, 320), 420)
                    }
                    .background(Theme.surfacePrimary.opacity(0.45))
                    .overlay(alignment: .leading) {
                        Rectangle()
                            .fill(Theme.borderHairline)
                            .frame(width: 0.5)
                    }
            }
        } else {
            VStack(alignment: .leading, spacing: 14) {
                playerView
                    .padding(.horizontal, Theme.screenPadding)

                channelDetailsList
            }
            .padding(.top, 8)
        }
    }

    private var playerView: some View {
        LiveVideoPlayerView(
            isFullscreenSurface: false,
            isBoundToActivePlayback: isCurrentChannelOwningPlayback,
            hasConfiguredServers: true,
            channelCount: 1,
            isDrawerOpen: false,
            onRetry: retryPlayback,
            onNextChannel: {},
            onToggleFullscreen: {
                fullscreenController.enterFullscreen(playerStore: playerStore, isManual: true)
            },
            onToggleDrawer: {},
            onOpenSettings: openSettings
        )
    }

    private var channelDetailsList: some View {
        List {
            Section("Channel") {
                LabeledContent("Name", value: channel.name)
                LabeledContent("Server", value: server.name)
                LabeledContent("Category", value: channel.categoryName.isEmpty ? "Uncategorized" : channel.categoryName)
                if let canonical = channel.canonicalNetworkID {
                    LabeledContent("Normalized Network", value: canonical)
                }
                if !channel.epgChannelID.isEmpty {
                    LabeledContent("EPG ID", value: channel.epgChannelID)
                }
            }

            if !upcomingPrograms.isEmpty {
                Section("Schedule") {
                    ForEach(upcomingPrograms) { program in
                        let isLive = program.isLive(at: .now)
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 8) {
                                Text(program.title)
                                    .font(.subheadline)
                                    .fontWeight(isLive ? .semibold : .regular)
                                    .foregroundStyle(Theme.textPrimary)
                                    .lineLimit(2)

                                Spacer(minLength: 8)

                                if isLive {
                                    TagPillView(
                                        title: "LIVE",
                                        tint: Theme.liveRed,
                                        background: Theme.liveRed.opacity(0.14)
                                    )
                                }
                            }

                            if let subtitle = program.subtitle, !subtitle.isEmpty {
                                Text(subtitle)
                                    .font(.caption)
                                    .foregroundStyle(Theme.textSecondary)
                                    .lineLimit(1)
                            }

                            Text("\(program.startAt.formatted(.dateTime.hour().minute())) – \(program.endAt.formatted(.dateTime.hour().minute()))")
                                .font(.caption)
                                .foregroundStyle(Theme.textTertiary)
                        }
                        .padding(.vertical, 2)
                    }
                }
            }

            Section {
                Button(channel.isFavorite ? "Remove from Favorites" : "Add to Favorites", action: toggleFavorite)
            }
        }
        .platformGroupedListStyle()
        .platformHideScrollBackground()
    }

    private var favoriteToolbarButton: some View {
        Button(
            channel.isFavorite ? "Remove Favorite" : "Add Favorite",
            systemImage: channel.isFavorite ? "star.fill" : "star",
            action: toggleFavorite
        )
        .foregroundStyle(channel.isFavorite ? Theme.warningAmber : Theme.textSecondary)
    }

    @ViewBuilder
    private func applyNavigationChrome<Content: View>(_ content: Content) -> some View {
        if isPresentedModally {
            content
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        favoriteToolbarButton
                    }

                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Done") {
                            dismiss()
                        }
                    }
                }
        } else {
            content
                .platformVisibleNavigationBar()
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        favoriteToolbarButton
                    }
                }
        }
    }

    private func toggleFavorite() {
        serverStore.toggleFavorite(channelID: channel.id, modelContext: modelContext)
        if let active = playerStore.activeChannel, active.channel.id == channel.id {
            playerStore.activeChannel = active.withFavorite(!active.channel.isFavorite)
        }
    }

    private func openSettings() {
        if isPresentedModally {
            dismiss()
        }
        appStore.selectedTab = .settings
    }

    private func startPlaybackIfNeeded() {
        if playerStore.hasActiveSession(forChannelID: channel.id) {
            if playerStore.isDetachedAudioActive {
                playerStore.restoreFromDetachedAudio()
            }
            #if !os(tvOS)
            if playerStore.isPiPActive || playerStore.isStartingPiP {
                playerStore.restoreFromPiPToInline()
            }
            #endif
            return
        }
        playerStore.zap(
            to: matchedChannel,
            server: server.toSummary(),
            engineType: appStore.preferredEngine,
            autoDeinterlace: appStore.hardwareDeinterlace,
            allowsPiP: appStore.backgroundPiPEnabled,
            restoreDestination: .channel(channelID: channel.id)
        )
    }

    private func retryPlayback() {
        playerStore.retryCurrentChannel(
            serversByID: serversByID,
            engineType: appStore.preferredEngine,
            autoDeinterlace: appStore.hardwareDeinterlace,
            allowsPiP: appStore.backgroundPiPEnabled
        )
    }

    private func loadUpcomingSchedule() async {
        let now = Date.now
        let epgByKey = serverStore.epgProgramsByKey(
            modelContext: modelContext,
            windowStart: now.addingTimeInterval(-3600),
            windowEnd: now.addingTimeInterval(24 * 3600)
        )
        let localPrograms = ChannelScheduleMatcher.localEPGPrograms(
            serverID: channel.serverID,
            epgChannelID: channel.epgChannelID,
            resolvedEPGChannelID: channel.resolvedEPGChannelID,
            normalizedName: channel.normalizedName,
            region: channel.region,
            in: epgByKey
        )
        .filter { $0.endAt > now }
        .sorted { $0.startAt < $1.startAt }
        .map { $0.toGuideProgram(channelID: channel.id) }

        if !localPrograms.isEmpty {
            upcomingPrograms = Array(localPrograms.prefix(5))
            return
        }

        let targetRegions = BroadcastRegion.priorityRegions.contains(channel.region)
            ? [channel.region]
            : appStore.preferredRegions
        let schedules = await sportsGridStore.loadChannelSchedules(for: targetRegions)
        guard !Task.isCancelled else { return }

        if let match = ChannelScheduleMatcher.match(
            epgChannelID: channel.epgChannelID,
            resolvedEPGChannelID: channel.resolvedEPGChannelID,
            normalizedName: channel.normalizedName,
            canonicalNetworkID: channel.canonicalNetworkID,
            region: channel.region,
            against: schedules
        ) {
            let feedPrograms = match.schedule.programs
                .filter { $0.endAt > now }
                .sorted { $0.startAt < $1.startAt }
                .map { $0.toGuideProgram(channelID: channel.id, sourcePrefix: "hwo") }
            upcomingPrograms = Array(feedPrograms.prefix(5))
        } else {
            upcomingPrograms = []
        }
    }
}
