#if !os(tvOS)
import SwiftUI

struct ChannelFilterBar: View {
    let serverOptions: [ChannelServerOption]
    let selectedServerID: UUID?
    let scope: ChannelsFilterScope
    let visibleCount: Int
    let categoryOptions: [ChannelCategoryOption]
    let onSelectServer: (UUID?) -> Void
    let onSelectScope: (ChannelsFilterScope) -> Void

    private var selectedServer: ChannelServerOption? {
        selectedServerID.flatMap { id in
            serverOptions.first { $0.id == id }
        }
    }

    private var selectedCategory: ChannelCategoryOption? {
        guard case .category(let id) = scope else { return nil }
        return categoryOptions.first { $0.id == id }
    }

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                if serverOptions.count > 1 {
                    serverMenu

                    Rectangle()
                        .fill(Theme.editorialRule)
                        .frame(width: 1, height: 14)
                        .padding(.horizontal, 2)
                }

                SportFilterPill(
                    title: "All",
                    count: visibleCount,
                    isSelected: scope == .all,
                    action: { onSelectScope(.all) }
                )

                if !categoryOptions.isEmpty {
                    categoryMenu
                }
            }
            .padding(.horizontal, Theme.screenPadding)
            .padding(.top, 2)
            .padding(.bottom, 8)
        }
        .scrollIndicators(.hidden)
    }

    private var serverMenu: some View {
        let isServerSelected = selectedServer != nil

        return Menu {
            Button {
                onSelectServer(nil)
            } label: {
                menuOptionRow("All Servers (\(serverOptions.count))", isSelected: !isServerSelected)
            }

            Divider()

            ForEach(serverOptions) { server in
                Button {
                    onSelectServer(server.id)
                } label: {
                    menuOptionRow(server.name, isSelected: selectedServerID == server.id)
                }
            }
        } label: {
            dropdownPillLabel(
                title: selectedServer?.name ?? "All Servers",
                count: isServerSelected ? nil : serverOptions.count,
                isSelected: isServerSelected
            ) {
                if let selectedServer {
                    ServerColorDot(token: selectedServer.colorToken, serverName: selectedServer.name)
                } else {
                    Image(systemName: "server.rack")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(Theme.textSecondary)
                }
            }
        }
    }

    private var categoryMenu: some View {
        let isCategorySelected = selectedCategory != nil

        return Menu {
            ForEach(categoryOptions) { category in
                Button {
                    onSelectScope(.category(category.id))
                } label: {
                    menuOptionRow(
                        "\(category.displayName) (\(category.count))",
                        isSelected: scope == .category(category.id)
                    )
                }
            }
        } label: {
            dropdownPillLabel(
                title: selectedCategory?.displayName ?? "Category",
                count: selectedCategory?.count,
                isSelected: isCategorySelected
            ) {
                EmptyView()
            }
        }
    }

    private func dropdownPillLabel<Leading: View>(
        title: String,
        count: Int?,
        isSelected: Bool,
        @ViewBuilder leading: () -> Leading
    ) -> some View {
        HStack(spacing: 5) {
            leading()

            Text(title)
                .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                .lineLimit(1)

            if let count {
                Text(count, format: .number)
                    .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(isSelected ? Theme.canvasBackground.opacity(0.65) : Theme.textTertiary)
            }

            Image(systemName: "chevron.up.chevron.down")
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(
                    isSelected ? Theme.canvasBackground.opacity(0.75) : Theme.textSecondary
                )
        }
        .foregroundStyle(isSelected ? Theme.canvasBackground : Theme.textPrimary)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .frame(minHeight: Theme.filterPillMinHeight)
        .background(
            isSelected ? Theme.editorialInkWarm : Theme.surfacePrimary,
            in: RoundedRectangle(cornerRadius: 8)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(
                    isSelected ? Color.clear : Theme.borderHairline,
                    lineWidth: isSelected ? 0 : 0.75
                )
        }
    }

    @ViewBuilder
    private func menuOptionRow(_ title: String, isSelected: Bool) -> some View {
        if isSelected {
            Label(title, systemImage: "checkmark")
        } else {
            Text(title)
        }
    }
}
#endif
