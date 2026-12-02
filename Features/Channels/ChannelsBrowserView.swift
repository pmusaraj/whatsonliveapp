import SwiftData
import SwiftUI

struct ChannelsBrowserView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(AppStore.self) private var appStore
    @Environment(ServerStore.self) private var serverStore

    @Query(sort: \XtreamServer.createdAt) private var servers: [XtreamServer]

    @State private var viewModel = ChannelsBrowserViewModel()
    @State private var searchText = ""
    #if os(tvOS)
    @State private var tvSession: TVChannelSession?
    #else
    @State private var isSearchPresented = false
    @State private var playingChannel: LiveChannel?
    #endif
    @State private var inspectedChannel: LiveChannel?

    private var serversByID: [UUID: XtreamServer] {
        Dictionary(uniqueKeysWithValues: servers.map { ($0.id, $0) })
    }

    private var shouldLoadCatalog: Bool {
        #if os(tvOS)
        true
        #else
        switch appStore.selectedTab {
        case .favorites, .channels, .settings:
            true
        default:
            false
        }
        #endif
    }

    private var catalogLoadTrigger: String {
        "\(serverStore.catalogRevision)|\(shouldLoadCatalog)"
    }

    var body: some View {
        #if os(tvOS)
        NavigationStack {
            browserContent
                .toolbar(.hidden, for: .navigationBar)
        }
        #else
        browserContent
        #endif
    }

    private var browserContent: some View {
            VStack(spacing: 0) {
                #if !os(tvOS)
                EditorialScreenHeader(title: "Channels") {
                    if !servers.isEmpty {
                        EditorialHeaderIconButton(
                            title: "Search Channels",
                            systemImage: "magnifyingglass",
                            isActive: isSearchPresented || !searchText.isEmpty,
                            action: toggleSearch
                        )
                    }
                } filterBar: {
                    if !servers.isEmpty {
                        if isSearchPresented || !searchText.isEmpty {
                            EditorialSearchBar(
                                text: $searchText,
                                prompt: "Search channels, categories, EPG",
                                isPresented: $isSearchPresented
                            )
                        }

                        ChannelFilterBar(
                            serverOptions: viewModel.serverOptions,
                            selectedServerID: viewModel.selectedServerID,
                            scope: viewModel.scope,
                            visibleCount: viewModel.visibleCount,
                            categoryOptions: viewModel.categoryOptions,
                            onSelectServer: viewModel.updateServer,
                            onSelectScope: viewModel.updateScope
                        )
                    }
                }
                #endif

                Group {
                    if servers.isEmpty {
                        ContentUnavailableView {
                            Label("No Xtream Servers", systemImage: "tv")
                        } description: {
                            Text("Add an Xtream server in Settings to browse your live channels.")
                        } actions: {
                            Button("Go to Settings") {
                                appStore.selectedTab = .settings
                            }
                            .buttonStyle(.borderedProminent)
                        }
                    } else {
                        VStack(spacing: 10) {
                            #if os(tvOS)
                            TVChannelsFilterBar(
                                serverOptions: viewModel.serverOptions,
                                selectedServerID: viewModel.selectedServerID,
                                scope: viewModel.scope,
                                visibleCount: viewModel.visibleCount,
                                categoryOptions: viewModel.categoryOptions,
                                onSelectServer: viewModel.updateServer,
                                onSelectScope: viewModel.updateScope,
                                onOpenSearch: { appStore.selectedTab = .search }
                            )
                            #endif

                            if viewModel.displayedItems.isEmpty {
                                if !searchText.isEmpty {
                                    ContentUnavailableView.search(text: searchText)
                                } else {
                                    ContentUnavailableView {
                                        Label("No Channels in Filter", systemImage: "line.3.horizontal.decrease.circle")
                                    } description: {
                                        Text("No channels match this filter.")
                                    }
                                }
                            } else {
                                ChannelBrowserListView(
                                    items: viewModel.displayedItems,
                                    onPlay: { item in
                                        #if os(tvOS)
                                        tvSession = TVChannelSession.build(
                                            initialChannelID: item.id,
                                            orderedChannelIDs: viewModel.filteredItems.map(\.id),
                                            contextTitle: viewModel.playbackContextTitle,
                                            modelContext: modelContext,
                                            serversByID: serversByID
                                        )
                                        #else
                                        playingChannel = fetchChannel(id: item.id)
                                        #endif
                                    },
                                    onInspect: { item in
                                        inspectedChannel = fetchChannel(id: item.id)
                                    },
                                    onToggleFavorite: { item in
                                        viewModel.applyFavorite(channelID: item.id, isFavorite: !item.isFavorite)
                                        serverStore.toggleFavorite(channelID: item.id, modelContext: modelContext)
                                    },
                                    onRowAppear: { id in
                                        viewModel.loadMoreIfNeeded(currentItemID: id)
                                    }
                                )
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(Theme.canvasBackground)
            #if !os(tvOS)
            .animation(.snappy(duration: 0.2), value: isSearchPresented)
            #endif
            .task(id: catalogLoadTrigger) {
                guard shouldLoadCatalog else { return }
                viewModel.loadIfNeeded(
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
                viewModel.updateSearchQuery(searchText)
            }
            .onChange(of: appStore.showAdultContent) {
                viewModel.updateShowAdultContent(appStore.showAdultContent)
            }
            .onChange(of: serverStore.favoritesRevision) {
                if let change = serverStore.lastFavoriteChange {
                    viewModel.applyFavorite(channelID: change.channelID, isFavorite: change.isFavorite)
                }
            }
            #if os(tvOS)
            .fullScreenCover(item: $tvSession) { session in
                TVDirectChannelPlayerView(
                    session: session,
                    serversByID: serversByID.mapValues { $0.toSummary() },
                    onFavoriteToggled: { channelID, isFavorite in
                        viewModel.applyFavorite(channelID: channelID, isFavorite: isFavorite)
                    },
                    onDismiss: { tvSession = nil }
                )
            }
            #else
            .sheet(item: $playingChannel) { channel in
                if let server = serversByID[channel.serverID] {
                    WatchChannelSheet(channel: channel, server: server)
                }
            }
            #endif
            .sheet(item: $inspectedChannel) { channel in
                ChannelInspectorSheet(
                    channel: channel,
                    serverName: serversByID[channel.serverID]?.name ?? "Xtream Server"
                )
            }
    }

    private func fetchChannel(id channelID: String) -> LiveChannel? {
        var descriptor = FetchDescriptor<LiveChannel>(
            predicate: #Predicate { $0.id == channelID }
        )
        descriptor.fetchLimit = 1
        return try? modelContext.fetch(descriptor).first
    }

    #if !os(tvOS)
    private func toggleSearch() {
        if isSearchPresented || !searchText.isEmpty {
            searchText = ""
            isSearchPresented = false
        } else {
            isSearchPresented = true
        }
    }
    #endif
}
