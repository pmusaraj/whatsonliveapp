import SwiftUI

struct ChannelBrowserListView: View {
    let items: [ChannelBrowserItem]
    let onPlay: (ChannelBrowserItem) -> Void
    let onInspect: (ChannelBrowserItem) -> Void
    let onToggleFavorite: (ChannelBrowserItem) -> Void
    let onRowAppear: (String) -> Void

    var body: some View {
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
    }
}
