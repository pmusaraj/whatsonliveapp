import SwiftUI

struct FullscreenPlayerView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(PlayerStore.self) private var playerStore

    let channels: [MatchedChannel]
    var eventTitle: String? = nil
    var competitionLabel: String? = nil
    let onSelectChannel: (MatchedChannel) -> Void
    let onToggleFavorite: (MatchedChannel) -> Void
    let onRetry: () -> Void
    let onNextChannel: () -> Void
    let onDismiss: () -> Void
    var onPresented: (() -> Void)? = nil
    var onDeviceOrientationChange: (() -> Void)? = nil

    @State private var isDrawerOpen = false

    var body: some View {
        #if os(tvOS)
        TVFullscreenPlayerView(
            channels: channels,
            eventTitle: eventTitle,
            competitionLabel: competitionLabel,
            onSelectChannel: onSelectChannel,
            onToggleFavorite: onToggleFavorite,
            onRetry: onRetry,
            onNextChannel: onNextChannel,
            onDismiss: closeFullscreen
        )
        .onAppear {
            onPresented?()
        }
        #else
        ZStack(alignment: .trailing) {
            LiveVideoPlayerView(
                isFullscreenSurface: true,
                hasConfiguredServers: true,
                channelCount: channels.count,
                isDrawerOpen: isDrawerOpen,
                onRetry: onRetry,
                onNextChannel: onNextChannel,
                onToggleFullscreen: closeFullscreen,
                onToggleDrawer: toggleDrawer,
                onOpenSettings: closeFullscreen
            )

            if isDrawerOpen {
                LandscapeChannelDrawer(
                    channels: channels,
                    selectedChannelID: playerStore.activeChannel?.id,
                    onSelect: onSelectChannel,
                    onToggleFavorite: onToggleFavorite,
                    onClose: toggleDrawer
                )
                .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .background(Color.black.ignoresSafeArea())
        .platformStatusBarHidden()
        .onAppear {
            onPresented?()
            OrientationManager.shared.beginObservingPhysicalRotation()
            if playerStore.isFullscreen && !playerStore.isExitingFullscreen && OrientationManager.shared.allowedOrientations != .landscape {
                OrientationManager.shared.enterFullscreenLandscape()
            }
        }
        .onDisappear {
            OrientationManager.shared.endObservingPhysicalRotation()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.orientationDidChangeNotification)) { _ in
            onDeviceOrientationChange?()
        }
        #endif
    }

    private func closeFullscreen() {
        isDrawerOpen = false
        onDismiss()
    }

    private func toggleDrawer() {
        if reduceMotion {
            isDrawerOpen.toggle()
        } else {
            withAnimation(.snappy(duration: 0.25)) {
                isDrawerOpen.toggle()
            }
        }
    }
}
