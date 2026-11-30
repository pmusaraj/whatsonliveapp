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
        #expect(viewModel.favoritesCount == 1)
        #expect(viewModel.categoryOptions.map(\.id) == [sportsKey])
        #expect(viewModel.displayedItems.count == 2)
        #expect(viewModel.currentFilterLabel == "All Channels (2)")

        viewModel.updateShowAdultContent(true)
        #expect(viewModel.visibleCount == 3)
        #expect(viewModel.favoritesCount == 2)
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

        viewModel.updateScope(.favorites)
        viewModel.updateScope(.all)
        #expect(viewModel.displayedItems.count == 50)
    }

    @Test("Updates favorite flags and favorites filter in place")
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
        #expect(viewModel.favoritesCount == 1)
        #expect(viewModel.displayedItems[0].isFavorite)

        // Duplicate notification with the same state is a clean no-op
        viewModel.applyFavorite(channelID: items[0].id, isFavorite: true)
        #expect(viewModel.favoritesCount == 1)

        viewModel.updateScope(.favorites)
        #expect(viewModel.displayedItems.map(\.id) == [items[0].id])
        #expect(viewModel.currentFilterLabel == "Favorites (1)")

        viewModel.applyFavorite(channelID: items[0].id, isFavorite: false)
        #expect(viewModel.favoritesCount == 0)
        #expect(viewModel.displayedItems.isEmpty)
        #expect(viewModel.currentFilterLabel == "Favorites (0)")
    }
}
