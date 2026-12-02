#if os(tvOS)
import SwiftUI

struct TVChannelRow: View {
    @Environment(PlayerStore.self) private var playerStore

    let matched: MatchedChannel
    let isSelected: Bool
    let isRecentlyFailed: Bool
    var hintWhenSelected: String? = nil
    let onSelect: () -> Void
    var onWatchFullscreen: (() -> Void)? = nil
    let onToggleFavorite: () -> Void

    private var subtitleText: String {
        if isRecentlyFailed {
            return "Unstable • \(matched.serverName)"
        }
        if isSelected, let hintWhenSelected, !hintWhenSelected.isEmpty {
            return hintWhenSelected
        }
        if matched.channel.isEventChannel, !matched.matchReason.isEmpty {
            return "\(matched.matchReason) • \(matched.serverName)"
        }
        return matched.serverName
    }

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 14) {
                ChannelLogoBadge(
                    iconURL: matched.channel.iconURL,
                    channelName: matched.channel.normalizedName,
                    serverColorToken: matched.serverColorToken,
                    size: 40
                )

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(matched.channel.name)
                            .font(.callout)
                            .fontWeight(isSelected ? .bold : .medium)
                            .foregroundStyle(Theme.textPrimary)
                            .lineLimit(1)

                        if isSelected {
                            Image(systemName: "waveform")
                                .font(.caption)
                                .foregroundStyle(Theme.accentBlue)
                        }
                    }

                    HStack(spacing: 6) {
                        if isRecentlyFailed {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.caption2)
                                .foregroundStyle(Theme.warningAmber)
                        }

                        Text(subtitleText)
                            .font(.caption)
                            .foregroundStyle(
                                isRecentlyFailed
                                    ? Theme.warningAmber
                                    : (isSelected ? Theme.accentBlue : Theme.textSecondary)
                            )
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 8)

                HStack(spacing: 6) {
                    if matched.channel.region != .other {
                        TagPillView(title: matched.channel.region.shortLabel)
                    }
                    if let res = matched.channel.resolutionTier.badgeLabel {
                        TagPillView(title: res)
                    }
                    if let fps = matched.channel.fpsHint {
                        TagPillView(title: "\(fps)fps")
                    }
                    if matched.channel.isRaw {
                        TagPillView(title: "RAW")
                    }
                    if matched.channel.isFavorite {
                        Image(systemName: "star.fill")
                            .font(.caption)
                            .foregroundStyle(Theme.warningAmber)
                            .accessibilityLabel("Favorite")
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                isSelected ? Theme.accentBlue.opacity(0.18) : Theme.surfacePrimary,
                in: .rect(cornerRadius: Theme.cardCornerRadius)
            )
            .overlay {
                RoundedRectangle(cornerRadius: Theme.cardCornerRadius)
                    .strokeBorder(
                        isSelected ? Theme.accentBlue : Theme.borderHairline,
                        lineWidth: isSelected ? 1.5 : 0.5
                    )
            }
            .contentShape(.rect)
        }
        .buttonStyle(CardPressButtonStyle(focusedScale: 1.015))
        .contextMenu {
            if let onWatchFullscreen {
                Button("Watch Fullscreen", systemImage: "arrow.up.left.and.arrow.down.right", action: onWatchFullscreen)
            }

            Button(
                matched.channel.isFavorite ? "Remove from Favorites" : "Add to Favorites",
                systemImage: matched.channel.isFavorite ? "star.slash" : "star",
                action: onToggleFavorite
            )
        }
    }
}
#endif
