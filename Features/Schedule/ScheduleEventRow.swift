import SwiftUI

struct ScheduleEventRow: View {
    let event: SportsEvent
    let matchedChannels: [MatchedChannel]
    let now: Date

    private var regions: [BroadcastRegion] {
        var seen = Set<BroadcastRegion>()
        return event.targetRegionBroadcasts.compactMap { broadcast in
            seen.insert(broadcast.region).inserted ? broadcast.region : nil
        }
    }

    private var statusAccentColor: Color {
        if event.isLive(at: now) {
            return Theme.liveRed
        }
        if event.isStartingSoon(at: now, withinHours: 3) {
            return Theme.accentBlue
        }
        return Theme.borderHairline
    }

    private var topResolutionLabel: String? {
        matchedChannels
            .map(\.channel.resolutionTier)
            .max()?
            .badgeLabel
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            RoundedRectangle(cornerRadius: 1.5)
                .fill(statusAccentColor)
                .frame(width: 3)
                .padding(.vertical, 2)

            VStack(alignment: .leading, spacing: 4) {
                if event.isLive(at: now) {
                    LiveStatusBadge()
                } else {
                    Text(event.startAt, format: .dateTime.hour().minute())
                        .font(.subheadline)
                        .bold()
                        .foregroundStyle(Theme.textPrimary)
                }

                Text(event.sportCategoryLabel)
                    .font(.caption)
                    .foregroundStyle(Theme.textTertiary)
            }
            .frame(width: 72, alignment: .leading)

            VStack(alignment: .leading, spacing: 6) {
                Text(event.competitionLabel)
                    .font(.caption)
                    .bold()
                    .foregroundStyle(Theme.textSecondary)

                Text(event.displayTitle)
                    .font(.headline)
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(2)

                HStack(spacing: 5) {
                    ForEach(regions.prefix(5)) { region in
                        TagPillView(title: region.shortLabel)
                    }

                    Spacer()

                    if !matchedChannels.isEmpty {
                        let countText = Text("^[\(matchedChannels.count) ch](inflect: true)")
                        if let res = topResolutionLabel {
                            Text("\(countText) • \(res)")
                                .font(.caption)
                                .foregroundStyle(Theme.statusGreen)
                        } else {
                            countText
                                .font(.caption)
                                .foregroundStyle(Theme.statusGreen)
                        }
                    }
                }
            }
        }
        .padding(.vertical, 6)
    }
}
