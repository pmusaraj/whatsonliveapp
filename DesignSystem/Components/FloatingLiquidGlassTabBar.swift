#if !os(tvOS)
import Observation
import SwiftUI

@Observable
@MainActor
final class PagerScrollState {
    var progress: Double

    init(progress: Double = 0) {
        self.progress = progress
    }
}

struct FloatingLiquidGlassTabBar: View {
    static let compactBarHeight: CGFloat = 62
    static let compactBottomPadding: CGFloat = 4
    static let compactContentClearanceGap: CGFloat = 20

    static func compactBottomClearance(safeAreaBottom: CGFloat) -> CGFloat {
        safeAreaBottom + compactBarHeight + compactBottomPadding + compactContentClearanceGap
    }

    let tabs: [AppTab]
    let selectedTab: AppTab
    let scrollState: PagerScrollState
    let isCompact: Bool
    let onSelect: (AppTab) -> Void

    private var clampedProgress: Double {
        min(max(scrollState.progress, 0), Double(max(tabs.count - 1, 0)))
    }

    private var highlightedIndex: Int {
        Int(clampedProgress.rounded())
    }

    var body: some View {
        GlassEffectContainer {
            HStack(spacing: 0) {
                ForEach(Array(tabs.enumerated()), id: \.element) { index, tab in
                    let isHighlighted = index == highlightedIndex
                    Button {
                        onSelect(tab)
                    } label: {
                        tabLabel(for: tab, isHighlighted: isHighlighted)
                    }
                    .buttonStyle(.plain)
                    .contentShape(Capsule())
                    .accessibilityLabel(tab.title)
                    .accessibilityAddTraits(selectedTab == tab ? [.isSelected] : [])
                }
            }
            .background(alignment: .leading) {
                GeometryReader { proxy in
                    if !tabs.isEmpty {
                        let segmentWidth = proxy.size.width / CGFloat(tabs.count)
                        Capsule()
                            .fill(.white.opacity(0.15))
                            .frame(width: segmentWidth, height: proxy.size.height)
                            .offset(x: CGFloat(clampedProgress) * segmentWidth)
                    }
                }
                .allowsHitTesting(false)
            }
            .padding(4)
            .glassEffect(.regular.interactive(), in: .capsule)
        }
        .padding(.horizontal, isCompact ? 16 : 0)
        .padding(.top, isCompact ? 0 : 8)
        .padding(.bottom, isCompact ? Self.compactBottomPadding : 8)
        .frame(maxWidth: isCompact ? .infinity : nil)
    }

    @ViewBuilder
    private func tabLabel(for tab: AppTab, isHighlighted: Bool) -> some View {
        let foreground = isHighlighted ? Theme.accentBlue : .white.opacity(0.76)

        if isCompact {
            VStack(spacing: 3) {
                Image(systemName: tab.systemImage)
                    .font(.system(size: 18, weight: isHighlighted ? .semibold : .medium))

                Text(tab.title)
                    .font(.system(size: 10, weight: isHighlighted ? .semibold : .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(foreground)
            .frame(maxWidth: .infinity)
            .frame(height: 54)
        } else {
            Text(tab.title)
                .font(.subheadline)
                .fontWeight(isHighlighted ? .semibold : .medium)
                .lineLimit(1)
                .foregroundStyle(foreground)
                .frame(width: 96, height: 38)
        }
    }
}
#endif
