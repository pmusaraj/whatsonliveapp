import SwiftData
import SwiftUI

struct ChannelSearchSheet: View {
    @Environment(\.dismiss) private var dismiss

    @Query(sort: \LiveChannel.name) private var allChannels: [LiveChannel]
    @Query private var servers: [XtreamServer]

    @State private var searchText = ""

    let onSelectChannel: (MatchedChannel) -> Void

    private var serversByID: [UUID: XtreamServer] {
        Dictionary(uniqueKeysWithValues: servers.map { ($0.id, $0) })
    }

    private var filteredChannels: [LiveChannel] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            return Array(allChannels.prefix(80))
        }
        return Array(allChannels.filter {
            $0.name.localizedStandardContains(query) ||
            $0.categoryName.localizedStandardContains(query)
        }.prefix(120))
    }

    var body: some View {
        NavigationStack {
            List {
                if filteredChannels.isEmpty {
                    ContentUnavailableView.search
                } else {
                    ForEach(filteredChannels) { channel in
                        if let server = serversByID[channel.serverID] {
                            Button {
                                selectManualChannel(channel, server: server)
                            } label: {
                                HStack(spacing: 10) {
                                    ServerColorDot(
                                        token: server.colorToken,
                                        serverName: server.name
                                    )

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(channel.name)
                                            .font(.subheadline)
                                            .foregroundStyle(Theme.textPrimary)
                                        Text("\(server.name) • \(channel.categoryName)")
                                            .font(.caption)
                                            .foregroundStyle(Theme.textSecondary)
                                    }

                                    Spacer()

                                    if let res = channel.resolutionTier.badgeLabel {
                                        TagPillView(title: res)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .listStyle(.plain)
            .platformHideScrollBackground()
            .background(Theme.canvasBackground)
            .navigationTitle("All Synced Channels")
            .platformInlineNavigationTitle()
            .searchable(text: $searchText, prompt: "Search channel or category")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
        }
    }

    private func selectManualChannel(_ channel: LiveChannel, server: XtreamServer) {
        let manual = MatchedChannel(
            id: "manual:\(channel.id)",
            channel: channel.toSnapshot(),
            serverName: server.name,
            serverColorToken: server.colorToken,
            preferredFormat: server.preferredFormat,
            matchTier: .networkMatch,
            matchReason: "Manual selection",
            score: 0
        )
        onSelectChannel(manual)
        dismiss()
    }
}
