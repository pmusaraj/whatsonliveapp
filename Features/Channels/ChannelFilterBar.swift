#if !os(tvOS)
import SwiftUI

struct ChannelFilterBar: View {
    let scope: ChannelsFilterScope
    let visibleCount: Int
    let favoritesCount: Int
    let categoryOptions: [ChannelCategoryOption]
    let onSelectScope: (ChannelsFilterScope) -> Void

    private var selectedCategory: ChannelCategoryOption? {
        guard case .category(let id) = scope else { return nil }
        return categoryOptions.first { $0.id == id }
    }

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                SportFilterPill(
                    title: "All",
                    count: visibleCount,
                    isSelected: scope == .all,
                    action: { onSelectScope(.all) }
                )

                SportFilterPill(
                    title: "Favorites",
                    systemImage: "star.fill",
                    count: favoritesCount,
                    isSelected: scope == .favorites,
                    action: { onSelectScope(.favorites) }
                )

                if !categoryOptions.isEmpty {
                    let isCategorySelected = selectedCategory != nil

                    Menu {
                        ForEach(categoryOptions) { category in
                            Button {
                                onSelectScope(.category(category.id))
                            } label: {
                                if scope == .category(category.id) {
                                    Label("\(category.displayName) (\(category.count))", systemImage: "checkmark")
                                } else {
                                    Text("\(category.displayName) (\(category.count))")
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Text(selectedCategory?.displayName ?? "Category")
                                .font(.system(size: 12.5, weight: isCategorySelected ? .semibold : .medium))
                                .lineLimit(1)

                            if let selectedCategory {
                                Text(selectedCategory.count, format: .number)
                                    .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                                    .foregroundStyle(Theme.canvasBackground.opacity(0.65))
                            }

                            Image(systemName: "chevron.up.chevron.down")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(
                                    isCategorySelected ? Theme.canvasBackground.opacity(0.75) : Theme.textSecondary
                                )
                        }
                        .foregroundStyle(isCategorySelected ? Theme.canvasBackground : Theme.textPrimary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .frame(minHeight: Theme.filterPillMinHeight)
                        .background(
                            isCategorySelected ? Theme.editorialInkWarm : Theme.surfacePrimary,
                            in: RoundedRectangle(cornerRadius: 8)
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: 8)
                                .strokeBorder(
                                    isCategorySelected ? Color.clear : Theme.borderHairline,
                                    lineWidth: isCategorySelected ? 0 : 0.75
                                )
                        }
                    }
                }
            }
            .padding(.horizontal, Theme.screenPadding)
            .padding(.top, 2)
            .padding(.bottom, 8)
        }
        .scrollIndicators(.hidden)
    }
}
#endif
