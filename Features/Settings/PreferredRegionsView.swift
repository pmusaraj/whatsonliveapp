import SwiftUI

struct PreferredRegionsView: View {
    @Environment(AppStore.self) private var appStore

    private var inactiveRegions: [BroadcastRegion] {
        BroadcastRegion.priorityRegions.filter { !appStore.preferredRegions.contains($0) }
    }

    var body: some View {
        List {
            Section {
                ForEach(Array(appStore.preferredRegions.enumerated()), id: \.element.id) { index, region in
                    HStack {
                        TagPillView(title: region.shortLabel)
                        Text(region.displayName)
                            .foregroundStyle(Theme.textPrimary)
                        Spacer()
                        #if os(tvOS)
                        if index > 0 {
                            Button("Move \(region.displayName) Up", systemImage: "arrow.up") {
                                appStore.moveRegions(from: IndexSet(integer: index), to: index - 1)
                            }
                            .labelStyle(.iconOnly)
                        }
                        if index < appStore.preferredRegions.count - 1 {
                            Button("Move \(region.displayName) Down", systemImage: "arrow.down") {
                                appStore.moveRegions(from: IndexSet(integer: index), to: index + 1)
                            }
                            .labelStyle(.iconOnly)
                        }
                        #endif
                        if appStore.preferredRegions.count > 1 {
                            Button("Remove \(region.displayName)", systemImage: "minus.circle.fill") {
                                appStore.toggleRegion(region)
                            }
                            .labelStyle(.iconOnly)
                            .foregroundStyle(Theme.liveRed)
                            #if !os(tvOS)
                            .buttonStyle(.plain)
                            #endif
                        }
                    }
                    .listRowBackground(Theme.surfacePrimary)
                }
                .onMove { source, destination in
                    appStore.moveRegions(from: source, to: destination)
                }
            } header: {
                Text("Priority Order")
            } footer: {
                Text("Channels in higher-ranked regions appear first when multiple broadcasts match an event.")
            }

            if !inactiveRegions.isEmpty {
                Section("Other Regions") {
                    ForEach(inactiveRegions) { region in
                        Button {
                            appStore.toggleRegion(region)
                        } label: {
                            HStack {
                                TagPillView(title: region.shortLabel)
                                Text(region.displayName)
                                    .foregroundStyle(Theme.textPrimary)
                                Spacer()
                                Image(systemName: "plus.circle.fill")
                                    .foregroundStyle(Theme.statusGreen)
                            }
                        }
                        .listRowBackground(Theme.surfacePrimary)
                    }
                }
            }
        }
        .platformGroupedListStyle()
        .platformHideScrollBackground()
        .background(Theme.canvasBackground)
        .navigationTitle("Preferred Regions")
        .platformVisibleNavigationBar()
        #if !os(tvOS)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                EditButton()
            }
        }
        #endif
    }
}
