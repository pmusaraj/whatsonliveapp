import SwiftUI

struct MatchDiagnosticsRow: View {
    let item: DiagnosticBroadcastRowData

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                TagPillView(title: item.broadcast.region.shortLabel)

                VStack(alignment: .leading, spacing: 2) {
                    Text(item.broadcast.channelName)
                        .font(.subheadline)
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)

                    Text(item.broadcast.canonicalNetworkID ?? item.broadcast.strippedChannelID)
                        .font(.caption)
                        .foregroundStyle(Theme.textTertiary)
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                if item.matchedCount > 0 {
                    TagPillView(
                        title: "\(item.matchedCount) matched",
                        tint: Theme.statusGreen,
                        background: Theme.statusGreen.opacity(0.14)
                    )
                } else {
                    TagPillView(
                        title: "Unmatched",
                        tint: Theme.warningAmber,
                        background: Theme.warningAmber.opacity(0.14)
                    )
                }
            }

            if item.matchedCount == 0 {
                if item.nearMisses.isEmpty {
                    Text("No close channel name found on server.")
                        .font(.caption)
                        .foregroundStyle(Theme.textTertiary)
                } else {
                    ForEach(item.nearMisses) { candidate in
                        let suffix = candidate.isCategoryEnabled ? "" : " (category off)"
                        Text("Closest: \(candidate.rawName)\(suffix)")
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(1)
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }
}
