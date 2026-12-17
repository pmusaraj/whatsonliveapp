import SwiftUI

struct ChannelBrowserListView: View {
    let items: [ChannelBrowserItem]
    var playingChannelID: String? = nil
    var scrollResetToken: String = ""
    var currentProgramsByChannelID: [String: LiveProgramSummary] = [:]
    var now: Date = .now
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
                        isPlaying: playingChannelID == item.id,
                        currentProgram: currentProgramsByChannelID[item.id],
                        now: now,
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
            .padding(.vertical, 14)
        }
        .id(scrollResetToken)
        .clipped()
        #else
        List(items) { item in
            let isPlaying = playingChannelID == item.id
            ChannelBrowserRow(
                item: item,
                isPlaying: isPlaying,
                onPlay: { onPlay(item) },
                onInspect: { onInspect(item) },
                onToggleFavorite: { onToggleFavorite(item) }
            )
            .listRowBackground(isPlaying ? Theme.guideAccentSurface : Theme.surfacePrimary)
            .onAppear {
                onRowAppear(item.id)
            }
        }
        .id(scrollResetToken)
        .platformGroupedListStyle()
        .platformHideScrollBackground()
        .platformCompactListTopMargin()
        .platformTabBarBottomClearance()
        #endif
    }
}
