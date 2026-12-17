#if os(tvOS)
import SwiftUI

struct TVOverlayChannelRow: View {
    let matched: MatchedChannel
    let isSelected: Bool
    let isRecentlyFailed: Bool
    var currentProgramTitle: String? = nil
    let onSelect: () -> Void
    let onToggleFavorite: () -> Void

    var body: some View {
        Button(action: onSelect) {
            OverlayRowLabel(
                matched: matched,
                isSelected: isSelected,
                isRecentlyFailed: isRecentlyFailed,
                currentProgramTitle: currentProgramTitle
            )
        }
        .buttonStyle(TVOverlayRowButtonStyle(isSelected: isSelected))
        .contextMenu {
            Button(
                matched.channel.isFavorite ? "Remove from Favorites" : "Add to Favorites",
                systemImage: matched.channel.isFavorite ? "star.slash" : "star",
                action: onToggleFavorite
            )
        }
    }
}

private struct OverlayRowLabel: View {
    @Environment(\.isFocused) private var isFocused

    let matched: MatchedChannel
    let isSelected: Bool
    let isRecentlyFailed: Bool
    let currentProgramTitle: String?

    private var subtitleText: String? {
        if isRecentlyFailed {
            return "Unstable"
        }
        if let program = currentProgramTitle?.trimmingCharacters(in: .whitespacesAndNewlines),
           !program.isEmpty {
            return program
        }
        if isSelected {
            return "Now Playing"
        }
        return nil
    }

    var body: some View {
        HStack(spacing: 14) {
            ChannelLogoBadge(
                iconURL: matched.channel.iconURL,
                channelName: matched.channel.normalizedName,
                serverColorToken: nil,
                size: 40,
                isGlassStyle: true
            )

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(matched.channel.name)
                        .font(.callout)
                        .fontWeight(isSelected || isFocused ? .semibold : .medium)
                        .foregroundStyle(.white)
                        .lineLimit(1)

                    if isSelected {
                        Image(systemName: "waveform")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.9))
                    }
                }

                if let subtitleText {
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
                                    : .white.opacity(isFocused ? 0.92 : 0.75)
                            )
                            .lineLimit(1)
                    }
                }
            }

            Spacer(minLength: 8)

            HStack(spacing: 6) {
                if matched.channel.region != .other {
                    OverlayTagPill(title: matched.channel.region.shortLabel)
                }
                if let res = matched.channel.resolutionTier.badgeLabel {
                    OverlayTagPill(title: res)
                }
                if let fps = matched.channel.fpsHint {
                    OverlayTagPill(title: "\(fps)fps")
                }
                if matched.channel.isRaw {
                    OverlayTagPill(title: "RAW")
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
        .padding(.vertical, 13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect(cornerRadius: 16))
    }
}

private struct OverlayTagPill: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.caption2)
            .fontWeight(.medium)
            .foregroundStyle(.white.opacity(0.75))
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(.white.opacity(0.10), in: .rect(cornerRadius: 6))
    }
}

private struct TVOverlayRowButtonStyle: ButtonStyle {
    let isSelected: Bool

    func makeBody(configuration: Configuration) -> some View {
        OverlayRowContainer(
            configuration: configuration,
            isSelected: isSelected
        )
    }

    private struct OverlayRowContainer: View {
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.isFocused) private var isFocused
        let configuration: Configuration
        let isSelected: Bool

        var body: some View {
            let fillOpacity: Double = if isFocused {
                0.26
            } else if isSelected {
                0.15
            } else {
                0.05
            }

            let scale: Double = if reduceMotion {
                1.0
            } else if configuration.isPressed {
                0.98
            } else if isFocused {
                1.025
            } else {
                1.0
            }

            configuration.label
                .background(
                    Color.white.opacity(fillOpacity),
                    in: .rect(cornerRadius: 16)
                )
                .scaleEffect(scale)
                .shadow(color: isFocused ? .black.opacity(0.28) : .clear, radius: 14, y: 6)
                .animation(reduceMotion ? nil : .snappy(duration: 0.16), value: isFocused)
                .animation(reduceMotion ? nil : .snappy(duration: 0.12), value: configuration.isPressed)
        }
    }
}
#endif
