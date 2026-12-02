import SwiftUI

struct ChannelBrowserListView: View {
    let items: [ChannelBrowserItem]
    let onPlay: (ChannelBrowserItem) -> Void
    let onInspect: (ChannelBrowserItem) -> Void
    let onToggleFavorite: (ChannelBrowserItem) -> Void
    let onRowAppear: (String) -> Void

    var body: some View {
        #if os(tvOS)
        ScrollView {
            LazyVStack(spacing: 12) {
                ForEach(items) { item in
                    ChannelBrowserRow(
                        item: item,
                        onPlay: { onPlay(item) },
                        onInspect: { onInspect(item) },
                        onToggleFavorite: { onToggleFavorite(item) }
                    )
                    .onAppear {
                        onRowAppear(item.id)
                    }
                }
            }
            .padding(.horizontal, Theme.screenPadding)
            .padding(.vertical, 12)
        }
        #else
        List(items) { item in
            ChannelBrowserRow(
                item: item,
                onPlay: { onPlay(item) },
                onInspect: { onInspect(item) },
                onToggleFavorite: { onToggleFavorite(item) }
            )
            .listRowBackground(Theme.surfacePrimary)
            .onAppear {
                onRowAppear(item.id)
            }
        }
        .platformGroupedListStyle()
        .platformHideScrollBackground()
        .platformCompactListTopMargin()
        #endif
    }
}
