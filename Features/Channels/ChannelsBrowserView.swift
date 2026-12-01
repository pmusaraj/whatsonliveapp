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
                            scope: viewModel.scope,
                            visibleCount: viewModel.visibleCount,
                            favoritesCount: viewModel.favoritesCount,
                            categoryOptions: viewModel.categoryOptions,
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
                            HStack(spacing: 12) {
                                Menu {
                                    Button {
                                        viewModel.updateScope(.all)
                                    } label: {
                                        filterMenuRow(
                                            "All Channels (\(viewModel.visibleCount))",
                                            isSelected: viewModel.scope == .all
                                        )
                                    }

                                    Button {
                                        viewModel.updateScope(.favorites)
                                    } label: {
                                        filterMenuRow(
                                            "Favorites (\(viewModel.favoritesCount))",
                                            isSelected: viewModel.scope == .favorites
                                        )
                                    }

                                    if !viewModel.categoryOptions.isEmpty {
                                        Divider()

                                        ForEach(viewModel.categoryOptions) { category in
                                            Button {
                                                viewModel.updateScope(.category(category.id))
                                            } label: {
                                                filterMenuRow(
                                                    "\(category.displayName) (\(category.count))",
                                                    isSelected: viewModel.scope == .category(category.id)
                                                )
                                            }
                                        }
                                    }
                                } label: {
                                    HStack(spacing: 8) {
                                        Image(systemName: viewModel.scope == .favorites ? "star.fill" : "line.3.horizontal.decrease.circle")
                                            .foregroundStyle(viewModel.scope == .favorites ? Theme.warningAmber : Theme.accentBlue)

                                        Text(viewModel.currentFilterLabel)
                                            .font(.subheadline)
                                            .bold()
                                            .foregroundStyle(Theme.textPrimary)
                                            .lineLimit(1)

                                        Spacer(minLength: 8)

                                        Image(systemName: "chevron.up.chevron.down")
                                            .font(.caption)
                                            .foregroundStyle(Theme.textSecondary)
                                    }
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 11)
                                    .background(Theme.surfacePrimary, in: .rect(cornerRadius: 12))
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 12)
                                            .strokeBorder(Theme.borderHairline, lineWidth: 0.5)
                                    }
                                }

                                Button {
                                    appStore.selectedTab = .search
                                } label: {
                                    Label("Search", systemImage: "magnifyingglass")
                                        .font(.subheadline)
                                        .foregroundStyle(Theme.textPrimary)
                                        .padding(.horizontal, 18)
                                        .padding(.vertical, 10)
                                        .frame(minHeight: 48)
                                        .background(Theme.surfacePrimary, in: Capsule())
                                        .overlay {
                                            Capsule()
                                                .strokeBorder(Theme.borderHairline, lineWidth: 0.5)
                                        }
                                }
                                .buttonStyle(TVPillFocusButtonStyle())
                            }
                            .padding(.horizontal, Theme.screenPadding)
                            .padding(.top, 6)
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
                                            contextTitle: viewModel.currentFilterLabel,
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

    #if os(tvOS)
    @ViewBuilder
    private func filterMenuRow(_ title: String, isSelected: Bool) -> some View {
        if isSelected {
            Label(title, systemImage: "checkmark")
        } else {
            Text(title)
        }
    }
    #endif
}
