import SwiftUI

struct FavoriteGuideChannelCell: View {
    let row: FavoriteGuideRowData
    let metrics: GuideTimelineMetrics
    let onPlay: () -> Void
    let onInspect: () -> Void
    let onRemoveFavorite: () -> Void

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
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    Text(subtitleLabel)
                        .font(.caption2)
                        .foregroundStyle(Theme.textTertiary)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .frame(width: metrics.channelColumnWidth, height: metrics.rowHeight, alignment: .leading)
            .background(Theme.surfacePrimary)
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
            Button("Remove from Favorites", systemImage: "star.slash", role: .destructive, action: onRemoveFavorite)
        }
    }
}
