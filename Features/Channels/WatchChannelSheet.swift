import SwiftUI

struct WatchChannelSheet: View {
    let channel: LiveChannel
    let server: XtreamServer

    var body: some View {
        NavigationStack {
            WatchChannelView(
                channel: channel,
                server: server,
                isPresentedModally: true
            )
        }
        .platformPagePresentationSizing()
    }
}
