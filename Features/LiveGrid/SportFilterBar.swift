import SwiftUI

struct SportFilterBar: View {
    let editorsPicksCount: Int
    let allEventsCount: Int
    let sportCounts: [(sport: String, count: Int)]
    @Binding var selectedFilter: HomeFeedFilter
    var horizontalPadding: Double = Theme.screenPadding

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                SportFilterPill(
                    title: "Editor's Picks",
                    systemImage: "sparkles",
                    count: editorsPicksCount,
                    isSelected: selectedFilter == .editorsPicks,
                    action: { selectedFilter = .editorsPicks }
                )

                SportFilterPill(
                    title: "All",
                    count: allEventsCount,
                    isSelected: selectedFilter == .all,
                    action: { selectedFilter = .all }
                )

                ForEach(sportCounts, id: \.sport) { entry in
                    SportFilterPill(
                        title: entry.sport,
                        count: entry.count,
                        isSelected: selectedFilter == .sport(entry.sport),
                        action: {
                            let target = HomeFeedFilter.sport(entry.sport)
                            selectedFilter = selectedFilter == target ? .all : target
                        }
                    )
                }
            }
            #if os(tvOS)
            .padding(.horizontal, max(horizontalPadding, 6))
            .padding(.vertical, 10)
            #else
            .padding(.horizontal, horizontalPadding)
            #endif
        }
        .scrollIndicators(.hidden)
    }
}
