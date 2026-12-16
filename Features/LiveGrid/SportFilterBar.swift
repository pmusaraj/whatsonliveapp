import SwiftUI

struct SportFilterBar: View {
    let editorsPicksCount: Int
    let sports: HomeSports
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

                #if os(iOS)
                SportFilterPill(
                    title: SportsRadio.title,
                    systemImage: "radio",
                    count: nil,
                    isSelected: selectedFilter == .sportsRadio,
                    action: { selectedFilter = .sportsRadio }
                )

                Rectangle()
                    .fill(Theme.editorialRule)
                    .frame(width: 1, height: 14)
                    .padding(.horizontal, 2)
                #endif

                ForEach(sports.tabs, id: \.sport) { entry in
                    SportFilterPill(
                        title: entry.sport,
                        count: entry.count,
                        isSelected: selectedFilter == .sport(entry.sport),
                        action: {
                            let target = HomeFeedFilter.sport(entry.sport)
                            selectedFilter = selectedFilter == target ? .editorsPicks : target
                        }
                    )
                }

                let extra = sports.more
                if !extra.isEmpty {
                    let selected = extra.first { selectedFilter == .sport($0.sport) }
                    Menu {
                        ForEach(extra, id: \.sport) { entry in
                            Button("\(entry.sport) (\(entry.count))") {
                                selectedFilter = .sport(entry.sport)
                            }
                        }
                    } label: {
                        Label(selected?.sport ?? "More", systemImage: "chevron.down")
                            .font(.subheadline)
                            .foregroundStyle(selected == nil ? Theme.textPrimary : Theme.canvasBackground)
                            .padding(.horizontal, 12)
                            #if os(tvOS)
                            .frame(minHeight: 48)
                            #else
                            .frame(minHeight: Theme.filterPillMinHeight)
                            #endif
                            .background(selected == nil ? Theme.surfacePrimary : Theme.editorialInkWarm, in: Capsule())
                    }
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
