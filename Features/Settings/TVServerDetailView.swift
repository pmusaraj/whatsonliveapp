#if os(tvOS)
import SwiftUI

struct TVServerDetailView: View {
    let server: XtreamServer
    let enabledCategoryCount: Int
    let totalCategoryCount: Int
    let totalChannelCount: Int
    let storedEPGCount: Int
    let isSyncingChannels: Bool
    let isSyncingEPG: Bool
    let onEdit: () -> Void
    let onRequestDelete: () -> Void
    let onSyncChannels: () -> Void
    let onSyncEPG: () -> Void

    private var statusColor: Color {
        server.accountStatus.caseInsensitiveCompare("Active") == .orderedSame
            ? Theme.statusGreen
            : Theme.warningAmber
    }

    private var kindOrStatusLabel: String {
        server.sourceKind == .m3u ? "M3U" : server.accountStatus
    }

    private var kindOrStatusColor: Color {
        server.sourceKind == .m3u ? Theme.accentBlue : statusColor
    }

    private var epgTrailingText: String {
        if let lastEPGSync = server.lastEPGSyncedAt {
            let rel = lastEPGSync.formatted(.relative(presentation: .named))
            return storedEPGCount > 0 ? "\(storedEPGCount.formatted()) programs · Synced \(rel)" : "Synced \(rel)"
        }
        return storedEPGCount > 0 ? "\(storedEPGCount.formatted()) programs" : "Not synced yet"
    }

    private var detailRows: [(label: String, value: String, color: Color)] {
        var rows: [(label: String, value: String, color: Color)] = [
            ("Type", server.sourceKind.displayName, Theme.textPrimary)
        ]

        if server.sourceKind == .xtream {
            rows.append(("Status", server.accountStatus, statusColor))
            rows.append(("Username", server.username.isEmpty ? "None" : server.username, Theme.textPrimary))
            rows.append(("Server URL", server.baseURL, Theme.textPrimary))
            rows.append(("Connections", "\(server.activeConnections) / \(server.maxConnections)", Theme.textPrimary))
            if let exp = server.expirationDate {
                rows.append(("Expires", exp.formatted(.dateTime.day().month().year()), Theme.textPrimary))
            }
            if !server.serverTimezone.isEmpty {
                rows.append(("Timezone", server.serverTimezone, Theme.textPrimary))
            }
            rows.append(("Stream Format", server.preferredFormat.displayName, Theme.textPrimary))
        } else {
            rows.append(("Playlist URL", server.baseURL, Theme.textPrimary))
        }

        rows.append((
            "User-Agent",
            server.userAgent.isEmpty ? XtreamClient.defaultUserAgent : server.userAgent,
            Theme.textPrimary
        ))
        if !server.customEPGURL.isEmpty {
            rows.append(("Custom EPG URL", server.customEPGURL, Theme.textPrimary))
        }
        return rows
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                headerBar
                    .focusSection()

                VStack(alignment: .leading, spacing: 10) {
                    sectionHeader("Sync & Categories")

                    VStack(spacing: 10) {
                        NavigationLink(value: SettingsRoute.categories(server.id)) {
                            TVSettingsRowSurface(
                                title: "Synced Categories",
                                trailingText: "\(enabledCategoryCount) of \(totalCategoryCount) enabled",
                                showsChevron: true
                            )
                        }
                        .buttonStyle(CardPressButtonStyle(focusedScale: 1.018, cornerRadius: 15))

                        NavigationLink(value: SettingsRoute.diagnostics) {
                            TVSettingsRowSurface(
                                title: "Match Diagnostics",
                                showsChevron: true
                            )
                        }
                        .buttonStyle(CardPressButtonStyle(focusedScale: 1.018, cornerRadius: 15))

                        TVSettingsActionRow(
                            title: "Sync Channels Now",
                            trailingText: "\(totalChannelCount.formatted()) ch",
                            isLoading: isSyncingChannels,
                            action: onSyncChannels
                        )

                        TVSettingsActionRow(
                            title: "Sync EPG Now",
                            trailingText: epgTrailingText,
                            isLoading: isSyncingEPG,
                            action: onSyncEPG
                        )
                    }
                }
                .focusSection()

                VStack(alignment: .leading, spacing: 10) {
                    sectionHeader("Details")

                    VStack(spacing: 12) {
                        ForEach(Array(detailRows.enumerated()), id: \.offset) { index, row in
                            if index > 0 {
                                Rectangle()
                                    .fill(Theme.subtleDivider)
                                    .frame(height: 1)
                            }

                            TVSettingsInfoRow(
                                label: row.label,
                                value: row.value,
                                valueColor: row.color
                            )
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.vertical, 20)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.surfacePrimary.opacity(0.78), in: .rect(cornerRadius: 15))
                    .overlay {
                        RoundedRectangle(cornerRadius: 15)
                            .strokeBorder(Color.white.opacity(0.07), lineWidth: 0.75)
                    }
                }
            }
            .frame(maxWidth: 960, alignment: .leading)
            .padding(.horizontal, 24)
            .padding(.top, 24)
            .padding(.bottom, 56)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .background(Theme.canvasBackground)
    }

    private var headerBar: some View {
        HStack(spacing: 14) {
            ServerColorDot(token: server.colorToken, serverName: server.name)

            Text(server.name)
                .font(.title2)
                .bold()
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)

            Text(kindOrStatusLabel)
                .font(.callout)
                .fontWeight(.semibold)
                .foregroundStyle(kindOrStatusColor)

            Spacer(minLength: 16)

            Button(action: onEdit) {
                Text("Edit")
                    .font(.subheadline)
                    .bold()
                    .foregroundStyle(Theme.textPrimary)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
                    .frame(minHeight: 46)
                    .background(Theme.surfacePrimary, in: Capsule())
                    .overlay {
                        Capsule()
                            .strokeBorder(Color.white.opacity(0.09), lineWidth: 0.75)
                    }
            }
            .buttonStyle(TVPillFocusButtonStyle())

            Button(action: onRequestDelete) {
                Text("Delete")
                    .font(.subheadline)
                    .bold()
                    .foregroundStyle(Theme.liveRed)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
                    .frame(minHeight: 46)
                    .background(Theme.liveRed.opacity(0.14), in: Capsule())
                    .overlay {
                        Capsule()
                            .strokeBorder(Theme.liveRed.opacity(0.32), lineWidth: 0.75)
                    }
            }
            .buttonStyle(TVPillFocusButtonStyle())
        }
        .padding(.horizontal, 4)
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.caption)
            .bold()
            .tracking(1.4)
            .foregroundStyle(Theme.textTertiary)
            .padding(.horizontal, 6)
    }
}
#endif
