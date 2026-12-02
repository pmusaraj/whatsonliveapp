import SwiftData
import SwiftUI

struct CategorySelectionView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(ServerStore.self) private var serverStore

    let serverID: UUID

    @Query(sort: \LiveCategory.name) private var allCategories: [LiveCategory]
    #if !os(tvOS)
    @State private var searchText = ""

    private var serverCategories: [LiveCategory] {
        let mine = allCategories.filter { $0.serverID == serverID }
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return mine }
        return mine.filter { $0.name.localizedStandardContains(query) }
    }
    #endif

    var body: some View {
        #if os(tvOS)
        TVCategorySelectionView(serverID: serverID)
            .toolbar(.hidden, for: .navigationBar)
        #else
        List {
            if serverCategories.isEmpty {
                ContentUnavailableView.search
            } else {
                ForEach(serverCategories) { category in
                    CategoryToggleRow(category: category)
                        .listRowBackground(Theme.surfacePrimary)
                }
            }
        }
        .platformGroupedListStyle()
        .platformHideScrollBackground()
        .background(Theme.canvasBackground)
        .navigationTitle("Synced Categories")
        .platformVisibleNavigationBar()
        .searchable(text: $searchText, prompt: "Filter categories")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu("Options", systemImage: "ellipsis.circle") {
                    Button("Auto-Select Sports") {
                        serverStore.autoSelectSportsCategories(for: serverID, modelContext: modelContext)
                    }
                    Button("Enable All") {
                        serverStore.setAllCategoriesEnabled(true, for: serverID, modelContext: modelContext)
                    }
                    Button("Disable All") {
                        serverStore.setAllCategoriesEnabled(false, for: serverID, modelContext: modelContext)
                    }
                }
            }
        }
        #endif
    }
}
