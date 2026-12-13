import SwiftData
import SwiftUI

struct MatchDiagnosticsView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(AppStore.self) private var appStore
    @Environment(ServerStore.self) private var serverStore
    @Environment(SportsGridStore.self) private var sportsGridStore

    @Query private var categories: [LiveCategory]
    @Query private var channels: [LiveChannel]

    @State private var rows: [DiagnosticBroadcastRowData] = []
    @State private var isRecomputing = false

    private var enabledCategoryKeys: Set<String> {
        Set(categories.filter(\.isEnabled).map { "\($0.serverID.uuidString):\($0.categoryID)" })
    }

    private var enabledChannelsCount: Int {
        channels.count(where: { enabledCategoryKeys.contains("\($0.serverID.uuidString):\($0.categoryID)") })
    }

    private var recognizedNetworksCount: Int {
        channels.count(where: {
            enabledCategoryKeys.contains("\($0.serverID.uuidString):\($0.categoryID)") &&
            $0.canonicalNetworkID != nil
        })
    }

    private var matchedEventsCount: Int {
        sportsGridStore.events.count(where: { !sportsGridStore.matchedChannels(for: $0.id).isEmpty })
    }

    var body: some View {
        #if os(tvOS)
        TVMatchDiagnosticsView(
            enabledChannelsCount: enabledChannelsCount,
            totalChannelsCount: channels.count,
            recognizedNetworksCount: recognizedNetworksCount,
            matchedEventsCount: matchedEventsCount,
            totalEventsCount: sportsGridStore.events.count,
            rows: rows,
            isRecomputing: isRecomputing,
            onReNormalize: {
                Task {
                    await reNormalizeAndRefresh()
                }
            }
        )
        .toolbar(.hidden, for: .navigationBar)
        .task {
            recomputeDiagnostics()
        }
        #else
        List {
            Section("Overview") {
                LabeledContent("Enabled Channels", value: "\(enabledChannelsCount) / \(channels.count)")
                    .listRowBackground(Theme.surfacePrimary)

                LabeledContent("Recognized Networks", value: "\(recognizedNetworksCount)")
                    .listRowBackground(Theme.surfacePrimary)

                LabeledContent("Matched Events", value: "\(matchedEventsCount) / \(sportsGridStore.events.count)")
                    .listRowBackground(Theme.surfacePrimary)

                Button {
                    Task {
                        await reNormalizeAndRefresh()
                    }
                } label: {
                    HStack {
                        Text("Re-Normalize & Re-Match")
                        Spacer()
                        if isRecomputing {
                            ProgressView()
                                .platformSmallControlSize()
                        }
                    }
                }
                .disabled(isRecomputing)
                .listRowBackground(Theme.surfacePrimary)
            }

            Section("Scheduled Broadcasts (\(rows.count))") {
                if rows.isEmpty {
                    Text("Load the live sports schedule to inspect broadcast matching.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                        .listRowBackground(Theme.surfacePrimary)
                } else {
                    ForEach(rows) { item in
                        MatchDiagnosticsRow(item: item)
                            .listRowBackground(Theme.surfacePrimary)
                    }
                }
            }
        }
        .platformGroupedListStyle()
        .platformHideScrollBackground()
        .background(Theme.canvasBackground)
        .navigationTitle("Match Diagnostics")
        .platformInlineNavigationTitle()
        .platformVisibleNavigationBar()
        .task {
            recomputeDiagnostics()
        }
        #endif
    }

    private func reNormalizeAndRefresh() async {
        isRecomputing = true
        defer { isRecomputing = false }

        await serverStore.reNormalizeStoredData(
            modelContext: modelContext,
            enableNewlyDetectedCategories: false
        )
        let inputs = serverStore.matchingInputs(modelContext: modelContext)
        let epgByKey = serverStore.epgProgramsByKey(modelContext: modelContext)
        await sportsGridStore.rematchChannels(
            channels: inputs.channels,
            serversByID: inputs.serversByID,
            preferredRegions: appStore.preferredRegions,
            epgProgramsByKey: epgByKey
        )
        recomputeDiagnostics()
    }

    private func recomputeDiagnostics() {
        let enabledKeys = enabledCategoryKeys
        let snapshotsWithStatus: [(channel: LiveChannelSnapshot, isCategoryEnabled: Bool)] = channels.map { channel in
            let enabled = enabledKeys.contains("\(channel.serverID.uuidString):\(channel.categoryID)")
            return (channel.toSnapshot(), enabled)
        }
        let enabledSnapshots = snapshotsWithStatus.filter(\.isCategoryEnabled).map(\.channel)

        var seenBroadcasts: [String: EventBroadcast] = [:]
        for event in sportsGridStore.events {
            for broadcast in event.targetRegionBroadcasts {
                let key = "\(broadcast.region.rawValue)|\(broadcast.canonicalNetworkID ?? broadcast.channelName.lowercased())"
                if seenBroadcasts[key] == nil {
                    seenBroadcasts[key] = broadcast
                }
            }
        }

        var computed: [DiagnosticBroadcastRowData] = []
        for (key, broadcast) in seenBroadcasts {
            let matchCount = enabledSnapshots.count(where: { channel in
                channelMatchesBroadcast(channel, broadcast: broadcast)
            })
            let nearMisses: [ChannelDiagnosticCandidate] = matchCount == 0
                ? FuzzyChannelMatcher.nearMissCandidates(for: broadcast, channels: snapshotsWithStatus, limit: 2)
                : []

            computed.append(
                DiagnosticBroadcastRowData(
                    id: key,
                    broadcast: broadcast,
                    matchedCount: matchCount,
                    nearMisses: nearMisses
                )
            )
        }

        computed.sort { lhs, rhs in
            if (lhs.matchedCount == 0) != (rhs.matchedCount == 0) {
                return lhs.matchedCount == 0
            }
            if lhs.broadcast.region != rhs.broadcast.region {
                return lhs.broadcast.region.rawValue < rhs.broadcast.region.rawValue
            }
            return lhs.broadcast.channelName.localizedStandardCompare(rhs.broadcast.channelName) == .orderedAscending
        }

        rows = computed
    }

    private func channelMatchesBroadcast(_ channel: LiveChannelSnapshot, broadcast: EventBroadcast) -> Bool {
        if !channel.epgChannelID.isEmpty {
            let normalizedEPG = HeyWhatsOnClient.stripProviderPrefix(from: channel.epgChannelID).lowercased()
            if normalizedEPG == broadcast.strippedChannelID.lowercased(),
               channel.region == .other || channel.region == broadcast.region {
                return true
            }
        }

        if let channelNetwork = channel.canonicalNetworkID,
           let broadcastNetwork = broadcast.canonicalNetworkID,
           channelNetwork == broadcastNetwork,
           channel.region == .other || channel.region == broadcast.region {
            return true
        }

        return FuzzyChannelMatcher.score(
            channelName: channel.normalizedName,
            channelRegion: channel.region,
            against: broadcast
        ) != nil
    }
}
