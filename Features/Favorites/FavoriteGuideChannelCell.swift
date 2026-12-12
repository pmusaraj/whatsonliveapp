import SwiftUI

struct FavoriteGuideChannelCell: View {
    let row: FavoriteGuideRowData
    let metrics: GuideTimelineMetrics
    var isPlaying: Bool = false
    let onPlay: () -> Void
    let onInspect: () -> Void
    let onToggleFavorite: () -> Void
    var onRemoveFromRecent: (() -> Void)? = nil

    private var subtitleLabel: String {
        if let resolution = row.channel.resolutionLabel {
            return resolution
        }
        if row.channel.region != .other {
            return row.channel.region.shortLabel
        }
        return row.channel.serverName
    }

    var body: some View {
        Button(action: onPlay) {
            HStack(spacing: 8) {
                ChannelLogoBadge(
                    iconURL: row.channel.iconURL,
                    channelName: row.channel.name,
                    serverColorToken: row.channel.serverColorToken,
                    size: 32
                )

                VStack(alignment: .leading, spacing: 2) {
                    Text(row.channel.name)
                        .font(.caption)
                        .fontWeight(.semibold)
                        .foregroundStyle(isPlaying ? Theme.accentBlue : Theme.textPrimary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    HStack(spacing: 4) {
                        if isPlaying {
                            Image(systemName: "waveform")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(Theme.accentBlue)
                        }

                        Text(subtitleLabel)
                            .font(.caption2)
                            .foregroundStyle(isPlaying ? Theme.textSecondary : Theme.textTertiary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .frame(width: metrics.channelColumnWidth, height: metrics.rowHeight, alignment: .leading)
            .background(isPlaying ? Theme.guideAccentSurface : Theme.surfacePrimary)
            .overlay(alignment: .leading) {
                if isPlaying {
                    Rectangle()
                        .fill(Theme.accentBlue)
                        .frame(width: 3)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(CardPressButtonStyle(focusedScale: 1.015, cornerRadius: 0))
        .overlay(alignment: .trailing) {
            Rectangle()
                .fill(Theme.borderHairline)
                .frame(width: 0.5)
        }
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Theme.subtleDivider)
                .frame(height: 0.5)
        }
        .contextMenu {
            Button("Watch Now", systemImage: "play.fill", action: onPlay)
            Button("Channel Info", systemImage: "info.circle", action: onInspect)
            if let onRemoveFromRecent {
                Button(
                    row.channel.isFavorite ? "Remove from Favorites" : "Add to Favorites",
                    systemImage: row.channel.isFavorite ? "star.slash" : "star",
                    action: onToggleFavorite
                )
                Button("Remove from Recent", systemImage: "clock.badge.xmark", role: .destructive, action: onRemoveFromRecent)
            } else {
                Button("Remove from Favorites", systemImage: "star.slash", role: .destructive, action: onToggleFavorite)
            }
        }
    }
}
