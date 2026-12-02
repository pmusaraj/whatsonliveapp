import SwiftData
import SwiftUI

struct PPVChannelsView: View {
    private struct Entry: Identifiable, Hashable {
        let id: String
        var channel: ChannelBrowserItem
        let streamID: Int
        let serverID: UUID
        let extracted: ExtractedPPVEvent?
        var liveEPGTitle: String?
        let isPlaceholder: Bool
        let groupLabel: String
    }

    @Environment(\.modelContext) private var modelContext
    @Environment(AppStore.self) private var appStore
    @Environment(ServerStore.self) private var serverStore

    @Query(sort: \XtreamServer.createdAt) private var servers: [XtreamServer]

    @State private var entries: [Entry] = []
    @State private var searchText = ""
    @State private var hideEmptyPlaceholders = true
    @State private var isProbingEPG = false
    @State private var probedTitlesByChannelID: [String: String] = [:]
    #if os(tvOS)
    @State private var tvSession: TVChannelSession?
    #else
    @State private var playingChannel: LiveChannel?
    #endif

    private var serversByID: [UUID: XtreamServer] {
        Dictionary(uniqueKeysWithValues: servers.map { ($0.id, $0) })
    }

    private var filteredEntries: [Entry] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return entries.filter { entry in
            let effectiveEPG = probedTitlesByChannelID[entry.id] ?? entry.liveEPGTitle
            let hasTitle = entry.extracted != nil || !(effectiveEPG ?? "").isEmpty
            if hideEmptyPlaceholders && entry.isPlaceholder && !hasTitle {
                return false
            }
            guard !query.isEmpty else { return true }
            return entry.channel.name.localizedStandardContains(query) ||
                entry.channel.categoryName.localizedStandardContains(query) ||
                (entry.extracted?.title.localizedStandardContains(query) ?? false) ||
                (effectiveEPG?.localizedStandardContains(query) ?? false)
        }
    }

    private var activeEventEntries: [Entry] {
        filteredEntries.filter { entry in
            entry.extracted != nil || !(probedTitlesByChannelID[entry.id] ?? entry.liveEPGTitle ?? "").isEmpty
        }
    }

    private var groupedUnresolvedEntries: [(group: String, items: [Entry])] {
        let activeIDs = Set(activeEventEntries.map(\.id))
        let remaining = filteredEntries.filter { !activeIDs.contains($0.id) }
        let priority = [
            "PPV & Combat",
            "ESPN+ & Streaming Events",
            "League Passes",
            "Overflow Event Channels"
        ]
        let grouped = Dictionary(grouping: remaining, by: \.groupLabel)
        return grouped
            .map { (group: $0.key, items: $0.value) }
            .sorted { lhs, rhs in
                let leftRank = priority.firstIndex(of: lhs.group) ?? Int.max
                let rightRank = priority.firstIndex(of: rhs.group) ?? Int.max
                if leftRank != rightRank {
                    return leftRank < rightRank
                }
                return lhs.group.localizedStandardCompare(rhs.group) == .orderedAscending
            }
    }

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                SportFilterPill(
                    title: "Hide Empty Slots",
                    count: nil,
                    isSelected: hideEmptyPlaceholders,
                    action: { hideEmptyPlaceholders.toggle() }
                )

                Spacer()

                Text("^[\(filteredEntries.count) channel](inflect: true)")
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
            }
            .padding(.horizontal, Theme.screenPadding)
            .padding(.top, 6)

            if filteredEntries.isEmpty {
                if !searchText.isEmpty {
                    ContentUnavailableView.search
                } else {
                    ContentUnavailableView {
                        Label("No Active PPV Events", systemImage: "ticket")
                    } description: {
                        Text(hideEmptyPlaceholders
                            ? "Try checking live EPG for numbered PPV slots or show empty slots."
                            : "No PPV or event channels were found on your synced servers.")
                    } actions: {
                        if hideEmptyPlaceholders {
                            Button("Show All PPV Slots") {
                                hideEmptyPlaceholders = false
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                }
            } else {
                #if os(tvOS)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        if !activeEventEntries.isEmpty {
                            Text("Active Events (\(activeEventEntries.count))")
                                .font(.subheadline)
                                .bold()
                                .foregroundStyle(Theme.textSecondary)
                                .padding(.top, 4)

                            ForEach(activeEventEntries) { entry in
                                PPVChannelProbeRow(
                                    channel: entry.channel,
                                    parsedTitle: entry.extracted?.title,
                                    liveEPGTitle: probedTitlesByChannelID[entry.id] ?? entry.liveEPGTitle,
                                    onPlay: { playEntry(id: entry.id) },
                                    onToggleFavorite: { toggleFavorite(entryID: entry.id) }
                                )
                            }
                        }

                        ForEach(groupedUnresolvedEntries, id: \.group) { section in
                            Text("\(section.group) (\(section.items.count))")
                                .font(.subheadline)
                                .bold()
                                .foregroundStyle(Theme.textSecondary)
                                .padding(.top, 8)

                            ForEach(section.items) { entry in
                                PPVChannelProbeRow(
                                    channel: entry.channel,
                                    parsedTitle: entry.extracted?.title,
                                    liveEPGTitle: probedTitlesByChannelID[entry.id] ?? entry.liveEPGTitle,
                                    onPlay: { playEntry(id: entry.id) },
                                    onToggleFavorite: { toggleFavorite(entryID: entry.id) }
                                )
                            }
                        }
                    }
                    .padding(.horizontal, Theme.screenPadding)
                    .padding(.vertical, 12)
                }
                #else
                List {
                    if !activeEventEntries.isEmpty {
                        Section("Active Events (\(activeEventEntries.count))") {
                            ForEach(activeEventEntries) { entry in
                                PPVChannelProbeRow(
                                    channel: entry.channel,
                                    parsedTitle: entry.extracted?.title,
                                    liveEPGTitle: probedTitlesByChannelID[entry.id] ?? entry.liveEPGTitle,
                                    onPlay: { playEntry(id: entry.id) },
                                    onToggleFavorite: { toggleFavorite(entryID: entry.id) }
                                )
                                .listRowBackground(Theme.surfacePrimary)
                            }
                        }
                    }

                    ForEach(groupedUnresolvedEntries, id: \.group) { section in
                        Section("\(section.group) (\(section.items.count))") {
                            ForEach(section.items) { entry in
                                PPVChannelProbeRow(
                                    channel: entry.channel,
                                    parsedTitle: entry.extracted?.title,
                                    liveEPGTitle: probedTitlesByChannelID[entry.id] ?? entry.liveEPGTitle,
                                    onPlay: { playEntry(id: entry.id) },
                                    onToggleFavorite: { toggleFavorite(entryID: entry.id) }
                                )
                                .listRowBackground(Theme.surfacePrimary)
                            }
                        }
                    }
                }
                .platformGroupedListStyle()
                .platformHideScrollBackground()
                #endif
            }
        }
        .background(Theme.canvasBackground)
        .navigationTitle("PPV & Events")
        .platformInlineNavigationTitle()
        .platformVisibleNavigationBar()
        #if !os(tvOS)
        .searchable(text: $searchText, prompt: "Search fights, teams, PPV channels")
        #endif
        .toolbar {
            if !entries.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task {
                            await probeLiveEPG()
                        }
                    } label: {
                        if isProbingEPG {
                            ProgressView()
                                .platformSmallControlSize()
                        } else {
                            Label("Check Live EPG", systemImage: "antenna.radiowaves.left.and.right")
                        }
                    }
                    .disabled(isProbingEPG)
                }
            }
        }
        .task(id: "\(serverStore.catalogRevision)|\(serverStore.epgRevision)|\(appStore.showAdultContent)") {
            loadEntries()
        }
        #if os(tvOS)
        .fullScreenCover(item: $tvSession) { session in
            TVDirectChannelPlayerView(
                session: session,
                serversByID: serversByID.mapValues { $0.toSummary() },
                onFavoriteToggled: { channelID, isFavorite in
                    if let index = entries.firstIndex(where: { $0.id == channelID }) {
                        entries[index].channel.isFavorite = isFavorite
                    }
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
    }

    private func loadEntries() {
        let now = Date.now
        let channels = (try? modelContext.fetch(
            FetchDescriptor<LiveChannel>(sortBy: [SortDescriptor(\.name)])
        )) ?? []
        let epgMap = serverStore.epgProgramsByKey(
            modelContext: modelContext,
            windowStart: now.addingTimeInterval(-3600),
            windowEnd: now.addingTimeInterval(3600)
        )
        let serverMap = serversByID

        var built: [Entry] = []
        for channel in channels {
            if !appStore.showAdultContent &&
                (SportsCategoryDetector.isAdultCategory(channel.categoryName) ||
                 SportsCategoryDetector.isAdultCategory(channel.name)) {
                continue
            }

            let isPPV = channel.isEventChannel || PPVChannelClassifier.isPPVOrEventChannel(
                name: channel.name,
                categoryName: channel.categoryName
            )
            guard isPPV else { continue }

            let server = serverMap[channel.serverID]
            let localPrograms = ChannelScheduleMatcher.localEPGPrograms(
                serverID: channel.serverID,
                epgChannelID: channel.epgChannelID,
                resolvedEPGChannelID: channel.resolvedEPGChannelID,
                normalizedName: channel.normalizedName,
                region: channel.region,
                in: epgMap
            )
            let liveTitle = localPrograms.first(where: { $0.isLive(at: now) })?.title
            let extracted = PPVChannelClassifier.extractEventInfo(
                from: channel.name,
                categoryName: channel.categoryName
            )
            let isPlaceholder = PPVChannelClassifier.isPlaceholderOrOffline(name: channel.name)

            let browserItem = ChannelBrowserItem(
                id: channel.id,
                serverID: channel.serverID,
                serverName: server?.name ?? "Xtream Server",
                serverColorToken: server?.colorToken ?? .blue,
                name: channel.name,
                categoryID: channel.categoryID,
                categoryKey: "\(channel.serverID.uuidString):\(channel.categoryID)",
                categoryName: channel.categoryName,
                epgChannelID: channel.epgChannelID,
                iconURL: channel.iconURL,
                region: channel.region,
                resolutionLabel: channel.resolutionTier.badgeLabel,
                fpsLabel: channel.fpsHint.map { "\($0)fps" },
                isAdult: false,
                isFavorite: channel.isFavorite,
                searchableText: ""
            )

            built.append(
                Entry(
                    id: channel.id,
                    channel: browserItem,
                    streamID: channel.streamID,
                    serverID: channel.serverID,
                    extracted: extracted,
                    liveEPGTitle: liveTitle,
                    isPlaceholder: isPlaceholder,
                    groupLabel: PPVChannelClassifier.groupLabel(for: channel.categoryName, channelName: channel.name)
                )
            )
        }
        entries = built
    }

    private func probeLiveEPG() async {
        guard !isProbingEPG else { return }
        isProbingEPG = true
        defer { isProbingEPG = false }

        let now = Date.now
        let serverSummaries = Dictionary(uniqueKeysWithValues: servers.map { ($0.id, $0.toSummary()) })
        let candidates = entries
            .filter { entry in
                entry.extracted == nil &&
                    entry.liveEPGTitle == nil &&
                    probedTitlesByChannelID[entry.id] == nil &&
                    serverSummaries[entry.serverID]?.sourceKind == .xtream
            }
            .prefix(30)
        let client = XtreamClient()

        let fetched: [(String, String?)] = await withTaskGroup(of: (String, String?).self) { group in
            var iterator = candidates.makeIterator()
            var inFlight = 0

            while inFlight < 5, let next = iterator.next() {
                guard let server = serverSummaries[next.serverID] else { continue }
                inFlight += 1
                let channelID = next.id
                let streamID = next.streamID
                group.addTask {
                    let programs = (try? await client.fetchShortEPG(
                        baseURL: server.baseURL,
                        username: server.username,
                        password: server.password,
                        userAgent: server.userAgent,
                        streamID: streamID,
                        channelID: channelID,
                        limit: 4
                    )) ?? []
                    let title = programs.first(where: { $0.isLive(at: now) })?.title ?? programs.first?.title
                    return (channelID, title)
                }
            }

            var results: [(String, String?)] = []
            while let pair = await group.next() {
                results.append(pair)
                if !Task.isCancelled, let next = iterator.next(), let server = serverSummaries[next.serverID] {
                    let channelID = next.id
                    let streamID = next.streamID
                    group.addTask {
                        let programs = (try? await client.fetchShortEPG(
                            baseURL: server.baseURL,
                            username: server.username,
                            password: server.password,
                            userAgent: server.userAgent,
                            streamID: streamID,
                            channelID: channelID,
                            limit: 4
                        )) ?? []
                        let title = programs.first(where: { $0.isLive(at: now) })?.title ?? programs.first?.title
                        return (channelID, title)
                    }
                }
            }
            return results
        }

        for (channelID, title) in fetched {
            if let title, !title.isEmpty {
                probedTitlesByChannelID[channelID] = title
            }
        }
    }

    private func toggleFavorite(entryID: String) {
        if let index = entries.firstIndex(where: { $0.id == entryID }) {
            entries[index].channel.isFavorite.toggle()
        }
        serverStore.toggleFavorite(channelID: entryID, modelContext: modelContext)
    }

    private func playEntry(id entryID: String) {
        #if os(tvOS)
        tvSession = TVChannelSession.build(
            initialChannelID: entryID,
            orderedChannelIDs: filteredEntries.map(\.id),
            contextTitle: "PPV & Events",
            modelContext: modelContext,
            serversByID: serversByID
        )
        #else
        playingChannel = fetchChannel(id: entryID)
        #endif
    }

    private func fetchChannel(id channelID: String) -> LiveChannel? {
        var descriptor = FetchDescriptor<LiveChannel>(
            predicate: #Predicate { $0.id == channelID }
        )
        descriptor.fetchLimit = 1
        return try? modelContext.fetch(descriptor).first
    }
}
