#if os(tvOS)
import SwiftUI

struct TVChannelsFilterBar: View {
    let serverOptions: [ChannelServerOption]
    let selectedServerID: UUID?
    let scope: ChannelsFilterScope
    let visibleCount: Int
    let categoryOptions: [ChannelCategoryOption]
    let onSelectServer: (UUID?) -> Void
    let onSelectScope: (ChannelsFilterScope) -> Void
    let onOpenSearch: () -> Void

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
        HStack(spacing: 14) {
            if serverOptions.count > 1 {
                serverMenu
            }

            categoryMenu

            Spacer(minLength: 0)

            Button(action: onOpenSearch) {
                Label("Search", systemImage: "magnifyingglass")
                    .font(.subheadline)
                    .foregroundStyle(Theme.textPrimary)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .frame(minHeight: 48)
                    .background(Theme.surfacePrimary, in: Capsule())
                    .overlay {
                        Capsule()
                            .strokeBorder(Theme.borderHairline, lineWidth: 0.75)
                    }
            }
            .buttonStyle(TVPillFocusButtonStyle())
        }
        .focusSection()
        .padding(.horizontal, Theme.screenPadding)
        .padding(.top, 6)
    }

    private var serverMenu: some View {
        Menu {
            Button {
                onSelectServer(nil)
            } label: {
                filterMenuRow(
                    "All Servers (\(serverOptions.count))",
                    isSelected: selectedServerID == nil
                )
            }

            Divider()

            ForEach(serverOptions) { server in
                Button {
                    onSelectServer(server.id)
                } label: {
                    filterMenuRow(
                        server.name,
                        isSelected: selectedServerID == server.id
                    )
                }
            }
        } label: {
            HStack(spacing: 10) {
                if let selectedServer {
                    ServerColorDot(token: selectedServer.colorToken, serverName: selectedServer.name)
                } else {
                    Image(systemName: "server.rack")
                        .font(.subheadline)
                        .foregroundStyle(Theme.accentBlue)
                }

                Text(selectedServer?.name ?? "All Servers")
                    .font(.subheadline)
                    .bold()
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)

                if selectedServer == nil {
                    Text(serverOptions.count, format: .number)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Theme.textSecondary)
                }

                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2)
                    .foregroundStyle(Theme.textSecondary)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .frame(maxWidth: 340)
        }
        .buttonStyle(.bordered)
    }

    private var categoryMenu: some View {
        Menu {
            Button {
                onSelectScope(.all)
            } label: {
                filterMenuRow(
                    "All Channels (\(visibleCount))",
                    isSelected: scope == .all
                )
            }

            if !categoryOptions.isEmpty {
                Divider()

                ForEach(categoryOptions) { category in
                    Button {
                        onSelectScope(.category(category.id))
                    } label: {
                        filterMenuRow(
                            "\(category.displayName) (\(category.count))",
                            isSelected: scope == .category(category.id)
                        )
                    }
                }
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "line.3.horizontal.decrease.circle")
                    .font(.subheadline)
                    .foregroundStyle(selectedCategory != nil ? Theme.accentBlue : Theme.textSecondary)

                Text(selectedCategory?.displayName ?? "All Channels")
                    .font(.subheadline)
                    .bold()
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)

                Text(selectedCategory?.count ?? visibleCount, format: .number)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(Theme.textSecondary)

                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2)
                    .foregroundStyle(Theme.textSecondary)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .frame(maxWidth: 440)
        }
        .buttonStyle(.bordered)
    }

    @ViewBuilder
    private func filterMenuRow(_ title: String, isSelected: Bool) -> some View {
        if isSelected {
            Label(title, systemImage: "checkmark")
        } else {
            Text(title)
        }
    }
}
#endif
