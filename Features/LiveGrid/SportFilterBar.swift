import SwiftUI

struct SportFilterBar: View {
    let editorsPicksCount: Int
    let allEventsCount: Int
    let sportCounts: [(sport: String, count: Int)]
    @Binding var selectedFilter: HomeFeedFilter
    var horizontalPadding: Double = Theme.screenPadding

    private var pillSpacing: Double {
        #if os(tvOS)
        8
        #else
        6
        #endif
    }

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: pillSpacing) {
                SportFilterPill(
                    title: "Editor's Picks",
                    systemImage: "sparkles",
                    count: editorsPicksCount,
                    isSelected: selectedFilter == .editorsPicks,
                    accent: .editorial,
                    action: { selectedFilter = .editorsPicks }
                )

                #if !os(tvOS)
                Rectangle()
                    .fill(Theme.editorialRule)
                    .frame(width: 1, height: 14)
                    .padding(.horizontal, 2)
                #endif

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
            .padding(.top, 2)
            .padding(.bottom, 8)
            #endif
        }
        .scrollIndicators(.hidden)
    }
}
