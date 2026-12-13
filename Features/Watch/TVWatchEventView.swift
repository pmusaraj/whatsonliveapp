#if os(tvOS)
import SwiftUI

struct TVWatchEventView: View {
    private enum FocusArea: Hashable {
        case videoPreview
        case fullscreenButton
        case channel(String)
    }

    @Environment(PlayerStore.self) private var playerStore
    @Environment(SportsGridStore.self) private var sportsGridStore

    let event: SportsEvent
    let matchedChannels: [MatchedChannel]
    let selectedChannel: MatchedChannel?
    let hasConfiguredServers: Bool
    let isFullscreenPresented: Bool
    let now: Date
    let onSelectChannel: (MatchedChannel) -> Void
    let onToggleFavorite: (MatchedChannel) -> Void
    let onRetry: () -> Void
    let onNextChannel: () -> Void
    let onToggleFullscreen: () -> Void
    let onOpenSettings: () -> Void

    @State private var activeFilter: WatchChannelFilter = .all
    @FocusState private var focusArea: FocusArea?

    private var availableFilters: [WatchChannelFilter] {
        var filters: [WatchChannelFilter] = [.all]
        if matchedChannels.contains(where: { $0.channel.resolutionTier == .uhd4K }) {
            filters.append(.uhd4K)
        }
        if matchedChannels.contains(where: { ($0.channel.fpsHint ?? 0) >= 50 }) {
            filters.append(.highFPS)
        }
        if matchedChannels.contains(where: { $0.matchTier == .eventNameMatch || $0.channel.isEventChannel }) {
            filters.append(.eventFeeds)
        }
        return filters
    }

    private var filteredChannels: [MatchedChannel] {
        matchedChannels.filter { activeFilter.matches($0) }
    }

    private var isPlaybackFailed: Bool {
        if case .failed = playerStore.playbackState {
            return true
        }
        return false
    }

    var body: some View {
        HStack(alignment: .top, spacing: 36) {
            leftColumn
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .focusSection()

            rightChannelColumn
                .frame(width: 560)
                .frame(maxHeight: .infinity, alignment: .top)
                .background(Theme.surfacePrimary.opacity(0.6), in: .rect(cornerRadius: Theme.cardCornerRadius))
                .overlay {
                    RoundedRectangle(cornerRadius: Theme.cardCornerRadius)
                        .strokeBorder(Theme.borderHairline, lineWidth: 0.75)
                }
                .focusSection()
        }
        .padding(.horizontal, Theme.screenPadding)
        .padding(.vertical, 28)
        .background(Theme.canvasBackground)
        .defaultFocus($focusArea, .videoPreview)
        .onAppear {
            playerStore.registerVideoSurfaceVisible()
            if !isFullscreenPresented {
                focusArea = .videoPreview
            }
        }
        .onDisappear {
            playerStore.unregisterVideoSurfaceVisible()
        }
        .onChange(of: isFullscreenPresented) {
            if !isFullscreenPresented {
                focusArea = .videoPreview
            }
        }
        .onPlayPauseCommand {
            playerStore.togglePlayPause()
        }
    }

    private var leftColumn: some View {
        VStack(alignment: .leading, spacing: 20) {
            Button(action: handlePreviewPrimaryAction) {
                previewSurface
            }
            .buttonStyle(TVVideoPreviewButtonStyle())
            .focused($focusArea, equals: .videoPreview)

            actionStrip
                .focusSection()

            eventInfoHeader
        }
    }

    private var previewSurface: some View {
        Group {
            if playerStore.isPlayingAudioOnly, let active = playerStore.activeChannel {
                audioPreviewSurface(active: active)
            } else {
                videoPreviewSurface
            }
        }
    }

    private func audioPreviewSurface(active: MatchedChannel) -> some View {
        HStack(spacing: 18) {
            ZStack {
                Circle()
                    .fill(isPlaybackFailed ? Theme.warningAmber.opacity(0.18) : Theme.accentBlue.opacity(0.18))
                    .frame(width: 56, height: 56)

                switch playerStore.playbackState {
                case .connecting, .buffering, .reconnecting:
                    ProgressView()
                        .tint(Theme.accentBlue)
                case .failed:
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.title3)
                        .foregroundStyle(Theme.warningAmber)
                default:
                    Image(systemName: "antenna.radiowaves.left.and.right")
                        .font(.title3)
                        .foregroundStyle(Theme.accentBlue)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(active.channel.name)
                    .font(.callout)
                    .bold()
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)

                HStack(spacing: 8) {
                    switch playerStore.playbackState {
                    case .playing:
                        Circle()
                            .fill(Theme.statusGreen)
                            .frame(width: 8, height: 8)
                        Text("LIVE AUDIO")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.statusGreen)
                    case .paused:
                        Text("Paused")
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)
                    case .connecting, .buffering:
                        Text("Connecting...")
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)
                    case .reconnecting(let attempt, let maxAttempts):
                        Text("Reconnecting (\(attempt)/\(maxAttempts))...")
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)
                    case .failed(let message, _):
                        Text(message)
                            .font(.caption)
                            .foregroundStyle(Theme.warningAmber)
                            .lineLimit(1)
                    case .idle:
                        Text(active.serverName)
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)
                    }

                    Text("• \(active.serverName)")
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)

                    if let telemetry = playerStore.telemetry {
                        TagPillView(
                            title: telemetry.summaryPillText,
                            tint: Theme.statusGreen,
                            background: Theme.statusGreen.opacity(0.2)
                        )
                    }
                }
            }

            Spacer(minLength: 16)

            Label(
                playerStore.playbackState == .paused ? "Play" : "Pause",
                systemImage: playerStore.playbackState == .paused ? "play.fill" : "pause.fill"
            )
            .font(.callout)
            .bold()
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .background(Theme.accentBlue.opacity(0.92), in: Capsule())
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 22)
        .frame(maxWidth: .infinity)
        .background {
            if !playerStore.isFullscreen {
                VideoRenderContainerView(
                    renderView: playerStore.renderView,
                    onAttachedToWindow: { playerStore.handleRenderSurfaceAttached() }
                )
                .frame(width: 1, height: 1)
                .opacity(0.01)
                .allowsHitTesting(false)
            }
        }
        .background(Theme.surfacePrimary, in: .rect(cornerRadius: Theme.cardCornerRadius))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.cardCornerRadius)
                .strokeBorder(Theme.borderHairline, lineWidth: 1)
        }
    }

    private var videoPreviewSurface: some View {
        ZStack {
            Color.black

            if playerStore.activeChannel != nil {
                if !playerStore.isFullscreen {
                    VideoRenderContainerView(
                        renderView: playerStore.renderView,
                        onAttachedToWindow: { playerStore.handleRenderSurfaceAttached() }
                    )
                }

                previewStatusOverlay

                VStack {
                    Spacer()

                    HStack(spacing: 16) {
                        if let active = playerStore.activeChannel {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(active.channel.name)
                                    .font(.callout)
                                    .bold()
                                    .foregroundStyle(.white)
                                    .lineLimit(1)

                                HStack(spacing: 8) {
                                    Text(active.serverName)
                                        .font(.caption)
                                        .foregroundStyle(.white.opacity(0.75))
                                        .lineLimit(1)

                                    if let telemetry = playerStore.telemetry,
                                       telemetry.width > 0 || telemetry.fps > 1 {
                                        TagPillView(
                                            title: telemetry.summaryPillText,
                                            tint: Theme.statusGreen,
                                            background: Theme.statusGreen.opacity(0.2)
                                        )
                                    }
                                }
                            }
                        }

                        Spacer()

                        Label("Fullscreen", systemImage: "arrow.up.left.and.arrow.down.right")
                            .font(.callout)
                            .bold()
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 9)
                            .background(Theme.accentBlue.opacity(0.92), in: Capsule())
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 16)
                    .background(
                        LinearGradient(
                            colors: [.clear, .black.opacity(0.8)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                }
            } else if !hasConfiguredServers {
                ContentUnavailableView {
                    Label("No Server Connected", systemImage: "server.rack")
                } description: {
                    Text("Select to open Settings and connect an Xtream server.")
                }
            } else if matchedChannels.isEmpty && sportsGridStore.isResolvingChannels(for: event.id) {
                ProgressView()
                    .tint(.white)
            } else if !matchedChannels.isEmpty {
                ContentUnavailableView {
                    Label("Select a Channel", systemImage: "play.tv")
                } description: {
                    Text("Choose a feed on the right or press Select to start watching.")
                }
            } else {
                ContentUnavailableView {
                    Label("No Matched Channels", systemImage: "tv.slash")
                } description: {
                    Text("No enabled channels matched this event yet.")
                }
            }
        }
        .aspectRatio(16 / 9, contentMode: .fit)
        .frame(maxWidth: .infinity, maxHeight: 610)
        .clipShape(.rect(cornerRadius: Theme.cardCornerRadius))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.cardCornerRadius)
                .strokeBorder(Theme.borderHairline, lineWidth: 1)
        }
    }

    @ViewBuilder
    private var previewStatusOverlay: some View {
        switch playerStore.playbackState {
        case .connecting, .buffering:
            ProgressView()
                .tint(.white)
                .padding(20)
                .background(.ultraThinMaterial, in: Circle())

        case .reconnecting(let attempt, let maxAttempts):
            VStack(spacing: 10) {
                ProgressView()
                    .tint(.white)
                Text("Reconnecting (\(attempt)/\(maxAttempts))...")
                    .font(.callout)
                    .foregroundStyle(.white)
            }
            .padding(18)
            .background(.ultraThinMaterial, in: .rect(cornerRadius: 14))

        case .failed(let message, let kind):
            VStack(spacing: 8) {
                Label(kind.alertTitle, systemImage: kind.symbolName)
                    .font(.headline)
                    .foregroundStyle(Theme.warningAmber)

                Text(message)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.85))
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
            }
            .padding(20)
            .background(Theme.surfacePrimary.opacity(0.92), in: .rect(cornerRadius: 14))
            .overlay {
                RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(Theme.borderHairline, lineWidth: 0.75)
            }
            .padding(.horizontal, 32)

        case .idle, .playing, .paused:
            EmptyView()
        }
    }

    private var actionStrip: some View {
        HStack(spacing: 16) {
            if playerStore.isPlayingAudioOnly {
                Button(
                    playerStore.playbackState == .paused ? "Play" : "Pause",
                    systemImage: playerStore.playbackState == .paused ? "play.fill" : "pause.fill",
                    action: handlePreviewPrimaryAction
                )
                .buttonStyle(.borderedProminent)
                .focused($focusArea, equals: .fullscreenButton)
                .disabled(matchedChannels.isEmpty && hasConfiguredServers)

                Button(
                    playerStore.isMuted ? "Unmute" : "Mute",
                    systemImage: playerStore.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                    action: playerStore.toggleMute
                )
                .buttonStyle(.bordered)
            } else {
                Button("Fullscreen", systemImage: "arrow.up.left.and.arrow.down.right", action: handlePreviewPrimaryAction)
                    .buttonStyle(.borderedProminent)
                    .focused($focusArea, equals: .fullscreenButton)
                    .disabled(matchedChannels.isEmpty && hasConfiguredServers)
            }

            if matchedChannels.count > 1 {
                Button("Next Feed", systemImage: "forward.fill", action: onNextChannel)
                    .buttonStyle(.bordered)
            }

            if let selectedChannel {
                Button(
                    selectedChannel.channel.isFavorite ? "Favorited" : "Favorite",
                    systemImage: selectedChannel.channel.isFavorite ? "star.fill" : "star"
                ) {
                    onToggleFavorite(selectedChannel)
                }
                .buttonStyle(.bordered)
                .tint(selectedChannel.channel.isFavorite ? Theme.warningAmber : nil)
            }

            if isPlaybackFailed {
                Button("Retry", systemImage: "arrow.clockwise", action: onRetry)
                    .buttonStyle(.bordered)
            }

            Spacer(minLength: 0)
        }
    }

    private var eventInfoHeader: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Text(event.competitionLabel)
                    .font(.callout)
                    .bold()
                    .foregroundStyle(Theme.textSecondary)

                if event.isLive(at: now) {
                    LiveStatusBadge()
                } else {
                    Text(event.startAt, format: .dateTime.weekday(.abbreviated).hour().minute())
                        .font(.callout)
                        .foregroundStyle(Theme.textSecondary)
                }

                if let selectedChannel {
                    Text("•")
                        .foregroundStyle(Theme.textTertiary)

                    Text(selectedChannel.channel.name)
                        .font(.callout)
                        .foregroundStyle(Theme.accentBlue)
                        .lineLimit(1)
                }
            }

            Text(event.displayTitle)
                .font(.title3)
                .bold()
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(2)
        }
    }

    private var rightChannelColumn: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Channels (\(matchedChannels.count))")
                    .font(.headline)
                    .foregroundStyle(Theme.textPrimary)

                Text("Select to tune • Click active feed for Fullscreen")
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
            }
            .padding(.horizontal, 22)
            .padding(.top, 22)

            if availableFilters.count > 1 {
                ScrollView(.horizontal) {
                    HStack(spacing: 10) {
                        ForEach(availableFilters) { filter in
                            SportFilterPill(
                                title: filter.title,
                                count: nil,
                                isSelected: activeFilter == filter,
                                action: { activeFilter = filter }
                            )
                        }
                    }
                    .padding(.horizontal, 22)
                    .padding(.vertical, 4)
                }
                .scrollIndicators(.hidden)
            }

            if filteredChannels.isEmpty {
                if matchedChannels.isEmpty && hasConfiguredServers && sportsGridStore.isResolvingChannels(for: event.id) {
                    ProgressView()
                        .tint(.white)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ContentUnavailableView {
                        Label("No Matching Channels", systemImage: "tv")
                    } description: {
                        if matchedChannels.isEmpty && !event.targetRegionBroadcasts.isEmpty {
                            let preview = event.targetRegionBroadcasts
                                .prefix(4)
                                .map { "\($0.region.shortLabel) \($0.channelName)" }
                                .joined(separator: ", ")
                            Text("Looking for: \(preview)")
                        } else {
                            Text(matchedChannels.isEmpty
                                ? "No channels from your enabled categories matched automatically."
                                : "Try selecting All to see all feeds.")
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else {
                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(filteredChannels) { matched in
                            let isSelected = matched.id == selectedChannel?.id
                            let isPlayingRow = matched.id == playerStore.activeChannel?.id
                            TVChannelRow(
                                matched: matched,
                                isSelected: isSelected,
                                isRecentlyFailed: playerStore.healthTracker.isRecentlyFailed(matched.channel.id),
                                hintWhenSelected: isPlayingRow ? "Playing • Select for Fullscreen" : "Selected • Click to Watch",
                                onSelect: {
                                    if isSelected && isPlayingRow {
                                        onToggleFullscreen()
                                    } else {
                                        onSelectChannel(matched)
                                    }
                                },
                                onWatchFullscreen: {
                                    if !isPlayingRow {
                                        onSelectChannel(matched)
                                    }
                                    onToggleFullscreen()
                                },
                                onToggleFavorite: {
                                    onToggleFavorite(matched)
                                }
                            )
                            .focused($focusArea, equals: .channel(matched.id))
                        }
                    }
                    .padding(.horizontal, 22)
                    .padding(.top, 6)
                    .padding(.bottom, 22)
                }
            }
        }
    }

    private func handlePreviewPrimaryAction() {
        if playerStore.isPlayingAudioOnly {
            playerStore.togglePlayPause()
        } else if playerStore.activeChannel != nil {
            onToggleFullscreen()
        } else if let first = matchedChannels.first {
            onSelectChannel(first)
            if !first.channel.isRadio
                && !SportsCategoryDetector.isRadioCategory(first.channel.categoryName)
                && !SportsCategoryDetector.isAudioStreamURL(first.channel.directStreamURL) {
                onToggleFullscreen()
            }
        } else if !hasConfiguredServers {
            onOpenSettings()
        }
    }
}

private struct TVVideoPreviewButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        PreviewFocusContainer(configuration: configuration)
    }

    private struct PreviewFocusContainer: View {
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.isFocused) private var isFocused
        let configuration: Configuration

        var body: some View {
            let scale: Double = if reduceMotion {
                1.0
            } else if configuration.isPressed {
                0.985
            } else if isFocused {
                1.02
            } else {
                1.0
            }

            configuration.label
                .overlay {
                    RoundedRectangle(cornerRadius: Theme.cardCornerRadius)
                        .strokeBorder(isFocused ? Color.white : .clear, lineWidth: 4)
                }
                .scaleEffect(scale)
                .shadow(color: isFocused ? .black.opacity(0.65) : .clear, radius: 22, y: 12)
                .animation(reduceMotion ? nil : .snappy(duration: 0.16), value: isFocused)
                .animation(reduceMotion ? nil : .snappy(duration: 0.12), value: configuration.isPressed)
        }
    }
}
#endif
