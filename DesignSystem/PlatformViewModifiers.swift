import SwiftUI

extension View {
    @ViewBuilder
    func platformGroupedListStyle() -> some View {
        #if os(tvOS)
        listStyle(.grouped)
        #else
        listStyle(.insetGrouped)
        #endif
    }

    @ViewBuilder
    func platformHideScrollBackground() -> some View {
        #if os(tvOS)
        self
        #else
        scrollContentBackground(.hidden)
        #endif
    }

    @ViewBuilder
    func platformCompactListTopMargin() -> some View {
        #if os(tvOS)
        self
        #else
        contentMargins(.top, Theme.listTopContentMargin, for: .scrollContent)
        #endif
    }

    func platformTabBarBottomClearance() -> some View {
        modifier(TabBarBottomClearanceModifier())
    }

    @ViewBuilder
    func platformVisibleScrollBackground() -> some View {
        #if os(tvOS)
        self
        #else
        scrollContentBackground(.visible)
        #endif
    }

    @ViewBuilder
    func platformInlineNavigationTitle() -> some View {
        #if os(tvOS)
        self
        #else
        navigationBarTitleDisplayMode(.inline)
        #endif
    }

    @ViewBuilder
    func platformVisibleNavigationBar() -> some View {
        #if os(tvOS)
        self
        #else
        toolbar(.visible, for: .navigationBar)
        #endif
    }

    @ViewBuilder
    func platformStatusBarHidden() -> some View {
        #if os(tvOS)
        self
        #else
        statusBarHidden()
        #endif
    }

    @ViewBuilder
    func platformSmallControlSize() -> some View {
        #if os(tvOS)
        self
        #else
        controlSize(.small)
        #endif
    }

    @ViewBuilder
    func platformPagePresentationSizing() -> some View {
        #if os(tvOS)
        self
        #else
        presentationSizing(.page)
        #endif
    }

    @ViewBuilder
    func platformMediumSheetDetent() -> some View {
        #if os(tvOS)
        self
        #else
        presentationDetents([.medium])
        #endif
    }

    @ViewBuilder
    func platformMediumAndLargeSheetDetents() -> some View {
        #if os(tvOS)
        self
        #else
        presentationDetents([.medium, .large])
        #endif
    }

    @ViewBuilder
    func platformRefreshable(_ action: @escaping @MainActor () async -> Void) -> some View {
        #if os(tvOS)
        self
        #else
        refreshable {
            await action()
        }
        #endif
    }
}
