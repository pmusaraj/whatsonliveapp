import SwiftUI

struct SportFilterBar: View {
    let editorsPicksCount: Int
    var radioStationCount: Int = 0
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
                if radioStationCount > 0 {
                    SportFilterPill(
                        title: "Sports Radio",
                        systemImage: "radio",
                        count: radioStationCount,
                        isSelected: selectedFilter == .sportsRadio,
                        action: {
                            selectedFilter = selectedFilter == .sportsRadio ? .editorsPicks : .sportsRadio
                        }
                    )
                }

                if !sports.tabs.isEmpty || !sports.more.isEmpty {
                    Rectangle()
                        .fill(Theme.editorialRule)
                        .frame(width: 1, height: 14)
                        .padding(.horizontal, 2)
                }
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
                        HStack(spacing: 4) {
                            Text(selected?.sport ?? "More")
                                #if os(tvOS)
                                .font(.subheadline)
                                .bold(selected != nil)
                                #else
                                .font(.system(size: 12.5, weight: selected == nil ? .medium : .semibold))
                                #endif

                            Image(systemName: "chevron.down")
                                #if os(tvOS)
                                .font(.caption)
                                #else
                                .font(.system(size: 10, weight: .semibold))
                                #endif
                        }
                        .foregroundStyle(selected == nil ? Theme.textPrimary : Theme.canvasBackground)
                        #if os(tvOS)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 10)
                        .frame(minHeight: 48)
                        .background(selected == nil ? Theme.surfacePrimary : Theme.editorialInkWarm, in: Capsule())
                        .overlay {
                            Capsule()
                                .strokeBorder(selected == nil ? Theme.borderHairline : Color.clear, lineWidth: 0.75)
                        }
                        #else
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .frame(minHeight: Theme.filterPillMinHeight)
                        .background(
                            selected == nil ? Theme.surfacePrimary : Theme.editorialInkWarm,
                            in: RoundedRectangle(cornerRadius: 8)
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: 8)
                                .strokeBorder(selected == nil ? Theme.borderHairline : Color.clear, lineWidth: 0.75)
                        }
                        #endif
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
