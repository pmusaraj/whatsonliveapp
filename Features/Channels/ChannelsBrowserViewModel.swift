import Foundation
import Observation
import SwiftData

@Observable
@MainActor
final class ChannelsBrowserViewModel {
    static let defaultPageSize = 200
    private static let prefetchThreshold = 30

    private var allItems: [ChannelBrowserItem] = []
    private var rawCategories: [(id: String, serverID: UUID, name: String, isAdult: Bool)] = []
    private var orderedServerIDs: [UUID] = []
    private var serverNamesByID: [UUID: String] = [:]
    private var serverColorTokensByID: [UUID: ServerColorToken] = [:]
    private var serverCount = 0
    private var loadedRevision: Int?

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
        allItems.first { $0.id == channelID }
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

    func loadIfNeeded(from modelContext: ModelContext, catalogRevision: Int, showAdultContent: Bool) {
        if loadedRevision == catalogRevision {
            updateShowAdultContent(showAdultContent)
            return
        }

        let servers = (try? modelContext.fetch(FetchDescriptor<XtreamServer>(sortBy: [SortDescriptor(\.createdAt)]))) ?? []
        let categories = (try? modelContext.fetch(FetchDescriptor<LiveCategory>(sortBy: [SortDescriptor(\.name)]))) ?? []
        let channels = (try? modelContext.fetch(FetchDescriptor<LiveChannel>(sortBy: [SortDescriptor(\.name)]))) ?? []

        let serverSummaryByID = Dictionary(
            uniqueKeysWithValues: servers.map { ($0.id, (name: $0.name, colorToken: $0.colorToken)) }
        )
        orderedServerIDs = servers.map(\.id)
        serverNamesByID = serverSummaryByID.mapValues(\.name)
        serverColorTokensByID = serverSummaryByID.mapValues(\.colorToken)
        serverCount = servers.count

        let adultCategoryIDs = Set(
            categories
                .filter { SportsCategoryDetector.isAdultCategory($0.name) }
                .map(\.id)
        )

        rawCategories = categories.map { category in
            (
                id: category.id,
                serverID: category.serverID,
                name: category.name,
                isAdult: adultCategoryIDs.contains(category.id)
            )
        }

        allItems = channels.map { channel in
            let categoryKey = "\(channel.serverID.uuidString):\(channel.categoryID)"
            let serverInfo = serverSummaryByID[channel.serverID]
            let isAdult = adultCategoryIDs.contains(categoryKey) || SportsCategoryDetector.isAdultCategory(channel.name)
            return ChannelBrowserItem(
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
                searchableText: Self.foldForSearch("\(channel.name) \(channel.categoryName) \(channel.epgChannelID)")
            )
        }

        loadedRevision = catalogRevision
        self.showAdultContent = showAdultContent
        displayLimit = pageSize
        rebuildIndexesAndFilter()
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
        rawCategories = categories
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
        guard let index = allItems.firstIndex(where: { $0.id == channelID }),
              allItems[index].isFavorite != isFavorite else {
            return
        }

        allItems[index].isFavorite = isFavorite

        if let filteredIndex = filteredItems.firstIndex(where: { $0.id == channelID }) {
            filteredItems[filteredIndex].isFavorite = isFavorite
        }
        if let displayedIndex = displayedItems.firstIndex(where: { $0.id == channelID }) {
            displayedItems[displayedIndex].isFavorite = isFavorite
        }
    }

    func loadMoreIfNeeded(currentItemID: String) {
        guard !displayedItems.isEmpty, displayedItems.count < filteredItems.count else { return }
        let thresholdIndex = max(displayedItems.count - Self.prefetchThreshold, 0)
        guard displayedItems[thresholdIndex...].contains(where: { $0.id == currentItemID }) else {
            return
        }
        displayLimit = min(displayLimit + pageSize, filteredItems.count)
        displayedItems = Array(filteredItems.prefix(displayLimit))
    }

    static func foldForSearch(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .lowercased()
    }

    private func rebuildIndexesAndFilter() {
        var totalAllServers = 0
        var countsByServerID: [UUID: Int] = [:]
        countsByServerID.reserveCapacity(orderedServerIDs.count)

        for item in allItems {
            if !showAdultContent && item.isAdult {
                continue
            }
            totalAllServers += 1
            countsByServerID[item.serverID, default: 0] += 1
        }

        serverOptions = orderedServerIDs.map { serverID in
            ChannelServerOption(
                id: serverID,
                name: serverNamesByID[serverID] ?? "Xtream Server",
                colorToken: serverColorTokensByID[serverID] ?? .blue,
                count: countsByServerID[serverID, default: 0]
            )
        }

        if let selectedServerID, !orderedServerIDs.contains(selectedServerID) {
            self.selectedServerID = nil
        }

        var visible = 0
        var countsByCategoryKey: [String: Int] = [:]
        countsByCategoryKey.reserveCapacity(rawCategories.count)

        for item in allItems {
            if !showAdultContent && item.isAdult {
                continue
            }
            if let activeServerID = self.selectedServerID, item.serverID != activeServerID {
                continue
            }
            visible += 1
            countsByCategoryKey[item.categoryKey, default: 0] += 1
        }

        let activeServerID = self.selectedServerID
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

        if case .category(let key) = scope,
           !categoryOptions.contains(where: { $0.id == key }) {
            scope = .all
        }

        totalAllServersCount = totalAllServers
        visibleCount = visible
        updateCurrentServerLabel()
        updateCurrentFilterLabel()
        rebuildFilteredItems()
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

        filteredItems = matches
        displayLimit = min(max(displayLimit, pageSize), matches.count)
        displayedItems = Array(matches.prefix(displayLimit))
    }
}
