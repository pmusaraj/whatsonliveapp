#if os(tvOS)
import SwiftData
import SwiftUI

struct TVCategorySelectionView: View {
    private enum CategoryFilter: String, CaseIterable, Identifiable {
        case all = "All"
        case sports = "Sports"
        case enabled = "Enabled"

        var id: String { rawValue }
    }

    @Environment(\.modelContext) private var modelContext
    @Environment(ServerStore.self) private var serverStore

    let serverID: UUID

    @Query(sort: \LiveCategory.name) private var allCategories: [LiveCategory]
    @State private var filter: CategoryFilter = .all

    private var serverCategories: [LiveCategory] {
        allCategories.filter { $0.serverID == serverID }
    }

    private var enabledCount: Int {
        serverCategories.count(where: \.isEnabled)
    }

    private var sportsCount: Int {
        serverCategories.count(where: \.isSportsDetected)
    }

    private var filteredCategories: [LiveCategory] {
        switch filter {
        case .all:
            serverCategories
        case .sports:
            serverCategories.filter(\.isSportsDetected)
        case .enabled:
            serverCategories.filter(\.isEnabled)
        }
    }

    private let gridColumns = [
        GridItem(.flexible(), spacing: 14),
        GridItem(.flexible(), spacing: 14)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            headerBar
                .focusSection()

            filterBar
                .focusSection()

            if filteredCategories.isEmpty {
                ContentUnavailableView(
                    "No Matching Categories",
                    systemImage: "folder",
                    description: Text("Try selecting a different category filter.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(columns: gridColumns, spacing: 12) {
                        ForEach(filteredCategories) { category in
                            categoryCard(for: category)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                }
                .scrollIndicators(.hidden)
            }
        }
        .frame(maxWidth: 1280, alignment: .leading)
        .padding(.horizontal, 24)
        .padding(.top, 20)
        .padding(.bottom, 28)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Theme.canvasBackground)
    }

    private var headerBar: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Synced Categories")
                    .font(.title2)
                    .bold()
                    .foregroundStyle(Theme.textPrimary)

                Text("\(enabledCount) of \(serverCategories.count) enabled")
                    .font(.callout)
                    .foregroundStyle(Theme.textSecondary)
            }

            Spacer(minLength: 16)

            actionPill("Auto-Select Sports", isAccent: true) {
                serverStore.autoSelectSportsCategories(for: serverID, modelContext: modelContext)
            }

            actionPill("Enable All", isAccent: false) {
                serverStore.setAllCategoriesEnabled(true, for: serverID, modelContext: modelContext)
            }

            actionPill("Disable All", isAccent: false) {
                serverStore.setAllCategoriesEnabled(false, for: serverID, modelContext: modelContext)
            }
        }
        .padding(.horizontal, 16)
    }

    private func actionPill(_ title: String, isAccent: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline)
                .bold()
                .foregroundStyle(isAccent ? Theme.accentBlue : Theme.textPrimary)
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
                .frame(minHeight: 46)
                .background(
                    isAccent ? Theme.accentBlue.opacity(0.14) : Theme.surfacePrimary,
                    in: Capsule()
                )
                .overlay {
                    Capsule()
                        .strokeBorder(
                            isAccent ? Theme.accentBlue.opacity(0.32) : Color.white.opacity(0.08),
                            lineWidth: 0.75
                        )
                }
        }
        .buttonStyle(TVPillFocusButtonStyle())
    }

    private var filterBar: some View {
        HStack(spacing: 10) {
            ForEach(CategoryFilter.allCases) { option in
                let isSelected = filter == option
                let count: Int = switch option {
                case .all: serverCategories.count
                case .sports: sportsCount
                case .enabled: enabledCount
                }

                SportFilterPill(
                    title: option.rawValue,
                    count: count,
                    isSelected: isSelected,
                    action: { filter = option }
                )
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 4)
    }

    private func categoryCard(for category: LiveCategory) -> some View {
        Button {
            serverStore.toggleCategory(category, modelContext: modelContext)
        } label: {
            HStack(spacing: 12) {
                Text(category.name)
                    .font(.callout)
                    .fontWeight(.semibold)
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)

                if category.isSportsDetected {
                    TagPillView(title: "Sports", tint: Theme.statusGreen)
                }

                Spacer(minLength: 12)

                Text(category.isEnabled ? "On" : "Off")
                    .font(.callout)
                    .fontWeight(category.isEnabled ? .semibold : .regular)
                    .foregroundStyle(category.isEnabled ? Theme.statusGreen : Theme.textTertiary)
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, minHeight: 68, alignment: .leading)
            .background(Theme.surfacePrimary, in: .rect(cornerRadius: 15))
            .overlay {
                RoundedRectangle(cornerRadius: 15)
                    .strokeBorder(Color.white.opacity(0.07), lineWidth: 0.75)
            }
        }
        .buttonStyle(CardPressButtonStyle(focusedScale: 1.015, cornerRadius: 15))
        .accessibilityValue(category.isEnabled ? "On" : "Off")
    }
}
#endif
