import Testing
@testable import WhatsOnLive

@Suite("TabSwipeNavigation")
struct TabSwipeNavigationTests {
    @Test("Ordered iOS tabs follow the main tab bar left to right")
    func orderedTabsSequence() {
        #expect(AppTab.iOSOrderedTabs == [.live, .schedule, .favorites, .channels, .settings])
    }

    @Test("Adjacent tab resolution respects boundaries and offsets")
    func adjacentTabs() {
        #expect(AppTab.live.adjacentTab(offset: -1) == nil)
        #expect(AppTab.live.adjacentTab(offset: 1) == .schedule)
        #expect(AppTab.schedule.adjacentTab(offset: -1) == .live)
        #expect(AppTab.schedule.adjacentTab(offset: 1) == .favorites)
        #expect(AppTab.favorites.adjacentTab(offset: -1) == .schedule)
        #expect(AppTab.favorites.adjacentTab(offset: 1) == .channels)
        #expect(AppTab.channels.adjacentTab(offset: -1) == .favorites)
        #expect(AppTab.channels.adjacentTab(offset: 1) == .settings)
        #expect(AppTab.settings.adjacentTab(offset: -1) == .channels)
        #expect(AppTab.settings.adjacentTab(offset: 1) == nil)
        #expect(AppTab.live.adjacentTab(offset: 0) == nil)
        #expect(AppTab.search.adjacentTab(offset: 1) == nil)
        #expect(AppTab.search.adjacentTab(offset: -1) == nil)
    }

    @Test("Tab page indices match iOSOrderedTabs order and omit tvOS search")
    func pageIndices() {
        #expect(AppTab.live.pageIndex == 0)
        #expect(AppTab.schedule.pageIndex == 1)
        #expect(AppTab.favorites.pageIndex == 2)
        #expect(AppTab.channels.pageIndex == 3)
        #expect(AppTab.settings.pageIndex == 4)
        #expect(AppTab.search.pageIndex == nil)
    }

    @Test("Tab titles and system images are non-empty and unique")
    func tabMetadata() {
        let titles = AppTab.iOSOrderedTabs.map(\.title)
        let symbols = AppTab.iOSOrderedTabs.map(\.systemImage)

        #expect(titles == ["Live", "Schedule", "Favorites", "Channels", "Settings"])
        #expect(Set(symbols).count == AppTab.iOSOrderedTabs.count)
        #expect(symbols.allSatisfy { !$0.isEmpty })
        #expect(AppTab.search.title == "Search")
        #expect(AppTab.search.systemImage == "magnifyingglass")
    }
}
