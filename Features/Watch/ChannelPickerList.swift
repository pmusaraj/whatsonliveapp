import SwiftUI

struct ChannelPickerList: View {
    @Environment(PlayerStore.self) private var playerStore

    let channels: [MatchedChannel]
    var scheduledBroadcasts: [EventBroadcast] = []
    let selectedChannelID: String?
    let onSelect: (MatchedChannel) -> Void
    let onToggleFavorite: (MatchedChannel) -> Void

    @State private var activeFilter: WatchChannelFilter = .all

    private var availableFilters: [WatchChannelFilter] {
        var filters: [WatchChannelFilter] = [.all]
        if channels.contains(where: { $0.channel.resolutionTier == .uhd4K }) {
            filters.append(.uhd4K)
        }
        if channels.contains(where: { ($0.channel.fpsHint ?? 0) >= 50 }) {
            filters.append(.highFPS)
        }
        if channels.contains(where: { $0.matchTier == .eventNameMatch || $0.channel.isEventChannel }) {
            filters.append(.eventFeeds)
        }
        return filters
    }

    private var filteredChannels: [MatchedChannel] {
        channels.filter { activeFilter.matches($0) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Channels (\(channels.count))")
                    .font(.headline)
                    .foregroundStyle(Theme.textPrimary)

                Spacer()
            }
            .padding(.horizontal, Theme.screenPadding)

            if availableFilters.count > 1 {
                ScrollView(.horizontal) {
                    HStack(spacing: 6) {
                        ForEach(availableFilters) { filter in
                            SportFilterPill(
                                title: filter.title,
                                count: nil,
                                isSelected: activeFilter == filter,
                                action: { activeFilter = filter }
                            )
                        }
                    }
                    .padding(.horizontal, Theme.screenPadding)
                }
                .scrollIndicators(.hidden)
            }

            if filteredChannels.isEmpty {
                ContentUnavailableView {
                    Label("No Matching Channels", systemImage: "tv")
                } description: {
                    if channels.isEmpty && !scheduledBroadcasts.isEmpty {
                        let preview = scheduledBroadcasts
                            .prefix(4)
                            .map { "\($0.region.shortLabel) \($0.channelName)" }
                            .joined(separator: ", ")
                        Text("Looking for: \(preview)")
                    } else {
                        Text(channels.isEmpty
                            ? "No channels from your enabled categories matched automatically."
                            : "Try clearing the active filter.")
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(filteredChannels) { matched in
                            MatchedChannelRow(
                                matched: matched,
                                isSelected: matched.id == selectedChannelID,
                                isRecentlyFailed: playerStore.healthTracker.isRecentlyFailed(matched.channel.id),
                                onSelect: { onSelect(matched) },
                                onToggleFavorite: { onToggleFavorite(matched) }
                            )
                        }
                    }
                    .padding(.horizontal, Theme.screenPadding)
                    .padding(.bottom, 16)
                }
            }
        }
    }
}
