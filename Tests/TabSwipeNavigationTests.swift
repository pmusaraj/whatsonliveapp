import SwiftUI
import Testing
import UIKit
@testable import WhatsOnLive

@Suite("TabSwipeNavigation")
struct TabSwipeNavigationTests {
    @Test("Ordered iOS tabs follow the main tab bar left to right")
    func orderedTabsSequence() {
        #expect(AppTab.iOSOrderedTabs == [.live, .recent, .favorites, .channels, .settings])
    }

    @Test("Adjacent tab resolution respects boundaries and offsets")
    func adjacentTabs() {
        #expect(AppTab.live.adjacentTab(offset: -1) == nil)
        #expect(AppTab.live.adjacentTab(offset: 1) == .recent)
        #expect(AppTab.recent.adjacentTab(offset: -1) == .live)
        #expect(AppTab.recent.adjacentTab(offset: 1) == .favorites)
        #expect(AppTab.favorites.adjacentTab(offset: -1) == .recent)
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
        #expect(AppTab.recent.pageIndex == 1)
        #expect(AppTab.favorites.pageIndex == 2)
        #expect(AppTab.channels.pageIndex == 3)
        #expect(AppTab.settings.pageIndex == 4)
        #expect(AppTab.search.pageIndex == nil)
    }

    @Test("Tab titles and system images are non-empty and unique")
    func tabMetadata() {
        let titles = AppTab.iOSOrderedTabs.map(\.title)
        let symbols = AppTab.iOSOrderedTabs.map(\.systemImage)

        #expect(titles == ["Live", "Recent", "Favorites", "Channels", "Settings"])
        #expect(AppTab.recent.systemImage == "clock")
        #expect(Set(symbols).count == AppTab.iOSOrderedTabs.count)
        #expect(symbols.allSatisfy { !$0.isEmpty })
        #expect(AppTab.search.title == "Search")
        #expect(AppTab.search.systemImage == "magnifyingglass")
    }

    @Test("Compact tab bar bottom clearance accounts for safe area, bar height, bottom padding, and breathing room")
    func compactBottomClearanceCalculation() {
        #expect(FloatingLiquidGlassTabBar.compactBottomClearance(safeAreaBottom: 34) == 120)
        #expect(FloatingLiquidGlassTabBar.compactBottomClearance(safeAreaBottom: 21) == 107)
        #expect(FloatingLiquidGlassTabBar.compactBottomClearance(safeAreaBottom: 0) == 86)

        for safeAreaBottom in [CGFloat(0), 21, 34] {
            let occupiedHeight = safeAreaBottom
                + FloatingLiquidGlassTabBar.compactBarHeight
                + FloatingLiquidGlassTabBar.compactBottomPadding
            #expect(FloatingLiquidGlassTabBar.compactBottomClearance(safeAreaBottom: safeAreaBottom) > occupiedHeight)
        }
    }

    @Test("Grouped List applies compact top margin and bottom tab bar clearance without clobbering either edge")
    @MainActor
    func listAppliesBottomTabBarClearanceAndPreservesTopMargin() async throws {
        let clearance: CGFloat = 120
        let scrollView = try await hostedScrollView {
            List(0..<40, id: \.self) { index in
                Text("Row \(index)")
            }
            .platformGroupedListStyle()
            .platformHideScrollBackground()
            .platformCompactListTopMargin()
            .platformTabBarBottomClearance()
            .environment(\.tabBarBottomClearance, clearance)
        }

        let firstFrame = try #require(firstCellFrame(in: scrollView))
        let lastFrame = try #require(lastCellFrame(in: scrollView))
        let effectiveBottomClearance = (scrollView.contentSize.height - lastFrame.maxY) + scrollView.adjustedContentInset.bottom
        let effectiveTopMargin = firstFrame.minY + scrollView.adjustedContentInset.top

        #expect(effectiveBottomClearance >= clearance)
        #expect(scrollView.verticalScrollIndicatorInsets.bottom >= clearance)
        #expect(effectiveTopMargin <= Theme.listTopContentMargin + 1)
    }

    @Test("ScrollView applies bottom tab bar clearance")
    @MainActor
    func scrollViewAppliesBottomTabBarClearance() async throws {
        let clearance: CGFloat = 120
        let scrollView = try await hostedScrollView {
            ScrollView {
                LazyVStack {
                    ForEach(0..<40, id: \.self) { index in
                        Text("Item \(index)")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                }
            }
            .platformTabBarBottomClearance()
            .environment(\.tabBarBottomClearance, clearance)
        }

        #expect(scrollView.adjustedContentInset.bottom >= clearance)
    }

    @Test("Zero tab bar clearance leaves List and ScrollView without compact bottom bar margin")
    @MainActor
    func zeroClearanceOmitsCompactBottomPadding() async throws {
        let listScrollView = try await hostedScrollView {
            List(0..<40, id: \.self) { index in
                Text("Row \(index)")
            }
            .platformGroupedListStyle()
            .platformHideScrollBackground()
            .platformCompactListTopMargin()
            .platformTabBarBottomClearance()
            .environment(\.tabBarBottomClearance, 0)
        }
        let listLastFrame = try #require(lastCellFrame(in: listScrollView))
        let listBottomClearance = (listScrollView.contentSize.height - listLastFrame.maxY) + listScrollView.adjustedContentInset.bottom
        #expect(listBottomClearance < 120)
        #expect(listScrollView.verticalScrollIndicatorInsets.bottom < 120)

        let plainScrollView = try await hostedScrollView {
            ScrollView {
                LazyVStack {
                    ForEach(0..<40, id: \.self) { index in
                        Text("Item \(index)")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                }
            }
            .platformTabBarBottomClearance()
            .environment(\.tabBarBottomClearance, 0)
        }
        #expect(plainScrollView.adjustedContentInset.bottom < 120)
    }

    @MainActor
    private func hostedScrollView<Content: View>(
        @ViewBuilder content: () -> Content
    ) async throws -> UIScrollView {
        let scene = try #require(
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        )
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        let host = UIHostingController(rootView: content().ignoresSafeArea())
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }

        host.view.frame = window.bounds
        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()

        for _ in 0..<20 {
            try? await Task.sleep(for: .milliseconds(25))
            host.view.layoutIfNeeded()
            if let scrollView = firstScrollView(in: host.view), scrollView.frame.height > 0 {
                return scrollView
            }
        }

        return try #require(firstScrollView(in: host.view))
    }

    @MainActor
    private func firstCellFrame(in scrollView: UIScrollView) -> CGRect? {
        guard let collectionView = scrollView as? UICollectionView,
              collectionView.numberOfSections > 0,
              collectionView.numberOfItems(inSection: 0) > 0 else {
            return nil
        }
        return collectionView.layoutAttributesForItem(at: IndexPath(item: 0, section: 0))?.frame
    }

    @MainActor
    private func lastCellFrame(in scrollView: UIScrollView) -> CGRect? {
        guard let collectionView = scrollView as? UICollectionView else { return nil }
        let sections = collectionView.numberOfSections
        guard sections > 0 else { return nil }
        let lastSection = sections - 1
        let items = collectionView.numberOfItems(inSection: lastSection)
        guard items > 0 else { return nil }
        return collectionView.layoutAttributesForItem(at: IndexPath(item: items - 1, section: lastSection))?.frame
    }

    @MainActor
    private func firstScrollView(in view: UIView) -> UIScrollView? {
        if let scrollView = view as? UIScrollView {
            return scrollView
        }
        for subview in view.subviews {
            if let found = firstScrollView(in: subview) {
                return found
            }
        }
        return nil
    }
}
