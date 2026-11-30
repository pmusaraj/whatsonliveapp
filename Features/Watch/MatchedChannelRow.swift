import SwiftUI

struct MatchedChannelRow: View {
    let matched: MatchedChannel
    let isSelected: Bool
    let isRecentlyFailed: Bool
    let onSelect: () -> Void
    let onToggleFavorite: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button(action: onSelect) {
                HStack(spacing: 10) {
                    ChannelLogoBadge(
                        iconURL: matched.channel.iconURL,
                        channelName: matched.channel.normalizedName,
                        serverColorToken: matched.serverColorToken,
                        size: 32
                    )

                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(matched.channel.name)
                                .font(.subheadline)
                                .bold(isSelected)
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
                                Label("Unstable", systemImage: "exclamationmark.triangle.fill")
                                    .font(.caption)
                                    .foregroundStyle(Theme.warningAmber)
                                    .lineLimit(1)

                                Text("•")
                                    .font(.caption)
                                    .foregroundStyle(Theme.textTertiary)
                            }

                            Text(matched.matchReason)
                                .font(.caption)
                                .foregroundStyle(Theme.textSecondary)
                                .lineLimit(1)

                            Text("•")
                                .font(.caption)
                                .foregroundStyle(Theme.textTertiary)

                            Text(matched.serverName)
                                .font(.caption)
                                .foregroundStyle(Theme.textTertiary)
                                .lineLimit(1)
                        }
                    }

                    Spacer(minLength: 6)

                    HStack(spacing: 4) {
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
                    }
                }
                .contentShape(.rect)
            }
            .buttonStyle(CardPressButtonStyle())

            Button(
                matched.channel.isFavorite ? "Remove Favorite" : "Add Favorite",
                systemImage: matched.channel.isFavorite ? "star.fill" : "star",
                action: onToggleFavorite
            )
            .labelStyle(.iconOnly)
            .foregroundStyle(matched.channel.isFavorite ? Theme.warningAmber : Theme.textTertiary)
            .frame(minWidth: 36, minHeight: 36)
            #if !os(tvOS)
            .buttonStyle(.plain)
            #endif
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            isSelected ? Theme.accentBlue.opacity(0.14) : Theme.surfacePrimary,
            in: .rect(cornerRadius: 10)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(
                    isSelected ? Theme.accentBlue : Theme.borderHairline,
                    lineWidth: isSelected ? 1 : 0.5
                )
        }
    }
}
