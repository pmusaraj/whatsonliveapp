#if os(tvOS)
import SwiftUI

struct TVChannelsFilterBar: View {
    private enum ActivePicker: String, Identifiable {
        case server
        case category

        var id: String { rawValue }
    }

    let serverOptions: [ChannelServerOption]
    let selectedServerID: UUID?
    let scope: ChannelsFilterScope
    let visibleCount: Int
    let categoryOptions: [ChannelCategoryOption]
    let onSelectServer: (UUID?) -> Void
    let onSelectScope: (ChannelsFilterScope) -> Void
    let onOpenSearch: () -> Void

    @State private var activePicker: ActivePicker?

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
        .sheet(item: $activePicker) { picker in
            switch picker {
            case .server:
                let totalCount = serverOptions.reduce(0) { $0 + $1.count }
                let options = [
                    TVFilterPickerOption(
                        id: "all",
                        title: "All Servers",
                        count: totalCount
                    )
                ] + serverOptions.map { server in
                    TVFilterPickerOption(
                        id: server.id.uuidString,
                        title: server.name,
                        count: server.count,
                        colorToken: server.colorToken
                    )
                }
                TVFilterOptionPickerSheet(
                    title: "Source Lists",
                    options: options,
                    selectedID: selectedServerID?.uuidString ?? "all",
                    onSelect: { id in
                        onSelectServer(id == "all" ? nil : UUID(uuidString: id))
                    },
                    onDismiss: { activePicker = nil }
                )
                .presentationBackground(.clear)

            case .category:
                let options = [
                    TVFilterPickerOption(
                        id: ChannelsFilterScope.all.id,
                        title: "All Channels",
                        count: visibleCount
                    )
                ] + categoryOptions.map { category in
                    TVFilterPickerOption(
                        id: ChannelsFilterScope.category(category.id).id,
                        title: category.displayName,
                        count: category.count
                    )
                }
                TVFilterOptionPickerSheet(
                    title: "Categories",
                    options: options,
                    selectedID: scope.id,
                    onSelect: { id in
                        if id == ChannelsFilterScope.all.id {
                            onSelectScope(.all)
                        } else if let category = categoryOptions.first(where: {
                            ChannelsFilterScope.category($0.id).id == id
                        }) {
                            onSelectScope(.category(category.id))
                        }
                    },
                    onDismiss: { activePicker = nil }
                )
                .presentationBackground(.clear)
            }
        }
    }

    private var serverMenu: some View {
        Button {
            activePicker = .server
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
        Button {
            activePicker = .category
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
}
#endif
