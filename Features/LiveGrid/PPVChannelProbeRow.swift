import SwiftUI

struct PPVChannelProbeRow: View {
    let channel: ChannelBrowserItem
    let parsedTitle: String?
    let liveEPGTitle: String?
    let onPlay: () -> Void
    let onToggleFavorite: () -> Void

    private var headlineTitle: String {
        if let liveEPGTitle, !liveEPGTitle.isEmpty {
            return liveEPGTitle
        }
        if let parsedTitle, !parsedTitle.isEmpty {
            return parsedTitle
        }
        return channel.name
    }

    private var hasEventDetails: Bool {
        !(liveEPGTitle ?? "").isEmpty || !(parsedTitle ?? "").isEmpty
    }

    var body: some View {
        #if os(tvOS)
        Button(action: onPlay) {
            HStack(spacing: 12) {
                ChannelLogoBadge(
                    iconURL: channel.iconURL,
                    channelName: channel.name,
                    serverColorToken: channel.serverColorToken,
                    size: 40
                )

                VStack(alignment: .leading, spacing: 4) {
                    Text(headlineTitle)
                        .font(.callout)
                        .fontWeight(hasEventDetails ? .semibold : .regular)
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(2)

                    Text(hasEventDetails ? "\(channel.name) • \(channel.serverName)" : "\(channel.serverName) • \(channel.categoryName)")
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                HStack(spacing: 6) {
                    if !(liveEPGTitle ?? "").isEmpty {
                        TagPillView(
                            title: "EPG",
                            tint: Theme.accentBlue,
                            background: Theme.accentBlue.opacity(0.16)
                        )
                    }
                    if let res = channel.resolutionLabel {
                        TagPillView(title: res)
                    }
                    if let fps = channel.fpsLabel {
                        TagPillView(title: fps)
                    }
                    if channel.isFavorite {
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
                channel.isFavorite ? "Remove from Favorites" : "Add to Favorites",
                systemImage: channel.isFavorite ? "star.slash" : "star",
                action: onToggleFavorite
            )
        }
        #else
        HStack(spacing: 10) {
            Button(action: onPlay) {
                HStack(spacing: 10) {
                    ChannelLogoBadge(
                        iconURL: channel.iconURL,
                        channelName: channel.name,
                        serverColorToken: channel.serverColorToken,
                        size: 36
                    )

                    VStack(alignment: .leading, spacing: 3) {
                        Text(headlineTitle)
                            .font(.subheadline)
                            .fontWeight(hasEventDetails ? .semibold : .regular)
                            .foregroundStyle(Theme.textPrimary)
                            .lineLimit(2)

                        Text(hasEventDetails ? "\(channel.name) • \(channel.serverName)" : "\(channel.serverName) • \(channel.categoryName)")
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 6)

                    HStack(spacing: 4) {
                        if !(liveEPGTitle ?? "").isEmpty {
                            TagPillView(
                                title: "EPG",
                                tint: Theme.accentBlue,
                                background: Theme.accentBlue.opacity(0.16)
                            )
                        }
                        if let res = channel.resolutionLabel {
                            TagPillView(title: res)
                        }
                        if let fps = channel.fpsLabel {
                            TagPillView(title: fps)
                        }
                    }
                }
                .contentShape(.rect)
            }
            .buttonStyle(CardPressButtonStyle())

            Button(
                channel.isFavorite ? "Remove Favorite" : "Add Favorite",
                systemImage: channel.isFavorite ? "star.fill" : "star",
                action: onToggleFavorite
            )
            .labelStyle(.iconOnly)
            .foregroundStyle(channel.isFavorite ? Theme.warningAmber : Theme.textTertiary)
            .frame(minWidth: 36, minHeight: 36)
            .buttonStyle(.plain)
        }
        .padding(.vertical, 4)
        #endif
    }
}
