import SwiftUI

struct FavoriteGuideTimelineRow: View {
    let row: FavoriteGuideRowData
    let metrics: GuideTimelineMetrics
    let now: Date
    let onSelectProgram: (GuideProgram) -> Void
    let onPlayChannel: () -> Void
    var onInspectChannel: () -> Void = {}
    var onToggleFavorite: () -> Void = {}
    var onRemoveFromRecent: (() -> Void)? = nil

    private var positionedPrograms: [(program: GuideProgram, x: Double, width: Double)] {
        row.programs.compactMap { program in
            guard let frame = metrics.frame(for: program) else { return nil }
            return (program: program, x: frame.x, width: frame.width)
        }
    }

    var body: some View {
        let blocks = positionedPrograms

        ZStack(alignment: .leading) {
            HStack(spacing: 0) {
                ForEach(0 ..< metrics.slotCount, id: \.self) { _ in
                    HStack(spacing: 0) {
                        Rectangle()
                            .fill(Theme.subtleDivider)
                            .frame(width: 0.5)
                        Spacer(minLength: 0)
                    }
                    .frame(width: metrics.slotWidth, height: metrics.rowHeight)
                }
            }

            if blocks.isEmpty {
                let fallbackFrame = metrics.noDataFrame

                Button(action: onPlayChannel) {
                    Text("No data")
                        .font(.caption)
                        .fontWeight(.regular)
                        .foregroundStyle(Theme.textTertiary)
                        .lineLimit(1)
                        .padding(.horizontal, 10)
                        .frame(width: max(fallbackFrame.width - 4, 48), height: metrics.rowHeight - 8, alignment: .leading)
                        .background(Theme.surfacePrimary.opacity(0.6), in: .rect(cornerRadius: 8))
                        .overlay {
                            RoundedRectangle(cornerRadius: 8)
                                .strokeBorder(Theme.borderHairline, lineWidth: 0.5)
                        }
                }
                .accessibilityLabel("Watch \(row.channel.name)")
                .buttonStyle(CardPressButtonStyle(focusedScale: 1.015, cornerRadius: 8))
                .offset(x: fallbackFrame.x + 2)
                .contextMenu {
                    rowContextMenu
                }
            } else {
                ForEach(blocks, id: \.program.id) { item in
                    let isLive = item.program.isLive(at: now)
                    Button {
                        onSelectProgram(item.program)
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.program.title)
                                .font(.caption)
                                .fontWeight(isLive ? .semibold : .medium)
                                .foregroundStyle(Theme.textPrimary)
                                .lineLimit(1)

                            if let subtitle = item.program.subtitle, !subtitle.isEmpty {
                                Text(subtitle)
                                    .font(.caption2)
                                    .foregroundStyle(isLive ? Theme.textPrimary.opacity(0.8) : Theme.textSecondary)
                                    .lineLimit(1)
                            } else {
                                Text("\(item.program.startAt.formatted(.dateTime.hour().minute())) – \(item.program.endAt.formatted(.dateTime.hour().minute()))")
                                    .font(.caption2)
                                    .foregroundStyle(Theme.textSecondary)
                                    .lineLimit(1)
                            }

                            Spacer(minLength: 0)

                            if isLive {
                                LiveProgressBar(progress: item.program.progress(at: now), tint: Theme.accentBlue)
                            }
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 7)
                        .frame(width: max(item.width - 4, 28), height: metrics.rowHeight - 8, alignment: .leading)
                        .background(
                            isLive ? Theme.guideAccentSurface : Theme.surfacePrimary,
                            in: .rect(cornerRadius: 8)
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: 8)
                                .strokeBorder(
                                    isLive ? Theme.accentBlue.opacity(0.55) : Theme.borderHairline,
                                    lineWidth: isLive ? 0.8 : 0.5
                                )
                        }
                    }
                    .buttonStyle(CardPressButtonStyle(focusedScale: 1.015, cornerRadius: 8))
                    .offset(x: item.x + 2)
                    .contextMenu {
                        rowContextMenu
                    }
                }
            }

            Rectangle()
                .fill(Theme.liveRed.opacity(0.75))
                .frame(width: 1.5, height: metrics.rowHeight)
                .offset(x: metrics.xOffset(for: now))
                .allowsHitTesting(false)
        }
        .frame(width: metrics.totalWidth, height: metrics.rowHeight, alignment: .leading)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Theme.subtleDivider)
                .frame(height: 0.5)
        }
    }

    @ViewBuilder
    private var rowContextMenu: some View {
        Button("Watch Now", systemImage: "play.fill", action: onPlayChannel)
        Button("Channel Info", systemImage: "info.circle", action: onInspectChannel)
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
