import SwiftUI

struct FullscreenPlaybackPresentationModifier: ViewModifier {
    @Environment(PlayerStore.self) private var playerStore

    @Bindable var controller: FullscreenPresentationController
    var ownsActivePlayback: Bool = true
    let channels: [MatchedChannel]
    var eventTitle: String? = nil
    var competitionLabel: String? = nil
    let onSelectChannel: (MatchedChannel) -> Void
    let onToggleFavorite: (MatchedChannel) -> Void
    let onRetry: () -> Void
    let onNextChannel: () -> Void

    func body(content: Content) -> some View {
        #if os(tvOS)
        baseContent(content)
        #else
        baseContent(content)
            .onReceive(NotificationCenter.default.publisher(for: UIDevice.orientationDidChangeNotification)) { _ in
                if ownsActivePlayback && !controller.isFullscreenPresented {
                    controller.handleDeviceOrientationChange(playerStore: playerStore)
                }
            }
        #endif
    }

    private func baseContent(_ content: Content) -> some View {
        content
            .onAppear {
                controller.handleHostAppear()
            }
            .onChange(of: playerStore.isFullscreen) {
                controller.syncExternalFullscreenChange(playerStore: playerStore)
            }
            .onDisappear {
                controller.handleHostDisappear(
                    playerStore: playerStore,
                    ownsActivePlayback: ownsActivePlayback
                )
            }
            .fullScreenCover(
                isPresented: $controller.isFullscreenPresented,
                onDismiss: { controller.handleFullscreenDismiss(playerStore: playerStore) }
            ) {
                FullscreenPlayerView(
                    channels: channels,
                    eventTitle: eventTitle,
                    competitionLabel: competitionLabel,
                    onSelectChannel: onSelectChannel,
                    onToggleFavorite: onToggleFavorite,
                    onRetry: onRetry,
                    onNextChannel: onNextChannel,
                    onDismiss: { controller.exitFullscreen(playerStore: playerStore, isManual: true) },
                    onPresented: { controller.handleFullscreenPresented(playerStore: playerStore) },
                    onDeviceOrientationChange: {
                        #if !os(tvOS)
                        controller.handleDeviceOrientationChange(playerStore: playerStore)
                        #endif
                    }
                )
            }
    }
}

extension View {
    func fullscreenPlaybackPresentation(
        controller: FullscreenPresentationController,
        ownsActivePlayback: Bool = true,
        channels: [MatchedChannel],
        eventTitle: String? = nil,
        competitionLabel: String? = nil,
        onSelectChannel: @escaping (MatchedChannel) -> Void,
        onToggleFavorite: @escaping (MatchedChannel) -> Void,
        onRetry: @escaping () -> Void,
        onNextChannel: @escaping () -> Void
    ) -> some View {
        modifier(
            FullscreenPlaybackPresentationModifier(
                controller: controller,
                ownsActivePlayback: ownsActivePlayback,
                channels: channels,
                eventTitle: eventTitle,
                competitionLabel: competitionLabel,
                onSelectChannel: onSelectChannel,
                onToggleFavorite: onToggleFavorite,
                onRetry: onRetry,
                onNextChannel: onNextChannel
            )
        )
    }
}
