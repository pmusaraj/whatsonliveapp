#if !os(tvOS)
import SwiftUI

struct EditorialScreenHeader<Trailing: View, FilterBar: View>: View {
    private let title: EditorialHeaderTitle
    @ViewBuilder private let trailing: Trailing
    @ViewBuilder private let filterBar: FilterBar

    init(
        title: EditorialHeaderTitle,
        @ViewBuilder trailing: () -> Trailing,
        @ViewBuilder filterBar: () -> FilterBar
    ) {
        self.title = title
        self.trailing = trailing()
        self.filterBar = filterBar()
    }

    init(
        title: String,
        @ViewBuilder trailing: () -> Trailing,
        @ViewBuilder filterBar: () -> FilterBar
    ) {
        self.init(title: .screen(title), trailing: trailing, filterBar: filterBar)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 10) {
                switch title {
                case .masthead(let hasLiveEvents):
                    let lead = Text("What’s On ")
                        .font(.system(size: Theme.headerTitleSize, weight: .bold))
                        .foregroundStyle(Theme.editorialInkWarm)
                    let live = Text("Live")
                        .font(.system(size: Theme.headerTitleSize, weight: .light))
                        .foregroundStyle(Theme.editorialInkWarm.opacity(0.68))

                    HStack(alignment: .firstTextBaseline, spacing: 0) {
                        Text("\(lead)\(live)")
                            .tracking(-0.5)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)

                        Circle()
                            .fill(hasLiveEvents ? Theme.liveRed : Theme.textTertiary)
                            .frame(width: 5.5, height: 5.5)
                            .padding(.leading, 3.5)
                            .offset(y: -1)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("What's On Live")
                    .accessibilityAddTraits(.isHeader)
                case .screen(let text):
                    Text(text)
                        .font(.system(size: Theme.headerTitleSize, weight: .bold))
                        .foregroundStyle(Theme.editorialInkWarm)
                        .tracking(-0.4)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .accessibilityAddTraits(.isHeader)
                }

                Spacer(minLength: 8)

                trailing
            }
            .frame(minHeight: Theme.headerBarMinHeight)
            .padding(.horizontal, Theme.screenPadding)
            .padding(.top, 4)
            .padding(.bottom, 6)

            filterBar

            VStack(spacing: 2) {
                Rectangle()
                    .fill(Theme.editorialRule)
                    .frame(height: 1)

                Rectangle()
                    .fill(Theme.editorialRuleSubtle)
                    .frame(height: 0.5)
            }
        }
        .background(Theme.canvasBackground)
    }
}

extension EditorialScreenHeader where FilterBar == EmptyView {
    init(
        title: String,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.init(title: .screen(title), trailing: trailing) {
            EmptyView()
        }
    }

    init(
        title: EditorialHeaderTitle,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.init(title: title, trailing: trailing) {
            EmptyView()
        }
    }
}

extension EditorialScreenHeader where Trailing == EmptyView, FilterBar == EmptyView {
    init(title: String) {
        self.init(title: .screen(title)) {
            EmptyView()
        } filterBar: {
            EmptyView()
        }
    }
}
#endif
