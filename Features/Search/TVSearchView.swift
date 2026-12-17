#if os(tvOS)
import SwiftData
import SwiftUI

struct TVSearchView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(AppStore.self) private var appStore
    @Environment(ServerStore.self) private var serverStore
    @Environment(SportsGridStore.self) private var sportsGridStore

    @Query(sort: \XtreamServer.createdAt) private var servers: [XtreamServer]

    @State private var searchText = ""
    @State private var channelBrowserVM = ChannelsBrowserViewModel(pageSize: 40)
    @State private var tvSession: TVChannelSession?
    @State private var inspectedChannel: LiveChannel?

    private var serversByID: [UUID: XtreamServer] {
        Dictionary(uniqueKeysWithValues: servers.map { ($0.id, $0) })
    }

    var body: some View {
        NavigationStack {
            TimelineView(.everyMinute) { context in
                let trimmedQuery = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
                let now = context.date
                let matchingEvents: [SportsEvent] = if trimmedQuery.isEmpty {
                    []
                } else {
                    sportsGridStore.liveNowEvents(
                        at: now,
                        filter: .all,
                        watchableOnly: appStore.watchableOnly,
                        searchText: trimmedQuery
                    )
                    + sportsGridStore.startingSoonEvents(
                        at: now,
                        filter: .all,
                        watchableOnly: appStore.watchableOnly,
                        searchText: trimmedQuery
                    )
                    + sportsGridStore.laterEvents(
                        at: now,
                        filter: .all,
                        watchableOnly: appStore.watchableOnly,
                        searchText: trimmedQuery
                    )
                }
                let matchingChannels = trimmedQuery.isEmpty ? [] : channelBrowserVM.displayedItems

                Group {
                    if trimmedQuery.isEmpty {
                        ContentUnavailableView {
                            Label("Search Sports & Channels", systemImage: "magnifyingglass")
                        } description: {
                            Text("Find live matches, teams, leagues, or channels.")
                        }
                    } else if matchingEvents.isEmpty && matchingChannels.isEmpty {
                        ContentUnavailableView.search(text: searchText)
                    } else {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 28) {
                                if !matchingEvents.isEmpty {
                                    SportsGridSection(
                                        title: "SPORTS EVENTS",
                                        showsLiveIndicator: false,
                                        events: matchingEvents,
                                        matchedChannelsByEventID: sportsGridStore.matchedChannelsByEventID,
                                        isResolvingChannels: sportsGridStore.isResolvingChannels,
                                        resolvedEventIDs: sportsGridStore.resolvedEventIDs,
                                        now: now
                                    )
                                }

                                if !matchingChannels.isEmpty {
                                    VStack(alignment: .leading, spacing: 12) {
                                        HStack(spacing: 8) {
                                            Text("CHANNELS")
                                                .font(.subheadline)
                                                .bold()
                                                .foregroundStyle(Theme.textSecondary)

                                            Text(matchingChannels.count, format: .number)
                                                .font(.caption)
                                                .foregroundStyle(Theme.textTertiary)
                                        }
                                        .padding(.horizontal, Theme.screenPadding)

                                        LazyVStack(spacing: 10) {
                                            ForEach(matchingChannels) { item in
                                                ChannelBrowserRow(
                                                    item: item,
                                                    onPlay: {
                                                        tvSession = TVChannelSession.build(
                                                            initialChannelID: item.id,
                                                            orderedChannelIDs: channelBrowserVM.filteredItems.map(\.id),
                                                            contextTitle: "Search: \(trimmedQuery)",
                                                            modelContext: modelContext,
                                                            serversByID: serversByID
                                                        )
                                                    },
                                                    onInspect: {
                                                        inspectedChannel = fetchChannel(id: item.id)
                                                    },
                                                    onToggleFavorite: {
                                                        channelBrowserVM.applyFavorite(channelID: item.id, isFavorite: !item.isFavorite)
                                                        serverStore.toggleFavorite(channelID: item.id, modelContext: modelContext)
                                                    }
                                                )
                                            }
                                        }
                                        .padding(.horizontal, Theme.screenPadding)
                                    }
                                }
                            }
                            .padding(.vertical, 20)
                        }
                    }
                }
                .background(Theme.canvasBackground)
            }
            .tvPinTopTabBar()
            .searchable(text: $searchText, prompt: "Search games, teams, channels")
            .navigationDestination(for: SportsEvent.self) { event in
                WatchEventView(initialEvent: event)
            }
            .task(id: serverStore.catalogRevision) {
                await channelBrowserVM.loadIfNeeded(
                    from: modelContext,
                    catalogRevision: serverStore.catalogRevision,
                    showAdultContent: appStore.showAdultContent
                )
            }
            .task(id: searchText) {
                if !searchText.isEmpty {
                    try? await Task.sleep(for: .milliseconds(120))
                    guard !Task.isCancelled else { return }
                }
                channelBrowserVM.updateSearchQuery(searchText)
            }
            .onChange(of: appStore.showAdultContent) {
                channelBrowserVM.updateShowAdultContent(appStore.showAdultContent)
            }
            .onChange(of: serverStore.favoritesRevision) {
                if let change = serverStore.lastFavoriteChange {
                    channelBrowserVM.applyFavorite(channelID: change.channelID, isFavorite: change.isFavorite)
                }
            }
            .fullScreenCover(item: $tvSession) { session in
                TVDirectChannelPlayerView(
                    session: session,
                    serversByID: serversByID.mapValues { $0.toSummary() },
                    onFavoriteToggled: { channelID, isFavorite in
                        channelBrowserVM.applyFavorite(channelID: channelID, isFavorite: isFavorite)
                    },
                    onDismiss: { tvSession = nil }
                )
            }
            .sheet(item: $inspectedChannel) { channel in
                ChannelInspectorSheet(
                    channel: channel,
                    serverName: serversByID[channel.serverID]?.name ?? "Xtream Server"
                )
            }
        }
    }

    private func fetchChannel(id channelID: String) -> LiveChannel? {
        var descriptor = FetchDescriptor<LiveChannel>(
            predicate: #Predicate { $0.id == channelID }
        )
        descriptor.fetchLimit = 1
        return try? modelContext.fetch(descriptor).first
    }
}
#endif
