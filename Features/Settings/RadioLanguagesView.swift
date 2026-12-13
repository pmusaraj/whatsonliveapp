import SwiftUI

struct RadioLanguagesView: View {
    @Environment(AppStore.self) private var appStore

    #if !os(tvOS)
    private var inactiveLanguages: [BroadcastLanguage] {
        BroadcastLanguage.defaultLanguages.filter { !appStore.preferredRadioLanguages.contains($0) }
    }
    #endif

    var body: some View {
        #if os(tvOS)
        EmptyView()
        #else
        List {
            Section {
                ForEach(appStore.preferredRadioLanguages) { language in
                    HStack {
                        TagPillView(title: language.shortLabel)
                        Text(language.displayName)
                            .foregroundStyle(Theme.textPrimary)
                        Spacer()
                        if appStore.preferredRadioLanguages.count > 1 {
                            Button("Remove \(language.displayName)", systemImage: "minus.circle.fill") {
                                appStore.toggleRadioLanguage(language)
                            }
                            .labelStyle(.iconOnly)
                            .foregroundStyle(Theme.liveRed)
                            .buttonStyle(.plain)
                        }
                    }
                    .listRowBackground(Theme.surfacePrimary)
                }
                .onMove { source, destination in
                    appStore.moveRadioLanguages(from: source, to: destination)
                }
            } header: {
                Text("Priority Order")
            } footer: {
                Text("CarPlay lists live soccer radio multiplexes in this language order and matches stations from your connected playlists.")
            }

            if !inactiveLanguages.isEmpty {
                Section("Other Languages") {
                    ForEach(inactiveLanguages) { language in
                        Button {
                            appStore.toggleRadioLanguage(language)
                        } label: {
                            HStack {
                                TagPillView(title: language.shortLabel)
                                Text(language.displayName)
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
        .navigationTitle("Radio Languages")
        .platformVisibleNavigationBar()
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                EditButton()
            }
        }
        #endif
    }
}
