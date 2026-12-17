import Foundation
import SwiftData
import Testing
@testable import WhatsOnLive

@Suite("ChannelsBrowserViewModel")
@MainActor
struct ChannelsBrowserViewModelTests {
    private func makeItem(
        serverID: UUID,
        serverName: String = "Main IPTV",
        index: Int,
        categoryID: String,
        categoryName: String,
        epgID: String = "",
        isAdult: Bool = false,
        isFavorite: Bool = false
    ) -> ChannelBrowserItem {
        let name = String(format: "Channel %04d", index)
        return ChannelBrowserItem(
            id: "\(serverID.uuidString):\(index)",
            serverID: serverID,
            serverName: serverName,
            serverColorToken: .blue,
            name: name,
            categoryID: categoryID,
            categoryKey: "\(serverID.uuidString):\(categoryID)",
            categoryName: categoryName,
            epgChannelID: epgID,
            iconURL: "",
            region: .us,
            resolutionLabel: "FHD",
            fpsLabel: "60fps",
            isAdult: isAdult,
            isFavorite: isFavorite,
            searchableText: ChannelsBrowserViewModel.foldForSearch("\(name) \(categoryName) \(epgID)")
        )
    }

    @Test("Filters adult content by default, computes dropdown counts, and resets hidden active categories")
    func filtersAdultContentAndComputesCounts() {
        let serverID = UUID()
        let sportsKey = "\(serverID.uuidString):1"
        let adultKey = "\(serverID.uuidString):2"
        let items = [
            makeItem(serverID: serverID, index: 1, categoryID: "1", categoryName: "US Sports", isFavorite: true),
            makeItem(serverID: serverID, index: 2, categoryID: "1", categoryName: "US Sports"),
            makeItem(serverID: serverID, index: 3, categoryID: "2", categoryName: "XXX Adult", isAdult: true, isFavorite: true)
        ]
        let categories: [(id: String, serverID: UUID, name: String, isAdult: Bool)] = [
            (id: sportsKey, serverID: serverID, name: "US Sports", isAdult: false),
            (id: adultKey, serverID: serverID, name: "XXX Adult", isAdult: true)
        ]

        let viewModel = ChannelsBrowserViewModel(pageSize: 50)
        viewModel.configure(
            items: items,
            categories: categories,
            serverNamesByID: [serverID: "Main IPTV"],
            showAdultContent: false
        )

        #expect(viewModel.visibleCount == 2)
        #expect(viewModel.categoryOptions.map(\.id) == [sportsKey])
        #expect(viewModel.displayedItems.count == 2)
        #expect(viewModel.currentFilterLabel == "All Channels (2)")

        viewModel.updateShowAdultContent(true)
        #expect(viewModel.visibleCount == 3)
        #expect(viewModel.categoryOptions.map(\.id) == [sportsKey, adultKey])

        viewModel.updateScope(.category(adultKey))
        #expect(viewModel.displayedItems.count == 1)
        #expect(viewModel.currentFilterLabel == "XXX Adult (1)")

        viewModel.updateShowAdultContent(false)
        #expect(viewModel.scope == .all)
        #expect(viewModel.visibleCount == 2)
        #expect(viewModel.categoryOptions.map(\.id) == [sportsKey])
    }

    @Test("Supports folded search across channel names, categories, and EPG IDs")
    func searchesAcrossAllPrecomputedFields() {
        let serverID = UUID()
        let sportsKey = "\(serverID.uuidString):1"
        let items = [
            makeItem(serverID: serverID, index: 1, categoryID: "1", categoryName: "España Deportes", epgID: "movistar.es"),
            makeItem(serverID: serverID, index: 2, categoryID: "1", categoryName: "UK Sports", epgID: "sky.uk")
        ]
        let viewModel = ChannelsBrowserViewModel(pageSize: 50)
        viewModel.configure(
            items: items,
            categories: [(id: sportsKey, serverID: serverID, name: "Sports", isAdult: false)],
            serverNamesByID: [serverID: "Main IPTV"],
            showAdultContent: false
        )

        viewModel.updateSearchQuery("espana")
        #expect(viewModel.displayedItems.map(\.id) == [items[0].id])

        viewModel.updateSearchQuery("SKY.UK")
        #expect(viewModel.displayedItems.map(\.id) == [items[1].id])

        viewModel.updateSearchQuery("")
        #expect(viewModel.displayedItems.count == 2)
    }

    @Test("Pages progressively in batches and resets page limit when changing filter or search")
    func pagesProgressivelyWithoutDroppingMatches() {
        let serverID = UUID()
        let sportsKey = "\(serverID.uuidString):1"
        let items = (1...130).map { index in
            makeItem(serverID: serverID, index: index, categoryID: "1", categoryName: "Sports")
        }

        let viewModel = ChannelsBrowserViewModel(pageSize: 50)
        viewModel.configure(
            items: items,
            categories: [(id: sportsKey, serverID: serverID, name: "Sports", isAdult: false)],
            serverNamesByID: [serverID: "Main IPTV"],
            showAdultContent: false
        )

        #expect(viewModel.filteredItems.count == 130)
        #expect(viewModel.displayedItems.count == 50)

        viewModel.loadMoreIfNeeded(currentItemID: items[0].id)
        #expect(viewModel.displayedItems.count == 50)

        viewModel.loadMoreIfNeeded(currentItemID: items[49].id)
        #expect(viewModel.displayedItems.count == 100)

        viewModel.loadMoreIfNeeded(currentItemID: items[99].id)
        #expect(viewModel.displayedItems.count == 130)

        viewModel.updateScope(.category(sportsKey))
        viewModel.updateScope(.all)
        #expect(viewModel.displayedItems.count == 50)
    }

    @Test("Updates favorite flags in place")
    func updatesFavoritesInPlace() {
        let serverID = UUID()
        let sportsKey = "\(serverID.uuidString):1"
        let items = [
            makeItem(serverID: serverID, index: 1, categoryID: "1", categoryName: "Sports"),
            makeItem(serverID: serverID, index: 2, categoryID: "1", categoryName: "Sports")
        ]

        let viewModel = ChannelsBrowserViewModel(pageSize: 50)
        viewModel.configure(
            items: items,
            categories: [(id: sportsKey, serverID: serverID, name: "Sports", isAdult: false)],
            serverNamesByID: [serverID: "Main IPTV"],
            showAdultContent: false
        )

        viewModel.applyFavorite(channelID: items[0].id, isFavorite: true)
        #expect(viewModel.displayedItems[0].isFavorite)

        // Duplicate notification with the same state is a clean no-op
        viewModel.applyFavorite(channelID: items[0].id, isFavorite: true)
        #expect(viewModel.displayedItems[0].isFavorite)

        viewModel.applyFavorite(channelID: items[0].id, isFavorite: false)
        #expect(!viewModel.displayedItems[0].isFavorite)
    }

    @Test("Hides server filter for single server and isolates server counts and categories for multiple servers")
    func filtersByServerAndScopesCategories() {
        let serverA = UUID()
        let serverB = UUID()
        let sportsAKey = "\(serverA.uuidString):1"
        let newsAKey = "\(serverA.uuidString):2"
        let sportsBKey = "\(serverB.uuidString):1"

        let items = [
            makeItem(serverID: serverA, serverName: "Alpha TV", index: 1, categoryID: "1", categoryName: "Sports", isFavorite: true),
            makeItem(serverID: serverA, serverName: "Alpha TV", index: 2, categoryID: "2", categoryName: "News"),
            makeItem(serverID: serverB, serverName: "Beta IPTV", index: 3, categoryID: "1", categoryName: "Sports", isFavorite: true),
            makeItem(serverID: serverB, serverName: "Beta IPTV", index: 4, categoryID: "1", categoryName: "Sports")
        ]
        let categories: [(id: String, serverID: UUID, name: String, isAdult: Bool)] = [
            (id: sportsAKey, serverID: serverA, name: "Sports", isAdult: false),
            (id: newsAKey, serverID: serverA, name: "News", isAdult: false),
            (id: sportsBKey, serverID: serverB, name: "Sports", isAdult: false)
        ]

        // Single server omits multi-server UI
        let singleViewModel = ChannelsBrowserViewModel(pageSize: 50)
        singleViewModel.configure(
            items: Array(items.prefix(2)),
            categories: Array(categories.prefix(2)),
            serverNamesByID: [serverA: "Alpha TV"],
            serverColorTokensByID: [serverA: .blue],
            serverOrder: [serverA],
            showAdultContent: false
        )
        #expect(singleViewModel.hasMultipleServers == false)
        #expect(singleViewModel.serverOptions.count == 1)
        #expect(singleViewModel.totalAllServersCount == 2)
        #expect(singleViewModel.playbackContextTitle == "All Channels (2)")

        // Multi-server disambiguates duplicate categories under All Servers
        let multiViewModel = ChannelsBrowserViewModel(pageSize: 50)
        multiViewModel.configure(
            items: items,
            categories: categories,
            serverNamesByID: [serverA: "Alpha TV", serverB: "Beta IPTV"],
            serverColorTokensByID: [serverA: .blue, serverB: .green],
            serverOrder: [serverA, serverB],
            showAdultContent: false
        )
        #expect(multiViewModel.hasMultipleServers)
        #expect(multiViewModel.totalAllServersCount == 4)
        #expect(multiViewModel.serverOptions.map(\.name) == ["Alpha TV", "Beta IPTV"])
        #expect(multiViewModel.serverOptions.map(\.count) == [2, 2])
        #expect(multiViewModel.categoryOptions.map(\.displayName) == ["Sports (Alpha TV)", "News", "Sports (Beta IPTV)"])
        #expect(multiViewModel.currentServerLabel == "All Servers (2)")
        #expect(multiViewModel.playbackContextTitle == "All Channels (4)")

        // Selecting server A category then narrowing to server A keeps category and strips suffix
        multiViewModel.updateScope(.category(sportsAKey))
        multiViewModel.updateServer(serverA)
        #expect(multiViewModel.visibleCount == 2)
        #expect(multiViewModel.scope == .category(sportsAKey))
        #expect(multiViewModel.categoryOptions.map(\.displayName) == ["Sports", "News"])
        #expect(multiViewModel.displayedItems.map(\.id) == [items[0].id])
        #expect(multiViewModel.currentServerLabel == "Alpha TV")
        #expect(multiViewModel.playbackContextTitle == "Alpha TV · Sports (1)")

        // Switching from server A's category to server B resets invalid category scope to .all
        multiViewModel.updateServer(serverB)
        #expect(multiViewModel.scope == .all)
        #expect(multiViewModel.visibleCount == 2)
        #expect(multiViewModel.categoryOptions.map(\.displayName) == ["Sports"])
        #expect(multiViewModel.displayedItems.map(\.id) == [items[2].id, items[3].id])
        #expect(multiViewModel.playbackContextTitle == "Beta IPTV (2)")

        // Switching back to All Servers restores combined list and disambiguates category names
        multiViewModel.updateServer(nil)
        #expect(multiViewModel.scope == .all)
        #expect(multiViewModel.visibleCount == 4)
        #expect(multiViewModel.categoryOptions.map(\.displayName) == ["Sports (Alpha TV)", "News", "Sports (Beta IPTV)"])
        #expect(multiViewModel.playbackContextTitle == "All Channels (4)")
    }

    @Test("Looks up items by ID and updates favorites across paged slices")
    func lookupAndFavoriteUpdateAcrossPages() {
        let serverID = UUID()
        let sportsKey = "\(serverID.uuidString):1"
        let items = (1...120).map { index in
            makeItem(serverID: serverID, index: index, categoryID: "1", categoryName: "Sports")
        }

        let viewModel = ChannelsBrowserViewModel(pageSize: 50)
        viewModel.configure(
            items: items,
            categories: [(id: sportsKey, serverID: serverID, name: "Sports", isAdult: false)],
            serverNamesByID: [serverID: "Main IPTV"],
            showAdultContent: false
        )

        #expect(viewModel.item(for: items[75].id)?.id == items[75].id)
        #expect(viewModel.item(for: "missing:id") == nil)

        // Toggle favorite before page 2 is displayed, then load page 2.
        viewModel.applyFavorite(channelID: items[75].id, isFavorite: true)
        #expect(viewModel.item(for: items[75].id)?.isFavorite == true)

        viewModel.loadMoreIfNeeded(currentItemID: items[49].id)
        #expect(viewModel.displayedItems.count == 100)
        #expect(viewModel.displayedItems[75].isFavorite == true)

        // Toggle favorite while displayed on page 2.
        viewModel.applyFavorite(channelID: items[75].id, isFavorite: false)
        #expect(viewModel.displayedItems[75].isFavorite == false)
        #expect(viewModel.filteredItems[75].isFavorite == false)
        #expect(viewModel.item(for: items[75].id)?.isFavorite == false)
    }

    @Test("Slices fixed-size playback window centered around active channel ID")
    func slicesWindowAroundActiveChannel() {
        let serverID = UUID()
        let sportsKey = "\(serverID.uuidString):1"
        let items = (0..<150).map { index in
            makeItem(serverID: serverID, index: index, categoryID: "1", categoryName: "Sports")
        }

        let viewModel = ChannelsBrowserViewModel(pageSize: 50)
        viewModel.configure(
            items: items,
            categories: [(id: sportsKey, serverID: serverID, name: "Sports", isAdult: false)],
            serverNamesByID: [serverID: "Main IPTV"],
            showAdultContent: false
        )

        let headWindow = viewModel.windowChannelIDs(around: items[5].id, maxWindow: 80)
        #expect(headWindow.count == 80)
        #expect(headWindow.first == items[0].id)
        #expect(headWindow.last == items[79].id)

        let middleWindow = viewModel.windowChannelIDs(around: items[75].id, maxWindow: 80)
        #expect(middleWindow.count == 80)
        #expect(middleWindow.first == items[35].id)
        #expect(middleWindow.last == items[114].id)
        #expect(middleWindow.contains(items[75].id))

        let tailWindow = viewModel.windowChannelIDs(around: items[145].id, maxWindow: 80)
        #expect(tailWindow.count == 80)
        #expect(tailWindow.first == items[70].id)
        #expect(tailWindow.last == items[149].id)

        let missingWindow = viewModel.windowChannelIDs(around: "missing:999", maxWindow: 80)
        #expect(missingWindow.count == 80)
        #expect(missingWindow.first == "missing:999")
    }

    @Test("Loads SwiftData catalog on background context with optional search text")
    func loadsCatalogOffMainThreadFromSwiftData() async throws {
        let schema = Schema([
            XtreamServer.self,
            LiveCategory.self,
            LiveChannel.self,
            EPGProgram.self,
            ChannelOverride.self
        ])
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [configuration])
        let context = ModelContext(container)

        let serverA = XtreamServer(name: "Server A", baseURL: "http://a.example.com", username: "u", password: "p", colorToken: .blue)
        let serverB = XtreamServer(name: "Server B", baseURL: "http://b.example.com", username: "u", password: "p", colorToken: .green)
        context.insert(serverA)
        context.insert(serverB)

        context.insert(LiveCategory(serverID: serverA.id, categoryID: "1", name: "Sports", isSportsDetected: true, isEnabled: true))
        context.insert(LiveCategory(serverID: serverB.id, categoryID: "2", name: "XXX Adult", isSportsDetected: false, isEnabled: false))

        let sportsChannel = LiveChannel(
            serverID: serverA.id,
            streamID: 10,
            name: "UK: Sky Sports Main Event",
            normalizedName: "sky sports main event",
            canonicalNetworkID: "sky-sports-main-event",
            region: .uk,
            resolutionTier: .fhd,
            fpsHint: 50,
            isRaw: false,
            isBackup: false,
            isEventChannel: false,
            categoryID: "1",
            categoryName: "Sports",
            epgChannelID: "sky.main.uk",
            iconURL: "",
            isFavorite: false,
            resolvedEPGChannelID: "sky.main.resolved"
        )
        let adultChannel = LiveChannel(
            serverID: serverB.id,
            streamID: 20,
            name: "Adult Channel",
            normalizedName: "adult channel",
            canonicalNetworkID: nil,
            region: .other,
            resolutionTier: .hd,
            fpsHint: nil,
            isRaw: false,
            isBackup: false,
            isEventChannel: false,
            categoryID: "2",
            categoryName: "XXX Adult",
            epgChannelID: "",
            iconURL: "",
            isFavorite: false
        )
        context.insert(sportsChannel)
        context.insert(adultChannel)
        try context.save()

        let searchEnabledVM = ChannelsBrowserViewModel(pageSize: 50)
        await searchEnabledVM.loadIfNeeded(
            from: context,
            catalogRevision: 1,
            epgRevision: 2,
            showAdultContent: false,
            includeSearchText: true
        )
        #expect(!searchEnabledVM.isLoading)
        #expect(searchEnabledVM.displayedItems.count == 1)
        #expect(searchEnabledVM.displayedItems.first?.resolvedEPGChannelID == "sky.main.resolved")
        #expect(searchEnabledVM.displayedItems.first?.searchableText.contains("sky.main.uk") == true)
        #expect(searchEnabledVM.serverOptions.count == 2)
        #expect(searchEnabledVM.categoryOptions.count == 1)

        let noSearchVM = ChannelsBrowserViewModel(pageSize: 50)
        await noSearchVM.loadIfNeeded(
            from: context,
            catalogRevision: 1,
            epgRevision: 2,
            showAdultContent: false,
            includeSearchText: false
        )
        #expect(noSearchVM.displayedItems.count == 1)
        #expect(noSearchVM.displayedItems.first?.searchableText.isEmpty == true)
    }
}
