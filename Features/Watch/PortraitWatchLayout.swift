import SwiftUI

struct PortraitWatchLayout: View {
    let event: SportsEvent
    let matchedChannels: [MatchedChannel]
    let selectedChannel: MatchedChannel?
    var isBoundToActivePlayback: Bool = true
    let hasConfiguredServers: Bool
    let now: Date
    let onSelectChannel: (MatchedChannel) -> Void
    let onToggleFavorite: (MatchedChannel) -> Void
    let onRetry: () -> Void
    let onNextChannel: () -> Void
    let onToggleFullscreen: () -> Void
    let onOpenSettings: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            LiveVideoPlayerView(
                isFullscreenSurface: false,
                isBoundToActivePlayback: isBoundToActivePlayback,
                hasConfiguredServers: hasConfiguredServers,
                channelCount: matchedChannels.count,
                isDrawerOpen: false,
                onRetry: onRetry,
                onNextChannel: onNextChannel,
                onToggleFullscreen: onToggleFullscreen,
                onToggleDrawer: {},
                onOpenSettings: onOpenSettings
            )
            .padding(.horizontal, Theme.screenPadding)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(event.competitionLabel)
                        .font(.caption)
                        .bold()
                        .foregroundStyle(Theme.textSecondary)

                    if event.isLive(at: now) {
                        LiveStatusBadge()
                    } else {
                        Text(event.startAt, format: .dateTime.hour().minute())
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)
                    }

                    if let selectedChannel {
                        Spacer(minLength: 6)

                        Text("Now Playing: \(selectedChannel.channel.normalizedName)")
                            .font(.caption2)
                            .foregroundStyle(Theme.accentBlue)
                            .lineLimit(1)
                    }
                }

                Text(event.displayTitle)
                    .font(.title3)
                    .bold()
                    .foregroundStyle(Theme.textPrimary)
            }
            .padding(.horizontal, Theme.screenPadding)

            ChannelPickerList(
                channels: matchedChannels,
                scheduledBroadcasts: event.targetRegionBroadcasts,
                selectedChannelID: selectedChannel?.id,
                onSelect: onSelectChannel,
                onToggleFavorite: onToggleFavorite
            )
        }
        .padding(.top, 8)
    }
}
