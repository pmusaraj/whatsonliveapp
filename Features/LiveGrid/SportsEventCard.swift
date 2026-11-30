import SwiftUI

struct SportsEventCard: View {
    let event: SportsEvent
    let matchedChannels: [MatchedChannel]
    var isResolvingChannels: Bool = false
    let now: Date

    private var isLive: Bool {
        event.isLive(at: now)
    }

    private var matchProgress: Double {
        let duration = event.endAt.timeIntervalSince(event.startAt)
        guard duration > 0 else { return 0 }
        return min(max(now.timeIntervalSince(event.startAt) / duration, 0), 1)
    }

    private var visibleRegions: [BroadcastRegion] {
        var seen = Set<BroadcastRegion>()
        var ordered: [BroadcastRegion] = []
        for broadcast in event.targetRegionBroadcasts where seen.insert(broadcast.region).inserted {
            ordered.append(broadcast.region)
            if ordered.count == 4 { break }
        }
        return ordered
    }

    private var topResolutionLabel: String? {
        matchedChannels
            .map(\.channel.resolutionTier)
            .max()?
            .badgeLabel
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .center, spacing: 6) {
                Text(event.competitionLabel)
                    .font(.caption2)
                    .bold()
                    .textCase(.uppercase)
                    .tracking(0.3)
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)

                if event.isPPV {
                    TagPillView(
                        title: "PPV",
                        tint: Theme.warningAmber,
                        background: Theme.warningAmber.opacity(0.16)
                    )
                }

                Spacer(minLength: 4)

                if !isLive {
                    Text(event.startAt, format: .dateTime.hour().minute())
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                }
            }

            Text(event.displayTitle)
                .font(.headline)
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)

            if !visibleRegions.isEmpty {
                HStack(spacing: 5) {
                    ForEach(visibleRegions) { region in
                        TagPillView(title: region.shortLabel)
                    }
                }
            }

            Spacer(minLength: 2)

            VStack(alignment: .leading, spacing: 6) {
                if matchedChannels.isEmpty && isResolvingChannels {
                    ChannelPillShimmerView()
                } else {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(matchedChannels.isEmpty ? Theme.textTertiary : Theme.statusGreen)
                            .frame(width: 6, height: 6)

                        if matchedChannels.isEmpty {
                            Text("No channels")
                                .font(.caption)
                                .foregroundStyle(Theme.textTertiary)
                                .lineLimit(1)
                        } else {
                            let countText = Text("^[\(matchedChannels.count) channel](inflect: true)")
                            if let res = topResolutionLabel {
                                Text("\(countText) • \(res)")
                                    .font(.caption)
                                    .foregroundStyle(Theme.textPrimary)
                                    .lineLimit(1)
                            } else {
                                countText
                                    .font(.caption)
                                    .foregroundStyle(Theme.textPrimary)
                                    .lineLimit(1)
                            }
                        }
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        matchedChannels.isEmpty
                            ? Theme.surfaceSecondary.opacity(0.6)
                            : Theme.statusGreen.opacity(0.14),
                        in: .rect(cornerRadius: Theme.pillCornerRadius)
                    )
                }

                if isLive {
                    LiveProgressBar(progress: matchProgress, tint: Theme.liveRed)
                }
            }
        }
        #if os(tvOS)
        .padding(20)
        .frame(maxWidth: .infinity, minHeight: 210, alignment: .topLeading)
        #else
        .padding(13)
        .frame(maxWidth: .infinity, minHeight: 150, alignment: .topLeading)
        #endif
        .background(Theme.surfacePrimary, in: .rect(cornerRadius: Theme.cardCornerRadius))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.cardCornerRadius)
                .strokeBorder(Theme.borderHairline, lineWidth: 0.5)
        }
    }
}
