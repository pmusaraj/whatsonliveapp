import Foundation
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
}
