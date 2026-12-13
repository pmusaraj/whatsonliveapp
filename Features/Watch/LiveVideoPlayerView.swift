import SwiftUI

struct LiveVideoPlayerView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(PlayerStore.self) private var playerStore

    let isFullscreenSurface: Bool
    var isBoundToActivePlayback: Bool = true
    var showsCompactAudioTitle: Bool = true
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
    @State private var hasRegisteredVisibleSurface = false

    private var isCompactAudioMode: Bool {
        !isFullscreenSurface
            && isBoundToActivePlayback
            && playerStore.activeChannel != nil
            && playerStore.isPlayingAudioOnly
    }

    private var shouldMountRenderView: Bool {
        guard isBoundToActivePlayback, playerStore.activeChannel != nil else { return false }
        if isFullscreenSurface {
            return playerStore.isFullscreen
        }
        return !playerStore.isFullscreen
    }

    var body: some View {
        Group {
            if isFullscreenSurface {
                playerContent
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if isCompactAudioMode {
                compactAudioPlayer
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
            syncVisibleSurfaceRegistration(isVisible: isBoundToActivePlayback)
            if isBoundToActivePlayback && playerStore.playbackState == .playing {
                scheduleControlsAutoHide()
            }
        }
        .onChange(of: isBoundToActivePlayback) {
            syncVisibleSurfaceRegistration(isVisible: isBoundToActivePlayback)
            if isBoundToActivePlayback && playerStore.playbackState == .playing {
                scheduleControlsAutoHide()
            } else if !isBoundToActivePlayback {
                hideControlsTask?.cancel()
            }
        }
        .onChange(of: playerStore.playbackState) {
            guard isBoundToActivePlayback else {
                hideControlsTask?.cancel()
                return
            }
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
            } else if isBoundToActivePlayback && playerStore.playbackState == .playing && showControls {
                scheduleControlsAutoHide()
            }
        }
        .onDisappear {
            syncVisibleSurfaceRegistration(isVisible: false)
            hideControlsTask?.cancel()
        }
    }

    private func syncVisibleSurfaceRegistration(isVisible: Bool) {
        guard isVisible != hasRegisteredVisibleSurface else { return }
        hasRegisteredVisibleSurface = isVisible
        if isVisible {
            playerStore.registerVideoSurfaceVisible()
        } else {
            playerStore.unregisterVideoSurfaceVisible()
        }
    }

    private var playerContent: some View {
        ZStack {
            Color.black
                .ignoresSafeArea(isFullscreenSurface ? .all : [])

            if isBoundToActivePlayback && playerStore.activeChannel != nil {
                if shouldMountRenderView {
                    renderSurfaceView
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
    private var renderSurfaceView: some View {
        if isFullscreenSurface {
            VideoRenderContainerView(
                renderView: playerStore.renderView,
                onAttachedToWindow: handleRenderSurfaceAttached,
                onWillDetachFromWindow: handleRenderHostDetaching
            )
            .ignoresSafeArea(.all)
        } else {
            VideoRenderContainerView(
                renderView: playerStore.renderView,
                onAttachedToWindow: handleRenderSurfaceAttached,
                onWillDetachFromWindow: handleRenderHostDetaching
            )
        }
    }

    private func handleRenderSurfaceAttached() {
        playerStore.handleRenderSurfaceAttached()
    }

    private func handleRenderHostDetaching(_ host: VideoRenderHostView) {
        playerStore.rescueRenderViewToPiPAnchorIfNeeded(from: host)
    }

    @ViewBuilder
    private var compactAudioPlayer: some View {
        if let activeChannel = playerStore.activeChannel {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    compactAudioLeadingBadge

                    VStack(alignment: .leading, spacing: 2) {
                        if showsCompactAudioTitle {
                            Text(activeChannel.channel.name)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Theme.textPrimary)
                                .lineLimit(1)
                        }

                        compactAudioStatusRow(for: activeChannel)
                    }

                    Spacer(minLength: 8)

                    compactAudioControls
                }

                if case .failed(let message, _) = playerStore.playbackState {
                    HStack(spacing: 10) {
                        Text(message)
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(2)

                        Spacer(minLength: 0)

                        Button("Retry", systemImage: "arrow.clockwise", action: onRetry)
                            .buttonStyle(.bordered)
                            .platformSmallControlSize()

                        if channelCount > 1 {
                            Button("Next Channel", systemImage: "forward.fill", action: onNextChannel)
                                .buttonStyle(.borderedProminent)
                                .platformSmallControlSize()
                        }
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background {
                // Keep the render surface attached invisibly so AVPlayer/VLC audio and PiP lifecycle continue normally.
                if shouldMountRenderView {
                    renderSurfaceView
                        .frame(width: 1, height: 1)
                        .opacity(0.01)
                        .allowsHitTesting(false)
                }
            }
            .background(Theme.surfacePrimary, in: .rect(cornerRadius: 12))
            .overlay {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(Theme.borderHairline, lineWidth: 0.75)
            }
            #if os(tvOS)
            .focusSection()
            .onPlayPauseCommand {
                playerStore.togglePlayPause()
            }
            #endif
        }
    }

    private var compactAudioLeadingBadge: some View {
        let isFailed: Bool = if case .failed = playerStore.playbackState { true } else { false }
        return ZStack {
            Circle()
                .fill(isFailed ? Theme.warningAmber.opacity(0.16) : Theme.accentBlue.opacity(0.16))
                .frame(width: 38, height: 38)

            switch playerStore.playbackState {
            case .connecting, .buffering, .reconnecting:
                ProgressView()
                    .tint(Theme.accentBlue)
            case .failed:
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.warningAmber)
            default:
                Image(systemName: "antenna.radiowaves.left.and.right")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.accentBlue)
            }
        }
    }

    @ViewBuilder
    private func compactAudioStatusRow(for activeChannel: MatchedChannel) -> some View {
        HStack(spacing: 6) {
            switch playerStore.playbackState {
            case .playing:
                Circle()
                    .fill(Theme.statusGreen)
                    .frame(width: 6, height: 6)
                Text("LIVE AUDIO")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Theme.statusGreen)
            case .paused:
                Text("Paused")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Theme.textSecondary)
            case .connecting, .buffering:
                Text("Connecting...")
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
            case .reconnecting(let attempt, let maxAttempts):
                Text("Reconnecting (\(attempt)/\(maxAttempts))...")
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
            case .failed(_, let kind):
                Text(kind.alertTitle)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Theme.warningAmber)
            case .idle:
                Text(activeChannel.serverName)
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
            }

            if let telemetry = playerStore.telemetry {
                Text("• \(telemetry.summaryPillText)")
                    .font(.caption2)
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
            } else if showsCompactAudioTitle {
                Text("• \(activeChannel.serverName)")
                    .font(.caption2)
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
            }
        }
        .lineLimit(1)
    }

    @ViewBuilder
    private var compactAudioControls: some View {
        HStack(spacing: 8) {
            #if !os(tvOS)
            if playerStore.audioTracks.count > 1 {
                Menu {
                    ForEach(playerStore.audioTracks) { track in
                        Button {
                            playerStore.selectAudioTrack(id: track.id)
                        } label: {
                            if track.isSelected {
                                Label(track.displayName, systemImage: "checkmark")
                            } else {
                                Text(track.displayName)
                            }
                        }
                    }
                } label: {
                    compactAudioIconCircle("waveform", foreground: Theme.textPrimary)
                }
                .accessibilityLabel("Audio Track")
            }

            Button {
                playerStore.toggleMute()
            } label: {
                compactAudioIconCircle(
                    playerStore.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                    foreground: Theme.textPrimary
                )
            }
            .buttonStyle(.plain)
            .accessibilityLabel(playerStore.isMuted ? "Unmute" : "Mute")

            if playerStore.playbackState == .playing || playerStore.playbackState == .paused {
                Button {
                    playerStore.togglePlayPause()
                } label: {
                    Image(systemName: playerStore.playbackState == .paused ? "play.fill" : "pause.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                        .background(Theme.accentBlue, in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(playerStore.playbackState == .paused ? "Play" : "Pause")
            }

            AirPlayRoutePickerView()
                .frame(width: 34, height: 34)
                .background(Theme.surfaceElevated, in: Circle())
                .overlay {
                    Circle()
                        .strokeBorder(Theme.borderHairline, lineWidth: 0.75)
                }
                .contentShape(Circle())
                .accessibilityLabel("AirPlay")
            #else
            if playerStore.audioTracks.count > 1 {
                Menu {
                    ForEach(playerStore.audioTracks) { track in
                        Button {
                            playerStore.selectAudioTrack(id: track.id)
                        } label: {
                            if track.isSelected {
                                Label(track.displayName, systemImage: "checkmark")
                            } else {
                                Text(track.displayName)
                            }
                        }
                    }
                } label: {
                    Image(systemName: "waveform")
                }
                .buttonStyle(.bordered)
                .accessibilityLabel("Audio Track")
            }

            if playerStore.playbackState == .playing || playerStore.playbackState == .paused {
                Button {
                    playerStore.togglePlayPause()
                } label: {
                    Label(
                        playerStore.playbackState == .paused ? "Play" : "Pause",
                        systemImage: playerStore.playbackState == .paused ? "play.fill" : "pause.fill"
                    )
                    .labelStyle(.iconOnly)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityLabel(playerStore.playbackState == .paused ? "Play" : "Pause")
            }
            #endif
        }
    }

    private func compactAudioIconCircle(_ systemImage: String, foreground: Color) -> some View {
        Image(systemName: systemImage)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(foreground)
            .frame(width: 34, height: 34)
            .background(Theme.surfaceElevated, in: Circle())
            .overlay {
                Circle()
                    .strokeBorder(Theme.borderHairline, lineWidth: 0.75)
            }
            .contentShape(Circle())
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

        case .failed(let message, let kind):
            VStack(spacing: 10) {
                Label(kind.alertTitle, systemImage: kind.symbolName)
                    .font(.subheadline)
                    .bold()
                    .foregroundStyle(Theme.warningAmber)

                Text(message)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.85))
                    .multilineTextAlignment(.center)
                    .lineLimit(3)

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
