import SwiftUI

struct ChannelBrowserRow: View {
    let item: ChannelBrowserItem
    var isPlaying: Bool = false
    var currentProgram: LiveProgramSummary? = nil
    var now: Date = .now
    let onPlay: () -> Void
    let onInspect: () -> Void
    let onToggleFavorite: () -> Void

    var body: some View {
        #if os(tvOS)
        Button(action: onPlay) {
            HStack(spacing: 16) {
                ChannelLogoBadge(
                    iconURL: item.iconURL,
                    channelName: item.name,
                    serverColorToken: item.serverColorToken,
                    size: 40
                )

                VStack(alignment: .leading, spacing: 4) {
                    Text(item.name)
                        .font(.callout)
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)

                    Text("\(item.serverName) • \(item.categoryName)")
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }
                .frame(width: currentProgram == nil ? nil : 460, alignment: .leading)

                if let currentProgram {
                    Rectangle()
                        .fill(Theme.subtleDivider)
                        .frame(width: 1, height: 34)

                    VStack(alignment: .leading, spacing: 5) {
                        Text(currentProgram.title)
                            .font(.callout)
                            .fontWeight(.medium)
                            .foregroundStyle(Theme.textPrimary)
                            .lineLimit(1)

                        HStack(spacing: 10) {
                            Text(currentProgram.timeRangeText)
                                .font(.caption2)
                                .monospacedDigit()
                                .foregroundStyle(Theme.textSecondary)
                                .lineLimit(1)

                            LiveProgressBar(
                                progress: currentProgram.progress(at: now),
                                tint: Theme.accentBlue
                            )
                            .frame(width: 140)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    Spacer(minLength: 8)
                }

                HStack(spacing: 6) {
                    if item.region != .other {
                        TagPillView(title: item.region.shortLabel)
                    }
                    if let res = item.resolutionLabel {
                        TagPillView(title: res)
                    }
                    if let fps = item.fpsLabel {
                        TagPillView(title: fps)
                    }
                    if item.isFavorite {
                        Image(systemName: "star.fill")
                            .font(.caption)
                            .foregroundStyle(Theme.warningAmber)
                            .accessibilityLabel("Favorite")
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surfacePrimary, in: .rect(cornerRadius: Theme.cardCornerRadius))
            .overlay {
                RoundedRectangle(cornerRadius: Theme.cardCornerRadius)
                    .strokeBorder(Theme.borderHairline, lineWidth: 0.5)
            }
            .contentShape(.rect(cornerRadius: Theme.cardCornerRadius))
        }
        .buttonStyle(CardPressButtonStyle(focusedScale: 1.015))
        .contextMenu {
            Button("Watch Now", systemImage: "play.fill", action: onPlay)
            Button(
                item.isFavorite ? "Remove from Favorites" : "Add to Favorites",
                systemImage: item.isFavorite ? "star.slash" : "star",
                action: onToggleFavorite
            )
            Button("Channel Info", systemImage: "info.circle", action: onInspect)
        }
        #else
        HStack(spacing: 10) {
            Button(action: onPlay) {
                HStack(spacing: 10) {
                    ChannelLogoBadge(
                        iconURL: item.iconURL,
                        channelName: item.name,
                        serverColorToken: item.serverColorToken,
                        size: 36
                    )

                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.name)
                            .font(.subheadline)
                            .fontWeight(isPlaying ? .semibold : .regular)
                            .foregroundStyle(isPlaying ? Theme.accentBlue : Theme.textPrimary)
                            .lineLimit(1)

                        HStack(spacing: 4) {
                            if isPlaying {
                                Image(systemName: "waveform")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(Theme.accentBlue)
                            }

                            Text("\(item.serverName) • \(item.categoryName)")
                                .font(.caption)
                                .foregroundStyle(Theme.textSecondary)
                                .lineLimit(1)
                        }
                    }

                    Spacer(minLength: 6)

                    HStack(spacing: 4) {
                        if item.region != .other {
                            TagPillView(title: item.region.shortLabel)
                        }
                        if let res = item.resolutionLabel {
                            TagPillView(title: res)
                        }
                        if let fps = item.fpsLabel {
                            TagPillView(title: fps)
                        }
                    }
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)

            Button("Channel Info", systemImage: "info.circle", action: onInspect)
                .labelStyle(.iconOnly)
                .foregroundStyle(Theme.textSecondary)
                .frame(minWidth: 36, minHeight: 36)
                .buttonStyle(.plain)

            Button(
                item.isFavorite ? "Remove Favorite" : "Add Favorite",
                systemImage: item.isFavorite ? "star.fill" : "star",
                action: onToggleFavorite
            )
            .labelStyle(.iconOnly)
            .foregroundStyle(item.isFavorite ? Theme.warningAmber : Theme.textTertiary)
            .frame(minWidth: 36, minHeight: 36)
            .buttonStyle(.plain)
        }
        .padding(.vertical, 4)
        #endif
    }
}
