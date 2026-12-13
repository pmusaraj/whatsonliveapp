import SwiftUI

struct PersistentRadioPlayerBar: View {
    static let compactClearanceHeight: CGFloat = 68
    static let regularClearanceHeight: CGFloat = 80

    let title: String
    let subtitle: String
    let playbackState: PlaybackState
    var isMuted: Bool = false
    var showsMuteButton: Bool = false
    var onOpenSource: (() -> Void)? = nil
    let onTogglePlayPause: () -> Void
    var onToggleMute: (() -> Void)? = nil
    var onRetry: (() -> Void)? = nil
    let onStop: () -> Void

    private var isFailed: Bool {
        if case .failed = playbackState {
            return true
        }
        return false
    }

    var body: some View {
        #if os(tvOS)
        barRow
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .background(Theme.surfacePrimary, in: .rect(cornerRadius: 16))
            .overlay {
                RoundedRectangle(cornerRadius: 16)
                    .strokeBorder(Theme.borderHairline, lineWidth: 1)
            }
            .shadow(color: .black.opacity(0.45), radius: 18, y: 8)
            .focusSection()
        #else
        GlassEffectContainer {
            barRow
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .glassEffect(.regular.interactive(), in: .capsule)
        }
        #endif
    }

    private var barRow: some View {
        HStack(spacing: 10) {
            leadingBadge

            if let onOpenSource {
                Button(action: onOpenSource) {
                    stationLabels
                }
                .buttonStyle(.plain)
                .contentShape(.rect)
                .accessibilityHint("Opens the active channel screen")
            } else {
                stationLabels
            }

            Spacer(minLength: 8)

            HStack(spacing: 8) {
                if showsMuteButton, let onToggleMute {
                    Button(
                        isMuted ? "Unmute Radio" : "Mute Radio",
                        systemImage: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                        action: onToggleMute
                    )
                    .labelStyle(.iconOnly)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 34, height: 34)
                    .background(Theme.surfaceElevated, in: Circle())
                    .overlay {
                        Circle()
                            .strokeBorder(Theme.borderHairline, lineWidth: 0.75)
                    }
                    .buttonStyle(.plain)
                }

                if isFailed, let onRetry {
                    Button("Retry Radio", systemImage: "arrow.clockwise", action: onRetry)
                        .labelStyle(.iconOnly)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                        .background(Theme.accentBlue, in: Circle())
                        .buttonStyle(.plain)
                } else if playbackState == .playing || playbackState == .paused {
                    Button(
                        playbackState == .paused ? "Play Radio" : "Pause Radio",
                        systemImage: playbackState == .paused ? "play.fill" : "pause.fill",
                        action: onTogglePlayPause
                    )
                    .labelStyle(.iconOnly)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(Theme.accentBlue, in: Circle())
                    .buttonStyle(.plain)
                }

                Button("Stop Radio", systemImage: "xmark", action: onStop)
                    .labelStyle(.iconOnly)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 34, height: 34)
                    .background(Theme.surfaceElevated, in: Circle())
                    .overlay {
                        Circle()
                            .strokeBorder(Theme.borderHairline, lineWidth: 0.75)
                    }
                    .buttonStyle(.plain)
            }
        }
    }

    private var leadingBadge: some View {
        ZStack {
            Circle()
                .fill(isFailed ? Theme.warningAmber.opacity(0.18) : Theme.accentBlue.opacity(0.18))
                .frame(width: 36, height: 36)

            switch playbackState {
            case .connecting, .buffering, .reconnecting:
                ProgressView()
                    .tint(Theme.accentBlue)
            case .failed:
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.warningAmber)
            default:
                Image(systemName: "antenna.radiowaves.left.and.right")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.accentBlue)
            }
        }
        .accessibilityHidden(true)
    }

    private var stationLabels: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)

            HStack(spacing: 5) {
                switch playbackState {
                case .playing:
                    Circle()
                        .fill(Theme.statusGreen)
                        .frame(width: 6, height: 6)
                    Text("LIVE RADIO")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Theme.statusGreen)
                case .paused:
                    Text("Paused")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(Theme.textSecondary)
                case .connecting, .buffering:
                    Text("Connecting...")
                        .font(.caption2)
                        .foregroundStyle(Theme.textSecondary)
                case .reconnecting(let attempt, let maxAttempts):
                    Text("Reconnecting (\(attempt)/\(maxAttempts))...")
                        .font(.caption2)
                        .foregroundStyle(Theme.textSecondary)
                case .failed(_, let kind):
                    Text(kind.alertTitle)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(Theme.warningAmber)
                case .idle:
                    EmptyView()
                }

                if !subtitle.isEmpty {
                    let prefix = playbackState == .idle ? "" : "· "
                    Text("\(prefix)\(subtitle)")
                        .font(.caption2)
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }
            }
            .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
