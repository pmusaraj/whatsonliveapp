import SwiftUI

struct PreferredRegionsView: View {
    @Environment(AppStore.self) private var appStore

    #if !os(tvOS)
    private var inactiveRegions: [BroadcastRegion] {
        BroadcastRegion.priorityRegions.filter { !appStore.preferredRegions.contains($0) }
    }
    #endif

    var body: some View {
        #if os(tvOS)
        TVPreferredRegionsView()
            .toolbar(.hidden, for: .navigationBar)
        #else
        List {
            Section {
                ForEach(appStore.preferredRegions) { region in
                    HStack {
                        TagPillView(title: region.shortLabel)
                        Text(region.displayName)
                            .foregroundStyle(Theme.textPrimary)
                        Spacer()
                        if appStore.preferredRegions.count > 1 {
                            Button("Remove \(region.displayName)", systemImage: "minus.circle.fill") {
                                appStore.toggleRegion(region)
                            }
                            .labelStyle(.iconOnly)
                            .foregroundStyle(Theme.liveRed)
                            .buttonStyle(.plain)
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
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                EditButton()
            }
        }
        #endif
    }
}
