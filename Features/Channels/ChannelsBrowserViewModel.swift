import Foundation
import Observation
import SwiftData

private struct RawCategoryEntry: Sendable {
    let id: String
    let serverID: UUID
    let name: String
    let isAdult: Bool
}

private struct LoadedCatalogSnapshot: Sendable {
    let items: [ChannelBrowserItem]
    let allItemIndexByID: [String: Int]
    let rawCategories: [RawCategoryEntry]
    let orderedServerIDs: [UUID]
    let serverNamesByID: [UUID: String]
    let serverColorTokensByID: [UUID: ServerColorToken]
    let serverCount: Int
}

@Observable
@MainActor
final class ChannelsBrowserViewModel {
    static let defaultPageSize = 200
    private static let prefetchThreshold = 30

    private var allItems: [ChannelBrowserItem] = []
    private var allItemIndexByID: [String: Int] = [:]
    private var filteredItemIndexByID: [String: Int] = [:]
    private var rawCategories: [RawCategoryEntry] = []
    private var orderedServerIDs: [UUID] = []
    private var serverNamesByID: [UUID: String] = [:]
    private var serverColorTokensByID: [UUID: ServerColorToken] = [:]
    private var serverCount = 0
    private var loadedRevision: Int?
    private var loadedEPGRevision: Int?
    private var loadGeneration = 0

    private(set) var isLoading = false
    private(set) var selectedServerID: UUID?
    private(set) var scope: ChannelsFilterScope = .all
    private(set) var showAdultContent = false
    private var foldedSearchQuery = ""

    private(set) var totalAllServersCount = 0
    private(set) var serverOptions: [ChannelServerOption] = []
    private(set) var currentServerLabel = "All Servers (0)"
    private(set) var visibleCount = 0
    private(set) var categoryOptions: [ChannelCategoryOption] = []
    private(set) var currentFilterLabel = "All Channels (0)"
    private(set) var filteredItems: [ChannelBrowserItem] = []
    private(set) var displayedItems: [ChannelBrowserItem] = []

    var hasMultipleServers: Bool {
        serverOptions.count > 1
    }

    var selectedServerOption: ChannelServerOption? {
        selectedServerID.flatMap { id in
            serverOptions.first { $0.id == id }
        }
    }

    func item(for channelID: String) -> ChannelBrowserItem? {
        allItemIndexByID[channelID].map { allItems[$0] }
    }

    func windowChannelIDs(around channelID: String, maxWindow: Int = 80) -> [String] {
        let effectiveMax = max(maxWindow, 1)
        guard !filteredItems.isEmpty else { return [channelID] }
        if filteredItems.count <= effectiveMax {
            var ids = filteredItems.map(\.id)
            if filteredItemIndexByID[channelID] == nil {
                ids.insert(channelID, at: 0)
            }
            return ids
        }
        guard let center = filteredItemIndexByID[channelID] else {
            return [channelID] + filteredItems.prefix(effectiveMax - 1).map(\.id)
        }
        let half = effectiveMax / 2
        var start = max(center - half, 0)
        var end = min(start + effectiveMax, filteredItems.count)
        if end - start < effectiveMax {
            start = max(end - effectiveMax, 0)
            end = min(start + effectiveMax, filteredItems.count)
        }
        return filteredItems[start..<end].map(\.id)
    }

    var playbackContextTitle: String {
        guard let server = selectedServerOption else {
            return currentFilterLabel
        }
        return scope == .all ? "\(server.name) (\(visibleCount))" : "\(server.name) · \(currentFilterLabel)"
    }

    private var displayLimit: Int
    private let pageSize: Int

    init(pageSize: Int = ChannelsBrowserViewModel.defaultPageSize) {
        self.pageSize = max(pageSize, 1)
        self.displayLimit = self.pageSize
    }

    func loadIfNeeded(
        from modelContext: ModelContext,
        catalogRevision: Int,
        epgRevision: Int = 0,
        showAdultContent: Bool,
        includeSearchText: Bool = true
    ) async {
        if loadedRevision == catalogRevision && loadedEPGRevision == epgRevision {
            updateShowAdultContent(showAdultContent)
            return
        }

        if modelContext.hasChanges {
            try? modelContext.save()
        }

        loadGeneration += 1
        let generation = loadGeneration
        let container = modelContext.container
        if allItems.isEmpty {
            isLoading = true
        }
        defer {
            if generation == loadGeneration && isLoading {
                isLoading = false
            }
        }

        let snapshot = await Task.detached(priority: .userInitiated) {
            Self.loadCatalogSnapshot(from: container, includeSearchText: includeSearchText)
        }.value

        guard !Task.isCancelled, generation == loadGeneration else { return }

        allItems = snapshot.items
        allItemIndexByID = snapshot.allItemIndexByID
        rawCategories = snapshot.rawCategories
        orderedServerIDs = snapshot.orderedServerIDs
        serverNamesByID = snapshot.serverNamesByID
        serverColorTokensByID = snapshot.serverColorTokensByID
        serverCount = snapshot.serverCount

        loadedRevision = catalogRevision
        loadedEPGRevision = epgRevision
        self.showAdultContent = showAdultContent
        displayLimit = pageSize
        isLoading = false
        rebuildIndexesAndFilter()
    }

    nonisolated private static func loadCatalogSnapshot(
        from container: ModelContainer,
        includeSearchText: Bool
    ) -> LoadedCatalogSnapshot {
        let context = ModelContext(container)
        context.autosaveEnabled = false

        let servers = (try? context.fetch(FetchDescriptor<XtreamServer>(sortBy: [SortDescriptor(\.createdAt)]))) ?? []
        let categories = (try? context.fetch(FetchDescriptor<LiveCategory>(sortBy: [SortDescriptor(\.name)]))) ?? []
        let channels = (try? context.fetch(FetchDescriptor<LiveChannel>(sortBy: [SortDescriptor(\.name)]))) ?? []

        let serverSummaryByID = Dictionary(
            uniqueKeysWithValues: servers.map { ($0.id, (name: $0.name, colorToken: $0.colorToken)) }
        )
        let orderedServerIDs = servers.map(\.id)
        let serverNamesByID = serverSummaryByID.mapValues(\.name)
        let serverColorTokensByID = serverSummaryByID.mapValues(\.colorToken)

        let adultCategoryIDs = Set(
            categories
                .filter { SportsCategoryDetector.isAdultCategory($0.name) }
                .map(\.id)
        )

        let rawCategories = categories.map { category in
            RawCategoryEntry(
                id: category.id,
                serverID: category.serverID,
                name: category.name,
                isAdult: adultCategoryIDs.contains(category.id)
            )
        }

        var items: [ChannelBrowserItem] = []
        items.reserveCapacity(channels.count)
        var indexMap: [String: Int] = [:]
        indexMap.reserveCapacity(channels.count)

        for channel in channels {
            let categoryKey = "\(channel.serverID.uuidString):\(channel.categoryID)"
            let serverInfo = serverSummaryByID[channel.serverID]
            let isAdult = adultCategoryIDs.contains(categoryKey) || SportsCategoryDetector.isAdultCategory(channel.name)
            let searchableText = includeSearchText
                ? foldForSearch("\(channel.name) \(channel.categoryName) \(channel.epgChannelID)")
                : ""
            let item = ChannelBrowserItem(
                id: channel.id,
                serverID: channel.serverID,
                serverName: serverInfo?.name ?? "Xtream Server",
                serverColorToken: serverInfo?.colorToken ?? .blue,
                name: channel.name,
                categoryID: channel.categoryID,
                categoryKey: categoryKey,
                categoryName: channel.categoryName,
                epgChannelID: channel.epgChannelID,
                iconURL: channel.iconURL,
                region: channel.region,
                resolutionLabel: channel.resolutionTier.badgeLabel,
                fpsLabel: channel.fpsHint.map { "\($0)fps" },
                isAdult: isAdult,
                isFavorite: channel.isFavorite,
                searchableText: searchableText,
                normalizedName: channel.normalizedName,
                resolvedEPGChannelID: channel.resolvedEPGChannelID,
                canonicalNetworkID: channel.canonicalNetworkID
            )
            indexMap[item.id] = items.count
            items.append(item)
        }

        return LoadedCatalogSnapshot(
            items: items,
            allItemIndexByID: indexMap,
            rawCategories: rawCategories,
            orderedServerIDs: orderedServerIDs,
            serverNamesByID: serverNamesByID,
            serverColorTokensByID: serverColorTokensByID,
            serverCount: servers.count
        )
    }

    func configure(
        items: [ChannelBrowserItem],
        categories: [(id: String, serverID: UUID, name: String, isAdult: Bool)],
        serverNamesByID: [UUID: String],
        serverColorTokensByID: [UUID: ServerColorToken] = [:],
        serverOrder: [UUID]? = nil,
        showAdultContent: Bool
    ) {
        allItems = items
        rebuildAllItemIndex()
        rawCategories = categories.map {
            RawCategoryEntry(id: $0.id, serverID: $0.serverID, name: $0.name, isAdult: $0.isAdult)
        }
        self.serverNamesByID = serverNamesByID
        self.serverColorTokensByID = serverColorTokensByID
        orderedServerIDs = serverOrder ?? serverNamesByID.keys.sorted { lhs, rhs in
            let leftName = serverNamesByID[lhs] ?? ""
            let rightName = serverNamesByID[rhs] ?? ""
            if leftName != rightName {
                return leftName.localizedStandardCompare(rightName) == .orderedAscending
            }
            return lhs.uuidString < rhs.uuidString
        }
        serverCount = serverNamesByID.count
        self.showAdultContent = showAdultContent
        displayLimit = pageSize
        rebuildIndexesAndFilter()
    }

    func updateServer(_ serverID: UUID?) {
        guard selectedServerID != serverID else { return }
        selectedServerID = serverID
        displayLimit = pageSize
        rebuildIndexesAndFilter()
    }

    func updateScope(_ newScope: ChannelsFilterScope) {
        guard scope != newScope else { return }
        scope = newScope
        displayLimit = pageSize
        updateCurrentFilterLabel()
        rebuildFilteredItems()
    }

    func updateShowAdultContent(_ enabled: Bool) {
        guard showAdultContent != enabled else { return }
        showAdultContent = enabled
        displayLimit = pageSize
        rebuildIndexesAndFilter()
    }

    func updateSearchQuery(_ rawQuery: String) {
        let folded = Self.foldForSearch(rawQuery)
        guard folded != foldedSearchQuery else { return }
        foldedSearchQuery = folded
        displayLimit = pageSize
        rebuildFilteredItems()
    }

    func applyFavorite(channelID: String, isFavorite: Bool) {
        guard let index = allItemIndexByID[channelID],
              allItems[index].isFavorite != isFavorite else {
            return
        }

        allItems[index].isFavorite = isFavorite

        if let filteredIndex = filteredItemIndexByID[channelID] {
            filteredItems[filteredIndex].isFavorite = isFavorite
            if filteredIndex < displayedItems.count && displayedItems[filteredIndex].id == channelID {
                displayedItems[filteredIndex].isFavorite = isFavorite
            }
        }
    }

    func loadMoreIfNeeded(currentItemID: String) {
        guard !displayedItems.isEmpty, displayedItems.count < filteredItems.count else { return }
        let thresholdIndex = max(displayedItems.count - Self.prefetchThreshold, 0)
        guard displayedItems[thresholdIndex...].contains(where: { $0.id == currentItemID }) else {
            return
        }
        let previousCount = displayedItems.count
        displayLimit = min(displayLimit + pageSize, filteredItems.count)
        if displayLimit > previousCount {
            displayedItems.append(contentsOf: filteredItems[previousCount..<displayLimit])
        }
    }

    nonisolated static func foldForSearch(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.utf8.allSatisfy({ $0 < 128 }) {
            return trimmed.lowercased()
        }
        return trimmed
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .lowercased()
    }

    private func rebuildAllItemIndex() {
        var indexMap: [String: Int] = [:]
        indexMap.reserveCapacity(allItems.count)
        for (index, item) in allItems.enumerated() {
            indexMap[item.id] = index
        }
        allItemIndexByID = indexMap
    }

    private func rebuildIndexesAndFilter() {
        if let selectedServerID, !orderedServerIDs.contains(selectedServerID) {
            self.selectedServerID = nil
        }

        let activeServerID = self.selectedServerID
        let activeCategoryKey: String? = if case .category(let key) = scope {
            key
        } else {
            nil
        }

        var totalAllServers = 0
        var countsByServerID: [UUID: Int] = [:]
        countsByServerID.reserveCapacity(orderedServerIDs.count)

        var visible = 0
        var countsByCategoryKey: [String: Int] = [:]
        countsByCategoryKey.reserveCapacity(rawCategories.count)

        var matches: [ChannelBrowserItem] = []
        matches.reserveCapacity(activeServerID == nil && activeCategoryKey == nil && foldedSearchQuery.isEmpty ? allItems.count : 128)

        for item in allItems {
            if !showAdultContent && item.isAdult {
                continue
            }
            totalAllServers += 1
            countsByServerID[item.serverID, default: 0] += 1

            if let activeServerID, item.serverID != activeServerID {
                continue
            }
            visible += 1
            countsByCategoryKey[item.categoryKey, default: 0] += 1

            if let activeCategoryKey, item.categoryKey != activeCategoryKey {
                continue
            }
            if !foldedSearchQuery.isEmpty && !item.searchableText.contains(foldedSearchQuery) {
                continue
            }
            matches.append(item)
        }

        serverOptions = orderedServerIDs.map { serverID in
            ChannelServerOption(
                id: serverID,
                name: serverNamesByID[serverID] ?? "Xtream Server",
                colorToken: serverColorTokensByID[serverID] ?? .blue,
                count: countsByServerID[serverID, default: 0]
            )
        }

        let eligibleCategories = rawCategories.filter { category in
            (activeServerID == nil || category.serverID == activeServerID) &&
            (showAdultContent || !category.isAdult) &&
            (countsByCategoryKey[category.id] ?? 0) > 0
        }
        let duplicateNames = Set(
            Dictionary(grouping: eligibleCategories, by: \.name)
                .filter { $0.value.count > 1 }
                .keys
        )
        let shouldDisambiguateServer = activeServerID == nil && serverCount > 1

        categoryOptions = eligibleCategories.map { category in
            let displayName: String
            if shouldDisambiguateServer,
               duplicateNames.contains(category.name),
               let serverName = serverNamesByID[category.serverID] {
                displayName = "\(category.name) (\(serverName))"
            } else {
                displayName = category.name
            }
            return ChannelCategoryOption(
                id: category.id,
                displayName: displayName,
                count: countsByCategoryKey[category.id] ?? 0
            )
        }

        var scopeWasReset = false
        if case .category(let key) = scope,
           !categoryOptions.contains(where: { $0.id == key }) {
            scope = .all
            scopeWasReset = true
        }

        totalAllServersCount = totalAllServers
        visibleCount = visible
        updateCurrentServerLabel()
        updateCurrentFilterLabel()

        if scopeWasReset {
            rebuildFilteredItems()
        } else {
            applyFilteredMatches(matches)
        }
    }

    private func updateCurrentServerLabel() {
        if let selected = selectedServerOption {
            currentServerLabel = selected.name
        } else {
            currentServerLabel = "All Servers (\(serverOptions.count))"
        }
    }

    private func updateCurrentFilterLabel() {
        switch scope {
        case .all:
            currentFilterLabel = "All Channels (\(visibleCount))"
        case .category(let key):
            if let option = categoryOptions.first(where: { $0.id == key }) {
                currentFilterLabel = "\(option.displayName) (\(option.count))"
            } else {
                currentFilterLabel = "All Channels (\(visibleCount))"
            }
        }
    }

    private func rebuildFilteredItems() {
        var matches: [ChannelBrowserItem] = []
        let isUnfiltered = selectedServerID == nil && scope == .all && foldedSearchQuery.isEmpty
        matches.reserveCapacity(isUnfiltered ? visibleCount : 128)

        for item in allItems {
            if !showAdultContent && item.isAdult {
                continue
            }
            if let selectedServerID, item.serverID != selectedServerID {
                continue
            }
            switch scope {
            case .all:
                break
            case .category(let key):
                if item.categoryKey != key {
                    continue
                }
            }
            if !foldedSearchQuery.isEmpty && !item.searchableText.contains(foldedSearchQuery) {
                continue
            }
            matches.append(item)
        }

        applyFilteredMatches(matches)
    }

    private func applyFilteredMatches(_ matches: [ChannelBrowserItem]) {
        filteredItems = matches
        var indexMap: [String: Int] = [:]
        indexMap.reserveCapacity(matches.count)
        for (index, item) in matches.enumerated() {
            indexMap[item.id] = index
        }
        filteredItemIndexByID = indexMap
        displayLimit = min(max(displayLimit, pageSize), matches.count)
        displayedItems = Array(matches.prefix(displayLimit))
    }
}
