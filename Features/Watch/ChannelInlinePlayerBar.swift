#if !os(tvOS)
import SwiftUI

struct ChannelInlinePlayerBar: View {
    @Environment(PlayerStore.self) private var playerStore

    let channel: ChannelBrowserItem
    let subtitle: String?
    let channels: [MatchedChannel]
    let isRegularWidth: Bool
    let ownsActivePlayback: Bool
    let onSelectChannel: (MatchedChannel) -> Void
    let onToggleFavorite: (MatchedChannel) -> Void
    let onRetry: () -> Void
    let onNextChannel: () -> Void
    let onClose: () -> Void
    let onEnterFullscreen: () -> Void
    let onOpenSettings: () -> Void

    private var resolvedSubtitle: String {
        if let subtitle, !subtitle.isEmpty {
            return subtitle
        }
        return channel.serverName
    }

    private var isCompactAudio: Bool {
        ownsActivePlayback && playerStore.isPlayingAudioOnly
    }

    var body: some View {
        VStack(spacing: isCompactAudio ? 6 : 8) {
            Group {
                if isRegularWidth {
                    playerSurface
                        .frame(maxWidth: 560)
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, Theme.screenPadding)
                } else {
                    playerSurface
                        .padding(.horizontal, Theme.screenPadding)
                }
            }

            HStack(spacing: 8) {
                ChannelLogoBadge(
                    iconURL: channel.iconURL,
                    channelName: channel.name,
                    serverColorToken: channel.serverColorToken,
                    size: 24
                )

                VStack(alignment: .leading, spacing: 1) {
                    Text(channel.name)
                        .font(.subheadline)
                        .fontWeight(.semibold)
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)

                    Text(resolvedSubtitle)
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                Button("Close Player", systemImage: "xmark.circle.fill", action: onClose)
                    .labelStyle(.iconOnly)
                    .font(.title3)
                    .foregroundStyle(Theme.textSecondary)
                    .buttonStyle(.plain)
                    .frame(minWidth: 32, minHeight: 32)
                    .contentShape(.rect)
            }
            .padding(.horizontal, Theme.screenPadding)
        }
        .padding(.top, isCompactAudio ? 6 : 8)
        .padding(.bottom, isCompactAudio ? 6 : 8)
        .background(Theme.canvasBackground)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Theme.borderHairline)
                .frame(height: 0.5)
        }
    }

    private var playerSurface: some View {
        LiveVideoPlayerView(
            isFullscreenSurface: false,
            isBoundToActivePlayback: ownsActivePlayback,
            showsCompactAudioTitle: false,
            hasConfiguredServers: true,
            channelCount: channels.count,
            isDrawerOpen: false,
            onRetry: onRetry,
            onNextChannel: onNextChannel,
            onToggleFullscreen: onEnterFullscreen,
            onToggleDrawer: {},
            onOpenSettings: onOpenSettings
        )
    }
}
#endif
