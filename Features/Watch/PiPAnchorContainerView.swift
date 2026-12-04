#if !os(tvOS)
import SwiftUI

/// Keeps the active video render view attached to the key window while navigating away in PiP.
struct PiPAnchorContainerView: UIViewRepresentable {
    let playerStore: PlayerStore

    final class Coordinator {
        var playerStore: PlayerStore

        init(playerStore: PlayerStore) {
            self.playerStore = playerStore
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(playerStore: playerStore)
    }

    func makeUIView(context: Context) -> VideoRenderHostView {
        let host = VideoRenderHostView()
        host.onAttachedToWindow = { playerStore.handleRenderSurfaceAttached() }
        playerStore.registerPiPAnchorHost(host)
        return host
    }

    func updateUIView(_ uiView: VideoRenderHostView, context: Context) {
        context.coordinator.playerStore = playerStore
        uiView.onAttachedToWindow = { playerStore.handleRenderSurfaceAttached() }
        playerStore.registerPiPAnchorHost(uiView)
    }

    static func dismantleUIView(_ uiView: VideoRenderHostView, coordinator: Coordinator) {
        coordinator.playerStore.unregisterPiPAnchorHost(uiView)
        uiView.detachHost()
    }
}
#endif
