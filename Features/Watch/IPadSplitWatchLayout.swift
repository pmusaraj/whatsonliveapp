import SwiftUI

struct IPadSplitWatchLayout: View {
    let event: SportsEvent
    let matchedChannels: [MatchedChannel]
    let selectedChannel: MatchedChannel?
    let otherLiveEvents: [SportsEvent]
    let matchedChannelsByEventID: [String: [MatchedChannel]]
    var isBoundToActivePlayback: Bool = true
    let hasConfiguredServers: Bool
    let now: Date
    let onSelectChannel: (MatchedChannel) -> Void
    let onToggleFavorite: (MatchedChannel) -> Void
    let onSelectOtherEvent: (SportsEvent) -> Void
    let onRetry: () -> Void
    let onNextChannel: () -> Void
    let onToggleFullscreen: () -> Void
    let onOpenSettings: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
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

                    HStack(alignment: .center, spacing: 10) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(event.displayTitle)
                                .font(.title2)
                                .bold()
                                .foregroundStyle(Theme.textPrimary)

                            Text(event.competitionLabel)
                                .font(.subheadline)
                                .foregroundStyle(Theme.textSecondary)
                        }

                        Spacer()

                        if event.isLive(at: now) {
                            LiveStatusBadge()
                        } else {
                            Text(event.startAt, format: .dateTime.weekday(.abbreviated).hour().minute())
                                .font(.subheadline)
                                .foregroundStyle(Theme.textSecondary)
                        }
                    }

                    if !otherLiveEvents.isEmpty {
                        OtherLiveGamesStrip(
                            events: otherLiveEvents,
                            matchedChannelsByEventID: matchedChannelsByEventID,
                            now: now,
                            onSelectEvent: onSelectOtherEvent
                        )
                        .padding(.top, 8)
                    }
                }
                .padding(.horizontal, Theme.screenPadding)
                .padding(.vertical, 12)
            }
            .frame(maxWidth: .infinity)

            ChannelPickerList(
                channels: matchedChannels,
                scheduledBroadcasts: event.targetRegionBroadcasts,
                selectedChannelID: selectedChannel?.id,
                onSelect: onSelectChannel,
                onToggleFavorite: onToggleFavorite
            )
            .padding(.top, 12)
            .containerRelativeFrame(.horizontal) { width, _ in
                #if os(tvOS)
                min(max(width * 0.34, 460), 560)
                #else
                min(max(width * 0.33, 320), 420)
                #endif
            }
            .background(Theme.surfacePrimary.opacity(0.45))
            .overlay(alignment: .leading) {
                Rectangle()
                    .fill(Theme.borderHairline)
                    .frame(width: 0.5)
            }
        }
    }
}
