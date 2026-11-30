import SwiftUI

struct ServerStatusCard: View {
    let server: XtreamServer
    let totalChannels: Int
    let enabledChannels: Int
    let isSyncing: Bool
    let onSyncNow: () -> Void

    private var statusColor: Color {
        server.accountStatus.caseInsensitiveCompare("Active") == .orderedSame
            ? Theme.statusGreen
            : Theme.warningAmber
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                ServerColorDot(token: server.colorToken, serverName: server.name)

                Text(server.name)
                    .font(.headline)
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)

                Spacer()

                Text(server.sourceKind == .m3u ? "M3U" : server.accountStatus.uppercased())
                    .font(.caption)
                    .bold()
                    .foregroundStyle(server.sourceKind == .m3u ? Theme.accentBlue : statusColor)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background((server.sourceKind == .m3u ? Theme.accentBlue : statusColor).opacity(0.14), in: Capsule())
            }

            HStack(spacing: 10) {
                if server.sourceKind == .xtream {
                    if let exp = server.expirationDate {
                        let expText = Text(exp, format: .dateTime.month(.abbreviated).year())
                        Text("Exp: \(expText)")
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)
                    }

                    Text("\(server.activeConnections)/\(server.maxConnections) conns")
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                }

                Text("\(enabledChannels)/\(totalChannels) ch")
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
            }

            HStack {
                if let lastSynced = server.lastSyncedAt {
                    let relative = Text(lastSynced, format: .relative(presentation: .named))
                    Text("Synced \(relative)")
                        .font(.caption)
                        .foregroundStyle(Theme.textTertiary)
                } else {
                    Text("Not synced yet")
                        .font(.caption)
                        .foregroundStyle(Theme.textTertiary)
                }

                Spacer()

                Button(action: onSyncNow) {
                    if isSyncing {
                        ProgressView()
                            .platformSmallControlSize()
                    } else {
                        Text("Sync Now")
                            .font(.caption)
                            .bold()
                    }
                }
                .buttonStyle(.bordered)
                .platformSmallControlSize()
                .disabled(isSyncing)
            }
        }
        .padding(.vertical, 6)
    }
}
