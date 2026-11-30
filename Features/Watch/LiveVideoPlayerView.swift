import SwiftUI

struct LiveVideoPlayerView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(PlayerStore.self) private var playerStore

    let isFullscreenSurface: Bool
    let hasConfiguredServers: Bool
    let channelCount: Int
    let isDrawerOpen: Bool
    let onRetry: () -> Void
    let onNextChannel: () -> Void
    let onToggleFullscreen: () -> Void
    let onToggleDrawer: () -> Void
    let onOpenSettings: () -> Void

    @State private var showControls = true
    @State private var hideControlsTask: Task<Void, Never>?

    private var shouldMountRenderView: Bool {
        if isFullscreenSurface {
            return playerStore.isFullscreen && playerStore.activeChannel != nil
        }
        return !playerStore.isFullscreen && playerStore.activeChannel != nil
    }

    var body: some View {
        Group {
            if isFullscreenSurface {
                playerContent
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                playerContent
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .clipShape(.rect(cornerRadius: 12))
                    .overlay {
                        RoundedRectangle(cornerRadius: 12)
                            .strokeBorder(Theme.borderHairline, lineWidth: 0.5)
                    }
            }
        }
        .onAppear {
            playerStore.registerVideoSurfaceVisible()
            if playerStore.playbackState == .playing {
                scheduleControlsAutoHide()
            }
        }
        .onChange(of: playerStore.playbackState) {
            switch playerStore.playbackState {
            case .playing:
                scheduleControlsAutoHide()
            case .failed:
                hideControlsTask?.cancel()
                showControls = true
            default:
                hideControlsTask?.cancel()
            }
        }
        .onChange(of: isDrawerOpen) {
            if isDrawerOpen {
                hideControlsTask?.cancel()
            } else if playerStore.playbackState == .playing, showControls {
                scheduleControlsAutoHide()
            }
        }
        .onDisappear {
            playerStore.unregisterVideoSurfaceVisible()
            hideControlsTask?.cancel()
        }
    }

    private var playerContent: some View {
        ZStack {
            Color.black
                .ignoresSafeArea(isFullscreenSurface ? .all : [])

            if playerStore.activeChannel != nil {
                if shouldMountRenderView {
                    VideoRenderContainerView(renderView: playerStore.renderView)
                        .ignoresSafeArea(isFullscreenSurface ? .all : [])
                }

                #if os(tvOS)
                if showControls && !isDrawerOpen {
                    PlayerOverlayControlsView(
                        isFullscreenSurface: isFullscreenSurface,
                        channelCount: channelCount,
                        isDrawerOpen: isDrawerOpen,
                        onToggleFullscreen: onToggleFullscreen,
                        onToggleDrawer: onToggleDrawer,
                        onControlInteraction: resetControlsAutoHide
                    )
                    .transition(.opacity)
                } else if isFullscreenSurface && !isDrawerOpen {
                    VStack {
                        Spacer()
                        HStack {
                            Button("Show Controls", systemImage: "slider.horizontal.3", action: revealControls)
                                .labelStyle(.iconOnly)
                                .buttonStyle(.bordered)
                            Spacer()
                        }
                        .padding(24)
                    }
                }
                #else
                Color.clear
                    .contentShape(.rect)
                    .ignoresSafeArea(isFullscreenSurface ? .all : [])
                    .onTapGesture(perform: toggleControlsVisibility)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityLabel("Toggle video controls")

                if showControls && !isDrawerOpen {
                    PlayerOverlayControlsView(
                        isFullscreenSurface: isFullscreenSurface,
                        channelCount: channelCount,
                        isDrawerOpen: isDrawerOpen,
                        onToggleFullscreen: onToggleFullscreen,
                        onToggleDrawer: onToggleDrawer,
                        onControlInteraction: resetControlsAutoHide
                    )
                    .transition(.opacity)
                }
                #endif

                centerStatusOverlay
            } else if !hasConfiguredServers {
                ContentUnavailableView {
                    Label("No Server Connected", systemImage: "server.rack")
                } description: {
                    Text("Connect an Xtream server to match channels for this event.")
                } actions: {
                    Button("Open Settings", action: onOpenSettings)
                        .buttonStyle(.borderedProminent)
                        .platformSmallControlSize()
                }
            } else if channelCount > 0 {
                ContentUnavailableView {
                    Label("Select a Channel", systemImage: "play.tv")
                } description: {
                    Text("Choose a feed below to start watching.")
                }
            } else {
                ContentUnavailableView {
                    Label("No Matched Channels", systemImage: "tv.slash")
                } description: {
                    Text("No enabled channels matched this event yet.")
                }
            }
        }
        #if os(tvOS)
        .focusSection()
        .onPlayPauseCommand {
            playerStore.togglePlayPause()
        }
        .onMoveCommand { _ in
            revealControls()
        }
        #endif
    }

    @ViewBuilder
    private var centerStatusOverlay: some View {
        switch playerStore.playbackState {
        case .connecting, .buffering:
            ProgressView()
                .tint(.white)
                .padding(14)
                .background(.ultraThinMaterial, in: Circle())
                .allowsHitTesting(false)

        case .reconnecting(let attempt, let maxAttempts):
            VStack(spacing: 8) {
                ProgressView()
                    .tint(.white)
                Text("Reconnecting (\(attempt)/\(maxAttempts))...")
                    .font(.caption)
                    .foregroundStyle(.white)
            }
            .padding(14)
            .background(.ultraThinMaterial, in: .rect(cornerRadius: 12))
            .allowsHitTesting(false)

        case .failed(let message):
            VStack(spacing: 10) {
                Label("Stream Unavailable", systemImage: "exclamationmark.triangle.fill")
                    .font(.subheadline)
                    .bold()
                    .foregroundStyle(Theme.warningAmber)

                Text(message)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.85))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)

                HStack(spacing: 10) {
                    Button("Retry", systemImage: "arrow.clockwise", action: onRetry)
                        .buttonStyle(.bordered)
                        .platformSmallControlSize()
                        .tint(.white)

                    if channelCount > 1 {
                        Button("Next Channel", systemImage: "forward.fill", action: onNextChannel)
                            .buttonStyle(.borderedProminent)
                            .platformSmallControlSize()
                    }
                }
            }
            .padding(14)
            .background(Theme.surfacePrimary.opacity(0.92), in: .rect(cornerRadius: 12))
            .overlay {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(Theme.borderHairline, lineWidth: 0.5)
            }
            .padding(.horizontal, 20)

        case .idle, .playing, .paused:
            EmptyView()
        }
    }

    private func revealControls() {
        if !showControls {
            if reduceMotion {
                showControls = true
            } else {
                withAnimation(.easeInOut(duration: 0.2)) {
                    showControls = true
                }
            }
        }
        if playerStore.playbackState == .playing {
            scheduleControlsAutoHide()
        }
    }

    private func toggleControlsVisibility() {
        let next = !showControls
        if reduceMotion {
            showControls = next
        } else {
            withAnimation(.easeInOut(duration: 0.2)) {
                showControls = next
            }
        }
        if next && playerStore.playbackState == .playing {
            scheduleControlsAutoHide()
        } else {
            hideControlsTask?.cancel()
        }
    }

    private func resetControlsAutoHide() {
        guard showControls, playerStore.playbackState == .playing, !isDrawerOpen else { return }
        scheduleControlsAutoHide()
    }

    private func scheduleControlsAutoHide() {
        hideControlsTask?.cancel()
        #if os(tvOS)
        let autoHideDelay: Duration = .seconds(5)
        #else
        let autoHideDelay: Duration = .seconds(4.5)
        #endif
        hideControlsTask = Task {
            try? await Task.sleep(for: autoHideDelay)
            guard !Task.isCancelled, playerStore.playbackState == .playing, !isDrawerOpen else { return }
            if reduceMotion {
                showControls = false
            } else {
                withAnimation(.easeInOut(duration: 0.25)) {
                    showControls = false
                }
            }
        }
    }
}
