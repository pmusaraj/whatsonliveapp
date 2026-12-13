import SwiftData
import SwiftUI

struct WatchEventView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.modelContext) private var modelContext
    @Environment(AppStore.self) private var appStore
    @Environment(ServerStore.self) private var serverStore
    @Environment(SportsGridStore.self) private var sportsGridStore
    @Environment(PlayerStore.self) private var playerStore

    @Query private var servers: [XtreamServer]

    let initialEvent: SportsEvent

    @State private var currentEvent: SportsEvent
    @State private var selectedChannel: MatchedChannel?
    @State private var fullscreenController = FullscreenPresentationController()

    init(initialEvent: SportsEvent) {
        self.initialEvent = initialEvent
        _currentEvent = State(initialValue: initialEvent)
    }

    private var serversByID: [UUID: ServerSummary] {
        Dictionary(uniqueKeysWithValues: servers.map { ($0.id, $0.toSummary()) })
    }

    private var matchedChannels: [MatchedChannel] {
        var list = sportsGridStore.matchedChannels(for: currentEvent.id)
        if let selectedChannel, !list.contains(where: { $0.id == selectedChannel.id }) {
            list.insert(selectedChannel, at: 0)
        }
        return list
    }

    private var usesSplitLayout: Bool {
        #if os(tvOS)
        true
        #else
        !OrientationManager.isPhone && horizontalSizeClass == .regular
        #endif
    }

    private var isCurrentEventOwningPlayback: Bool {
        guard playerStore.activeChannel != nil, playerStore.playbackState != .idle else {
            return false
        }
        if case .event(let playingEvent) = playerStore.restoreDestination {
            return playingEvent.id == currentEvent.id
        }
        return false
    }

    var body: some View {
        TimelineView(.everyMinute) { context in
            let now = context.date
            Group {
                if usesSplitLayout {
                    #if os(tvOS)
                    TVWatchEventView(
                        event: currentEvent,
                        matchedChannels: matchedChannels,
                        selectedChannel: selectedChannel,
                        hasConfiguredServers: !servers.isEmpty,
                        isFullscreenPresented: fullscreenController.isFullscreenPresented,
                        now: now,
                        onSelectChannel: selectChannel,
                        onToggleFavorite: toggleFavorite,
                        onRetry: retryPlayback,
                        onNextChannel: playNextHealthyChannel,
                        onToggleFullscreen: {
                            fullscreenController.enterFullscreen(playerStore: playerStore, isManual: true)
                        },
                        onOpenSettings: openSettings
                    )
                    #else
                    IPadSplitWatchLayout(
                        event: currentEvent,
                        matchedChannels: matchedChannels,
                        selectedChannel: selectedChannel,
                        otherLiveEvents: sportsGridStore.otherLiveEvents(excluding: currentEvent.id, at: now),
                        matchedChannelsByEventID: sportsGridStore.matchedChannelsByEventID,
                        isBoundToActivePlayback: isCurrentEventOwningPlayback,
                        hasConfiguredServers: !servers.isEmpty,
                        now: now,
                        onSelectChannel: selectChannel,
                        onToggleFavorite: toggleFavorite,
                        onSelectOtherEvent: switchEvent,
                        onRetry: retryPlayback,
                        onNextChannel: playNextHealthyChannel,
                        onToggleFullscreen: {
                            fullscreenController.enterFullscreen(playerStore: playerStore, isManual: true)
                        },
                        onOpenSettings: openSettings
                    )
                    #endif
                } else {
                    PortraitWatchLayout(
                        event: currentEvent,
                        matchedChannels: matchedChannels,
                        selectedChannel: selectedChannel,
                        isBoundToActivePlayback: isCurrentEventOwningPlayback,
                        hasConfiguredServers: !servers.isEmpty,
                        now: now,
                        onSelectChannel: selectChannel,
                        onToggleFavorite: toggleFavorite,
                        onRetry: retryPlayback,
                        onNextChannel: playNextHealthyChannel,
                        onToggleFullscreen: {
                            fullscreenController.enterFullscreen(playerStore: playerStore, isManual: true)
                        },
                        onOpenSettings: openSettings
                    )
                }
            }
            .background(Theme.canvasBackground)
        }
        #if os(tvOS)
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        #else
        .navigationTitle(currentEvent.competitionLabel)
        .platformInlineNavigationTitle()
        .toolbar(.visible, for: .navigationBar)
        #endif
        .onAppear {
            if isCurrentEventOwningPlayback {
                selectedChannel = playerStore.activeChannel
                autoSelectTopChannelIfNeeded(startPlaybackIfNeeded: false)
                if playerStore.isDetachedAudioActive {
                    playerStore.restoreFromDetachedAudio()
                }
                #if !os(tvOS)
                if playerStore.isPiPActive || playerStore.isStartingPiP {
                    playerStore.restoreFromPiPToInline()
                }
                #endif
            } else {
                autoSelectTopChannelIfNeeded(startPlaybackIfNeeded: appStore.autoPlayTopChannel)
            }
        }
        .onChange(of: sportsGridStore.matchedChannelsByEventID) {
            autoSelectTopChannelIfNeeded(startPlaybackIfNeeded: playerStore.activeChannel == nil && appStore.autoPlayTopChannel)
        }
        .onChange(of: playerStore.activeChannel) {
            if isCurrentEventOwningPlayback, let active = playerStore.activeChannel {
                selectedChannel = active
            }
        }
        .fullscreenPlaybackPresentation(
            controller: fullscreenController,
            ownsActivePlayback: isCurrentEventOwningPlayback,
            channels: matchedChannels,
            eventTitle: currentEvent.displayTitle,
            competitionLabel: currentEvent.competitionLabel,
            onSelectChannel: selectChannel,
            onToggleFavorite: toggleFavorite,
            onRetry: retryPlayback,
            onNextChannel: playNextHealthyChannel
        )
    }

    private func selectChannel(_ channel: MatchedChannel) {
        selectedChannel = channel
        guard let server = serversByID[channel.channel.serverID] else { return }
        playerStore.zap(
            to: channel,
            server: server,
            engineType: appStore.preferredEngine,
            autoDeinterlace: appStore.hardwareDeinterlace,
            allowsPiP: appStore.backgroundPiPEnabled,
            restoreDestination: .event(currentEvent)
        )
    }

    private func switchEvent(_ event: SportsEvent) {
        currentEvent = event
        selectedChannel = sportsGridStore.matchedChannels(for: event.id).first
        if let first = selectedChannel {
            selectChannel(first)
        } else {
            playerStore.stop()
        }
    }

    private func autoSelectTopChannelIfNeeded(startPlaybackIfNeeded: Bool) {
        let ranked = sportsGridStore.matchedChannels(for: currentEvent.id)
        if let current = selectedChannel,
           let refreshed = ranked.first(where: { $0.channel.id == current.channel.id }) {
            selectedChannel = refreshed
        } else if selectedChannel == nil, let first = ranked.first {
            selectedChannel = first
            if startPlaybackIfNeeded && playerStore.activeChannel == nil {
                selectChannel(first)
            }
        } else if startPlaybackIfNeeded, let current = selectedChannel, playerStore.activeChannel == nil {
            selectChannel(current)
        }
    }

    private func retryPlayback() {
        playerStore.retryCurrentChannel(
            serversByID: serversByID,
            engineType: appStore.preferredEngine,
            autoDeinterlace: appStore.hardwareDeinterlace,
            allowsPiP: appStore.backgroundPiPEnabled
        )
    }

    private func playNextHealthyChannel() {
        playerStore.zapToNextHealthyChannel(
            in: matchedChannels,
            serversByID: serversByID,
            engineType: appStore.preferredEngine,
            autoDeinterlace: appStore.hardwareDeinterlace,
            allowsPiP: appStore.backgroundPiPEnabled
        )
    }

    private func toggleFavorite(_ matched: MatchedChannel) {
        serverStore.toggleFavorite(channelID: matched.channel.id, modelContext: modelContext)
        let nextFavorite = !matched.channel.isFavorite
        if let selectedChannel, selectedChannel.channel.id == matched.channel.id {
            self.selectedChannel = selectedChannel.withFavorite(nextFavorite)
        }
        if let active = playerStore.activeChannel, active.channel.id == matched.channel.id {
            playerStore.activeChannel = active.withFavorite(nextFavorite)
        }
    }

    private func openSettings() {
        appStore.selectedTab = .settings
    }
}
