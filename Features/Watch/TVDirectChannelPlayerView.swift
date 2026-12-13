#if os(tvOS)
import SwiftData
import SwiftUI

struct TVDirectChannelPlayerView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(AppStore.self) private var appStore
    @Environment(ServerStore.self) private var serverStore
    @Environment(PlayerStore.self) private var playerStore

    let session: TVChannelSession
    let serversByID: [UUID: ServerSummary]
    var onFavoriteToggled: ((String, Bool) -> Void)? = nil
    let onDismiss: () -> Void

    @State private var channels: [MatchedChannel]

    init(
        session: TVChannelSession,
        serversByID: [UUID: ServerSummary],
        onFavoriteToggled: ((String, Bool) -> Void)? = nil,
        onDismiss: @escaping () -> Void
    ) {
        self.session = session
        self.serversByID = serversByID
        self.onFavoriteToggled = onFavoriteToggled
        self.onDismiss = onDismiss
        _channels = State(initialValue: session.channels)
    }

    var body: some View {
        TVFullscreenPlayerView(
            channels: channels,
            eventTitle: nil,
            competitionLabel: session.contextTitle,
            onSelectChannel: selectChannel,
            onToggleFavorite: toggleFavorite,
            onRetry: retryPlayback,
            onNextChannel: playNextHealthyChannel,
            onDismiss: closePlayer
        )
        .task(id: session.id) {
            channels = session.channels
            guard serversByID[session.initialChannel.channel.serverID] != nil else {
                closePlayer()
                return
            }
            playerStore.isFullscreen = true
            if playerStore.hasActiveSession(forChannelID: session.initialChannel.channel.id) {
                playerStore.restoreFromDetachedAudio()
            } else {
                selectChannel(session.initialChannel)
            }
        }
        .onDisappear {
            if playerStore.canContinueAudioOnScreenExit {
                _ = playerStore.transitionToPiPOnScreenExit()
            } else if !playerStore.isDetachedAudioActive && (playerStore.playbackState != .idle || playerStore.isFullscreen) {
                playerStore.stop()
            }
        }
    }

    private func closePlayer() {
        if playerStore.canContinueAudioOnScreenExit {
            _ = playerStore.transitionToPiPOnScreenExit()
        } else {
            playerStore.stop()
        }
        onDismiss()
    }

    private func selectChannel(_ channel: MatchedChannel) {
        guard let server = serversByID[channel.channel.serverID] else { return }
        playerStore.zap(
            to: channel,
            server: server,
            engineType: appStore.preferredEngine,
            autoDeinterlace: appStore.hardwareDeinterlace,
            allowsPiP: false
        )
    }

    private func retryPlayback() {
        playerStore.retryCurrentChannel(
            serversByID: serversByID,
            engineType: appStore.preferredEngine,
            autoDeinterlace: appStore.hardwareDeinterlace,
            allowsPiP: false
        )
    }

    private func playNextHealthyChannel() {
        playerStore.zapToNextHealthyChannel(
            in: channels,
            serversByID: serversByID,
            engineType: appStore.preferredEngine,
            autoDeinterlace: appStore.hardwareDeinterlace,
            allowsPiP: false
        )
    }

    private func toggleFavorite(_ matched: MatchedChannel) {
        serverStore.toggleFavorite(channelID: matched.channel.id, modelContext: modelContext)
        let nextFavorite = !matched.channel.isFavorite
        if let index = channels.firstIndex(where: { $0.channel.id == matched.channel.id }) {
            channels[index] = channels[index].withFavorite(nextFavorite)
        }
        if playerStore.activeChannel?.channel.id == matched.channel.id,
           let currentActive = playerStore.activeChannel {
            playerStore.activeChannel = currentActive.withFavorite(nextFavorite)
        }
        onFavoriteToggled?(matched.channel.id, nextFavorite)
    }
}
#endif
