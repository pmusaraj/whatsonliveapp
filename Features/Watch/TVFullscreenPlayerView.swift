#if os(tvOS)
import SwiftData
import SwiftUI

struct TVFullscreenPlayerView: View {
    private enum TVPlayerFocus: Hashable {
        case videoCanvas
        case channelsButton
        case prevButton
        case playPauseButton
        case nextButton
        case aspectButton
        case audioButton
        case favoriteButton
        case exitButton
        case retryButton
        case failedNextButton
        case drawerCloseButton
        case drawerChannel(String)
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.modelContext) private var modelContext
    @Environment(AppStore.self) private var appStore
    @Environment(ServerStore.self) private var serverStore
    @Environment(SportsGridStore.self) private var sportsGridStore
    @Environment(PlayerStore.self) private var playerStore

    let channels: [MatchedChannel]
    var eventTitle: String? = nil
    var competitionLabel: String? = nil
    let onSelectChannel: (MatchedChannel) -> Void
    let onToggleFavorite: (MatchedChannel) -> Void
    let onRetry: () -> Void
    let onNextChannel: () -> Void
    let onDismiss: () -> Void

    @State private var showHUD = false
    @State private var showZapBanner = true
    @State private var isDrawerOpen = false
    @State private var liveProgramsByChannelID: [String: LiveProgramSummary] = [:]
    @State private var epgRefreshTick = 0
    @State private var hideHUDTask: Task<Void, Never>?
    @State private var hideBannerTask: Task<Void, Never>?
    @FocusState private var focusTarget: TVPlayerFocus?

    private var drawerEPGTrigger: String {
        let ids = channels.map(\.channel.id).joined(separator: ",")
        return "\(ids)|\(serverStore.epgRevision)|\(sportsGridStore.matchRevision)|\(isDrawerOpen)|\(epgRefreshTick)"
    }

    private var activeIndex: Int? {
        guard let activeID = playerStore.activeChannel?.id else { return nil }
        return channels.firstIndex(where: { $0.id == activeID })
    }

    private var isPlaybackFailed: Bool {
        if case .failed = playerStore.playbackState {
            return true
        }
        return false
    }

    var body: some View {
        ZStack {
            Color.black
                .ignoresSafeArea()

            if playerStore.isFullscreen && playerStore.activeChannel != nil {
                VideoRenderContainerView(
                    renderView: playerStore.renderView,
                    onAttachedToWindow: { playerStore.handleRenderSurfaceAttached() }
                )
                .ignoresSafeArea()
            }

            if !showHUD && !isDrawerOpen && !isPlaybackFailed {
                Button(action: revealHUD) {
                    Color.clear
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(.rect)
                }
                .buttonStyle(TVInvisibleButtonStyle())
                .focused($focusTarget, equals: .videoCanvas)
                .onMoveCommand(perform: handleCanvasMove)
                .accessibilityLabel("Show playback controls")
            }

            centerStatusOverlay

            if !isDrawerOpen {
                VStack(spacing: 0) {
                    if showZapBanner || showHUD {
                        topZapBanner
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }

                    Spacer()

                    if showHUD {
                        bottomHUDBar
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .padding(.horizontal, 48)
                .padding(.vertical, 36)
                .ignoresSafeArea(edges: .horizontal)
            }

            if isDrawerOpen {
                HStack(spacing: 0) {
                    Spacer()
                    channelSwitcherDrawer
                }
                .padding(.vertical, 28)
                .padding(.trailing, 32)
                .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                guard !Task.isCancelled else { break }
                epgRefreshTick &+= 1
            }
        }
        .task(id: drawerEPGTrigger) {
            await resolveDrawerLivePrograms()
        }
        .onAppear {
            playerStore.registerVideoSurfaceVisible()
            if isPlaybackFailed {
                focusFailureControl()
            } else {
                focusTarget = .videoCanvas
            }
            triggerZapBanner()
        }
        .onDisappear {
            playerStore.unregisterVideoSurfaceVisible()
            hideHUDTask?.cancel()
            hideBannerTask?.cancel()
        }
        .onChange(of: playerStore.activeChannel?.id) {
            triggerZapBanner()
        }
        .onChange(of: playerStore.playbackState) {
            if isPlaybackFailed {
                hideHUDTask?.cancel()
                showHUD = false
                if !isDrawerOpen {
                    focusFailureControl()
                }
            } else if playerStore.playbackState == .playing {
                if showHUD && !isDrawerOpen {
                    scheduleHUDAutoHide()
                } else if !isDrawerOpen {
                    focusTarget = .videoCanvas
                }
            }
        }
        .onChange(of: focusTarget) {
            if showHUD && !isDrawerOpen {
                scheduleHUDAutoHide()
            }
        }
        .onPlayPauseCommand {
            playerStore.togglePlayPause()
            triggerZapBanner()
        }
        .onExitCommand {
            if isDrawerOpen {
                closeDrawer()
            } else if showHUD {
                hideHUD()
            } else {
                onDismiss()
            }
        }
    }

    private var topZapBanner: some View {
        HStack(spacing: 16) {
            if let active = playerStore.activeChannel {
                ChannelLogoBadge(
                    iconURL: active.channel.iconURL,
                    channelName: active.channel.normalizedName,
                    serverColorToken: active.serverColorToken,
                    size: 52
                )

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 10) {
                        Text(active.channel.name)
                            .font(.headline)
                            .foregroundStyle(.white)
                            .lineLimit(1)

                        if let idx = activeIndex, channels.count > 1 {
                            Text("\(idx + 1) / \(channels.count)")
                                .font(.caption)
                                .monospacedDigit()
                                .foregroundStyle(.white.opacity(0.75))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 3)
                                .background(.white.opacity(0.14), in: Capsule())
                        }
                    }

                    HStack(spacing: 8) {
                        let liveProgram = liveProgramsByChannelID[active.channel.id]?.title
                            .trimmingCharacters(in: .whitespacesAndNewlines)
                        let bannerSubtitle: String? = if let eventTitle, !eventTitle.isEmpty {
                            eventTitle
                        } else if let liveProgram, !liveProgram.isEmpty {
                            liveProgram
                        } else if let competitionLabel, !competitionLabel.isEmpty {
                            competitionLabel
                        } else {
                            nil
                        }

                        if let bannerSubtitle {
                            Text(bannerSubtitle)
                                .font(.callout)
                                .foregroundStyle(.white.opacity(0.85))
                                .lineLimit(1)

                            Text("•")
                                .foregroundStyle(.white.opacity(0.45))
                        }

                        Text(active.serverName)
                            .font(.callout)
                            .foregroundStyle(.white.opacity(0.7))
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 16)

                HStack(spacing: 8) {
                    if let telemetry = playerStore.telemetry,
                       telemetry.width > 0 || telemetry.fps > 1 {
                        TagPillView(
                            title: telemetryBadgeText(telemetry),
                            tint: Theme.statusGreen,
                            background: Theme.statusGreen.opacity(0.18)
                        )
                    }
                    if active.channel.region != .other {
                        TagPillView(title: active.channel.region.shortLabel)
                    }
                    if let res = active.channel.resolutionTier.badgeLabel {
                        TagPillView(title: res)
                    }
                    if let fps = active.channel.fpsHint {
                        TagPillView(title: "\(fps)fps")
                    }
                    if active.channel.isRaw {
                        TagPillView(title: "RAW")
                    }

                    if !showHUD && channels.count > 1 {
                        Text("◀ ▶ Channel  •  ▲ List  •  ▼ Controls")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.75))
                            .padding(.leading, 8)
                    }
                }
            }
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 16)
        .background(.ultraThinMaterial, in: .rect(cornerRadius: 18))
        .overlay {
            RoundedRectangle(cornerRadius: 18)
                .strokeBorder(.white.opacity(0.14), lineWidth: 0.75)
        }
        .allowsHitTesting(false)
    }

    private var bottomHUDBar: some View {
        HStack(spacing: 14) {
            if channels.count > 1 {
                TVHUDButton(
                    title: "Channels",
                    systemImage: "list.bullet",
                    action: openDrawer
                )
                .focused($focusTarget, equals: .channelsButton)

                TVHUDButton(
                    title: "Prev",
                    systemImage: "backward.end.fill",
                    action: { zapByOffset(-1) }
                )
                .focused($focusTarget, equals: .prevButton)
            }

            TVHUDButton(
                title: playerStore.playbackState == .paused ? "Play" : "Pause",
                systemImage: playerStore.playbackState == .paused ? "play.fill" : "pause.fill",
                action: playerStore.togglePlayPause
            )
            .focused($focusTarget, equals: .playPauseButton)

            if channels.count > 1 {
                TVHUDButton(
                    title: "Next",
                    systemImage: "forward.end.fill",
                    action: { zapByOffset(1) }
                )
                .focused($focusTarget, equals: .nextButton)
            }

            TVHUDButton(
                title: playerStore.isAspectFill ? "Fit" : "Fill",
                systemImage: playerStore.isAspectFill ? "rectangle.arrowtriangle.2.inward" : "rectangle.arrowtriangle.2.outward",
                action: playerStore.toggleAspectFill
            )
            .focused($focusTarget, equals: .aspectButton)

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
                    Label("Audio", systemImage: "waveform")
                        .font(.callout)
                        .fontWeight(.semibold)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.bordered)
                .focused($focusTarget, equals: .audioButton)
            }

            if let active = playerStore.activeChannel {
                TVHUDButton(
                    title: active.channel.isFavorite ? "Favorited" : "Favorite",
                    systemImage: active.channel.isFavorite ? "star.fill" : "star",
                    tint: active.channel.isFavorite ? Theme.warningAmber : nil,
                    action: { onToggleFavorite(active) }
                )
                .focused($focusTarget, equals: .favoriteButton)
            }

            TVHUDButton(
                title: "Exit",
                systemImage: "arrow.down.right.and.arrow.up.left",
                action: onDismiss
            )
            .focused($focusTarget, equals: .exitButton)
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 16)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay {
            Capsule()
                .strokeBorder(.white.opacity(0.16), lineWidth: 0.75)
        }
        .focusSection()
    }

    private var channelSwitcherDrawer: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Text("Channels")
                    .font(.headline)
                    .foregroundStyle(.white)

                Text("\(channels.count)")
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.75))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(.white.opacity(0.12), in: Capsule())

                Spacer()

                TVOverlayCloseButton(action: closeDrawer)
                    .focused($focusTarget, equals: .drawerCloseButton)
            }
            .padding(.horizontal, 24)
            .padding(.top, 24)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 10) {
                        ForEach(channels) { matched in
                            let isSelected = matched.id == playerStore.activeChannel?.id
                            TVOverlayChannelRow(
                                matched: matched,
                                isSelected: isSelected,
                                isRecentlyFailed: playerStore.healthTracker.isRecentlyFailed(matched.channel.id),
                                currentProgramTitle: liveProgramsByChannelID[matched.channel.id]?.title,
                                onSelect: {
                                    if isSelected {
                                        closeDrawer()
                                    } else {
                                        onSelectChannel(matched)
                                    }
                                },
                                onToggleFavorite: {
                                    onToggleFavorite(matched)
                                }
                            )
                            .id(matched.id)
                            .focused($focusTarget, equals: .drawerChannel(matched.id))
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 4)
                    .padding(.bottom, 22)
                }
                .task {
                    guard let targetID = playerStore.activeChannel?.id ?? channels.first?.id,
                          !targetID.isEmpty else {
                        return
                    }
                    proxy.scrollTo(targetID, anchor: .center)
                    focusTarget = .drawerChannel(targetID)
                    await Task.yield()
                    guard !Task.isCancelled, isDrawerOpen else { return }
                    proxy.scrollTo(targetID, anchor: .center)
                    focusTarget = .drawerChannel(targetID)
                }
            }
        }
        .frame(width: 560)
        .frame(maxHeight: .infinity)
        .glassEffect(.regular.tint(.black.opacity(0.16)), in: .rect(cornerRadius: 28))
        .focusSection()
        .defaultFocus(
            $focusTarget,
            .drawerChannel(playerStore.activeChannel?.id ?? channels.first?.id ?? "")
        )
    }

    @ViewBuilder
    private var centerStatusOverlay: some View {
        Group {
            switch playerStore.playbackState {
            case .connecting, .buffering:
                ProgressView()
                    .tint(.white)
                    .padding(22)
                    .background(.ultraThinMaterial, in: Circle())
                    .allowsHitTesting(false)

            case .reconnecting(let attempt, let maxAttempts):
                VStack(spacing: 10) {
                    ProgressView()
                        .tint(.white)
                    Text("Reconnecting (\(attempt)/\(maxAttempts))...")
                        .font(.callout)
                        .foregroundStyle(.white)
                }
                .padding(22)
                .background(.ultraThinMaterial, in: .rect(cornerRadius: 16))
                .allowsHitTesting(false)

            case .failed(let message, let kind):
                if isDrawerOpen {
                    VStack(spacing: 10) {
                        Label(kind.alertTitle, systemImage: kind.symbolName)
                            .font(.headline)
                            .foregroundStyle(Theme.warningAmber)

                        Text(message)
                            .font(.callout)
                            .foregroundStyle(.white.opacity(0.85))
                            .multilineTextAlignment(.center)
                            .lineLimit(3)
                    }
                    .padding(.horizontal, 24)
                    .padding(.vertical, 20)
                    .glassEffect(.regular.tint(.black.opacity(0.24)), in: .rect(cornerRadius: 20))
                    .padding(.horizontal, 48)
                    .allowsHitTesting(false)
                } else {
                    VStack(spacing: 16) {
                        Label(kind.alertTitle, systemImage: kind.symbolName)
                            .font(.title3)
                            .bold()
                            .foregroundStyle(Theme.warningAmber)

                        Text(message)
                            .font(.callout)
                            .foregroundStyle(.white.opacity(0.85))
                            .multilineTextAlignment(.center)
                            .lineLimit(3)

                        HStack(spacing: 16) {
                            Button("Retry", systemImage: "arrow.clockwise", action: onRetry)
                                .buttonStyle(.bordered)
                                .focused($focusTarget, equals: .retryButton)

                            if channels.count > 1 {
                                Button("Next Channel", systemImage: "forward.fill", action: onNextChannel)
                                    .buttonStyle(.borderedProminent)
                                    .focused($focusTarget, equals: .failedNextButton)

                                Button("Channels", systemImage: "list.bullet", action: openDrawer)
                                    .buttonStyle(.bordered)
                            }

                            Button("Exit", systemImage: "xmark", action: onDismiss)
                                .buttonStyle(.bordered)
                        }
                        .focusSection()
                    }
                    .padding(28)
                    .background(Theme.surfacePrimary.opacity(0.94), in: .rect(cornerRadius: 20))
                    .overlay {
                        RoundedRectangle(cornerRadius: 20)
                            .strokeBorder(Theme.borderHairline, lineWidth: 1)
                    }
                    .padding(.horizontal, 80)
                }

            case .idle, .playing, .paused:
                EmptyView()
            }
        }
        .padding(.trailing, isDrawerOpen ? 580 : 0)
    }

    private func handleCanvasMove(_ direction: MoveCommandDirection) {
        switch direction {
        case .left:
            if channels.count > 1 {
                zapByOffset(-1)
            } else {
                triggerZapBanner()
            }
        case .right:
            if channels.count > 1 {
                zapByOffset(1)
            } else {
                triggerZapBanner()
            }
        case .up:
            if channels.count > 1 {
                openDrawer()
            } else {
                revealHUD()
            }
        case .down:
            revealHUD()
        @unknown default:
            revealHUD()
        }
    }

    private func zapByOffset(_ delta: Int) {
        guard !channels.isEmpty else { return }
        let current = activeIndex ?? 0
        let count = channels.count
        let nextIndex = ((current + delta) % count + count) % count
        let nextChannel = channels[nextIndex]
        onSelectChannel(nextChannel)
        triggerZapBanner()
    }

    private func revealHUD() {
        hideBannerTask?.cancel()
        if reduceMotion {
            showHUD = true
            showZapBanner = true
        } else {
            withAnimation(.easeInOut(duration: 0.2)) {
                showHUD = true
                showZapBanner = true
            }
        }
        focusTarget = channels.count > 1 ? .channelsButton : .playPauseButton
        scheduleHUDAutoHide()
    }

    private func hideHUD() {
        hideHUDTask?.cancel()
        if reduceMotion {
            showHUD = false
        } else {
            withAnimation(.easeInOut(duration: 0.2)) {
                showHUD = false
            }
        }
        if isPlaybackFailed {
            focusFailureControl()
        } else if !isDrawerOpen {
            focusTarget = .videoCanvas
        }
        scheduleZapBannerAutoHide()
    }

    private func openDrawer() {
        hideHUDTask?.cancel()
        hideBannerTask?.cancel()
        let activeID = playerStore.activeChannel?.id ?? channels.first?.id ?? ""
        if reduceMotion {
            showHUD = false
            isDrawerOpen = true
        } else {
            withAnimation(.snappy(duration: 0.25)) {
                showHUD = false
                isDrawerOpen = true
            }
        }
        if !activeID.isEmpty {
            focusTarget = .drawerChannel(activeID)
        }
    }

    private func closeDrawer() {
        if reduceMotion {
            isDrawerOpen = false
        } else {
            withAnimation(.snappy(duration: 0.25)) {
                isDrawerOpen = false
            }
        }
        if isPlaybackFailed {
            focusFailureControl()
        } else {
            focusTarget = .videoCanvas
        }
        triggerZapBanner()
    }

    private func focusFailureControl() {
        focusTarget = channels.count > 1 ? .failedNextButton : .retryButton
    }

    private func triggerZapBanner() {
        hideBannerTask?.cancel()
        if !showZapBanner {
            if reduceMotion {
                showZapBanner = true
            } else {
                withAnimation(.easeInOut(duration: 0.2)) {
                    showZapBanner = true
                }
            }
        }
        if !showHUD {
            scheduleZapBannerAutoHide()
        }
    }

    private func scheduleZapBannerAutoHide() {
        hideBannerTask?.cancel()
        hideBannerTask = Task {
            try? await Task.sleep(for: .seconds(3.5))
            guard !Task.isCancelled, !showHUD, !isDrawerOpen else { return }
            if reduceMotion {
                showZapBanner = false
            } else {
                withAnimation(.easeInOut(duration: 0.25)) {
                    showZapBanner = false
                }
            }
        }
    }

    private func scheduleHUDAutoHide() {
        hideHUDTask?.cancel()
        hideHUDTask = Task {
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled, showHUD, !isDrawerOpen, playerStore.playbackState == .playing else { return }
            if reduceMotion {
                showHUD = false
                showZapBanner = false
            } else {
                withAnimation(.easeInOut(duration: 0.25)) {
                    showHUD = false
                    showZapBanner = false
                }
            }
            focusTarget = .videoCanvas
        }
    }

    private func resolveDrawerLivePrograms() async {
        guard !channels.isEmpty else {
            liveProgramsByChannelID = [:]
            return
        }
        let now = Date.now
        if modelContext.hasChanges {
            try? modelContext.save()
        }
        let localEPGByKey = await LiveEPGResolver.fetchLiveLocalEPGByKeyAsync(
            from: modelContext.container,
            at: now
        )
        guard !Task.isCancelled else { return }

        let liveEventsByChannelID = LiveEPGResolver.liveSportsEventsByChannelID(
            events: sportsGridStore.events,
            matchedChannelsByEventID: sportsGridStore.matchedChannelsByEventID,
            at: now
        )
        let initial = await LiveEPGResolver.resolveCurrentProgramsAsync(
            for: channels,
            localEPGByKey: localEPGByKey,
            heyWhatsOnSchedules: sportsGridStore.heyWhatsOnChannelSchedules,
            liveEventsByChannelID: liveEventsByChannelID,
            at: now
        )
        guard !Task.isCancelled else { return }
        liveProgramsByChannelID = initial

        let hasUnmatched = channels.contains { initial[$0.channel.id] == nil }
        if hasUnmatched && sportsGridStore.heyWhatsOnChannelSchedules.isEmpty {
            let targetRegions = LiveEPGResolver.targetRegions(
                for: channels.map(\.channel.region),
                preferredRegions: appStore.preferredRegions
            )
            let schedules = await sportsGridStore.loadChannelSchedules(for: targetRegions)
            guard !Task.isCancelled, !schedules.isEmpty else { return }
            let updated = await LiveEPGResolver.resolveCurrentProgramsAsync(
                for: channels,
                localEPGByKey: localEPGByKey,
                heyWhatsOnSchedules: schedules,
                liveEventsByChannelID: liveEventsByChannelID,
                at: Date.now
            )
            guard !Task.isCancelled else { return }
            liveProgramsByChannelID = updated
        }
    }

    private func telemetryBadgeText(_ telemetry: StreamTelemetry) -> String {
        if let kbps = telemetry.videoBitrateKbps, kbps > 0 {
            if kbps >= 1000 {
                let mbps = String(format: "%.1f", Double(kbps) / 1000.0)
                return "\(telemetry.summaryPillText) • \(mbps) Mbps"
            }
            return "\(telemetry.summaryPillText) • \(kbps) kbps"
        }
        return telemetry.summaryPillText
    }
}

private struct TVHUDButton: View {
    @Environment(\.isFocused) private var isFocused

    let title: String
    let systemImage: String
    var tint: Color? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.callout)
                .fontWeight(.semibold)
                .foregroundStyle(isFocused ? Theme.canvasBackground : (tint ?? .white))
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .background(
                    isFocused ? AnyShapeStyle(Color.white) : AnyShapeStyle(.white.opacity(0.14)),
                    in: Capsule()
                )
        }
        .buttonStyle(TVHUDButtonStyle())
    }
}

private struct TVHUDButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        HUDContainer(configuration: configuration)
    }

    private struct HUDContainer: View {
        @Environment(\.isFocused) private var isFocused
        let configuration: Configuration

        var body: some View {
            configuration.label
                .scaleEffect(configuration.isPressed ? 0.95 : (isFocused ? 1.08 : 1.0))
                .animation(.snappy(duration: 0.15), value: isFocused)
                .animation(.snappy(duration: 0.12), value: configuration.isPressed)
        }
    }
}

private struct TVOverlayCloseButton: View {
    let action: () -> Void

    var body: some View {
        Button("Close", systemImage: "xmark", action: action)
            .labelStyle(.iconOnly)
            .buttonStyle(TVOverlayCloseButtonStyle())
    }
}

private struct TVOverlayCloseButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        CloseButtonContainer(configuration: configuration)
    }

    private struct CloseButtonContainer: View {
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.isFocused) private var isFocused
        let configuration: Configuration

        var body: some View {
            let scale: Double = if reduceMotion {
                1.0
            } else if configuration.isPressed {
                0.94
            } else if isFocused {
                1.08
            } else {
                1.0
            }

            configuration.label
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(isFocused ? Color.white : Color.white.opacity(0.85))
                .frame(width: 44, height: 44)
                .background(
                    Circle().fill(Color.white.opacity(isFocused ? 0.30 : 0.12))
                )
                .scaleEffect(scale)
                .shadow(color: isFocused ? .black.opacity(0.28) : .clear, radius: 10, y: 4)
                .animation(reduceMotion ? nil : .snappy(duration: 0.15), value: isFocused)
                .animation(reduceMotion ? nil : .snappy(duration: 0.12), value: configuration.isPressed)
        }
    }
}

private struct TVInvisibleButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
    }
}
#endif
