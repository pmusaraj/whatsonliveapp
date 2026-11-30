import SwiftData
import SwiftUI

struct WatchChannelSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(AppStore.self) private var appStore
    @Environment(ServerStore.self) private var serverStore
    @Environment(PlayerStore.self) private var playerStore

    let channel: LiveChannel
    let server: XtreamServer

    @Query private var servers: [XtreamServer]
    @State private var isFullscreenPresented = false
    #if !os(tvOS)
    @State private var rotationState = RotationFullscreenState()
    @State private var rotationDebounceTask: Task<Void, Never>?
    #endif

    private var matchedChannel: MatchedChannel {
        MatchedChannel(
            id: "direct:\(channel.id)",
            channel: channel.toSnapshot(),
            serverName: server.name,
            serverColorToken: server.colorToken,
            preferredFormat: server.preferredFormat,
            matchTier: .networkMatch,
            matchReason: channel.categoryName.isEmpty ? "Live channel" : channel.categoryName,
            score: 0
        )
    }

    private var serversByID: [UUID: ServerSummary] {
        Dictionary(uniqueKeysWithValues: servers.map { ($0.id, $0.toSummary()) })
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                LiveVideoPlayerView(
                    isFullscreenSurface: false,
                    hasConfiguredServers: true,
                    channelCount: 1,
                    isDrawerOpen: false,
                    onRetry: retryPlayback,
                    onNextChannel: {},
                    onToggleFullscreen: { enterFullscreen(isManual: true) },
                    onToggleDrawer: {},
                    onOpenSettings: {}
                )
                .padding(.horizontal, Theme.screenPadding)

                List {
                    Section("Channel") {
                        LabeledContent("Name", value: channel.name)
                        LabeledContent("Server", value: server.name)
                        LabeledContent("Category", value: channel.categoryName.isEmpty ? "Uncategorized" : channel.categoryName)
                        if let canonical = channel.canonicalNetworkID {
                            LabeledContent("Normalized Network", value: canonical)
                        }
                        if !channel.epgChannelID.isEmpty {
                            LabeledContent("EPG ID", value: channel.epgChannelID)
                        }
                    }

                    Section {
                        Button(channel.isFavorite ? "Remove from Favorites" : "Add to Favorites") {
                            serverStore.toggleFavorite(channelID: channel.id, modelContext: modelContext)
                        }
                    }
                }
                .platformGroupedListStyle()
                .platformHideScrollBackground()
            }
            .padding(.top, 8)
            .background(Theme.canvasBackground)
            .navigationTitle(channel.normalizedName)
            .platformInlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(
                        channel.isFavorite ? "Remove Favorite" : "Add Favorite",
                        systemImage: channel.isFavorite ? "star.fill" : "star"
                    ) {
                        serverStore.toggleFavorite(channelID: channel.id, modelContext: modelContext)
                    }
                    .foregroundStyle(channel.isFavorite ? Theme.warningAmber : Theme.textSecondary)
                }

                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
            .onAppear {
                #if !os(tvOS)
                OrientationManager.shared.beginObservingPhysicalRotation()
                #endif
            }
            .task {
                playerStore.zap(
                    to: matchedChannel,
                    server: server.toSummary(),
                    engineType: appStore.preferredEngine,
                    autoDeinterlace: appStore.hardwareDeinterlace,
                    allowsPiP: appStore.backgroundPiPEnabled
                )
            }
            .onChange(of: playerStore.isFullscreen) {
                if !playerStore.isFullscreen {
                    isFullscreenPresented = false
                }
            }
            .onDisappear {
                #if !os(tvOS)
                rotationDebounceTask?.cancel()
                OrientationManager.shared.endObservingPhysicalRotation()
                #endif
                if !playerStore.isFullscreen && !playerStore.isPiPActive {
                    playerStore.stop()
                }
            }
            #if !os(tvOS)
            .onReceive(NotificationCenter.default.publisher(for: UIDevice.orientationDidChangeNotification)) { _ in
                if !isFullscreenPresented {
                    handleDeviceOrientationChange()
                }
            }
            #endif
            .fullScreenCover(isPresented: $isFullscreenPresented, onDismiss: handleFullscreenDismiss) {
                FullscreenPlayerView(
                    channels: [matchedChannel],
                    onSelectChannel: { _ in },
                    onToggleFavorite: { _ in
                        serverStore.toggleFavorite(channelID: channel.id, modelContext: modelContext)
                    },
                    onRetry: retryPlayback,
                    onNextChannel: {},
                    onDismiss: { exitFullscreen(isManual: true) },
                    onDeviceOrientationChange: {
                        #if !os(tvOS)
                        handleDeviceOrientationChange()
                        #endif
                    }
                )
            }
        }
        .platformPagePresentationSizing()
    }

    private func enterFullscreen(
        preferred: FullscreenLandscapeTarget? = nil,
        isManual: Bool = true
    ) {
        #if !os(tvOS)
        if isManual && OrientationManager.isPhone {
            rotationState.didManuallyEnterFullscreen(
                currentOrientation: OrientationManager.physicalOrientation()
            )
        }
        #endif
        playerStore.isFullscreen = true
        OrientationManager.shared.enterFullscreenLandscape(preferred: preferred)
        isFullscreenPresented = true
    }

    private func exitFullscreen(isManual: Bool) {
        #if !os(tvOS)
        if isManual && OrientationManager.isPhone {
            rotationState.didManuallyExitFullscreen(
                currentOrientation: OrientationManager.physicalOrientation()
            )
        }
        #endif
        playerStore.isFullscreen = false
        OrientationManager.shared.exitFullscreen()
        isFullscreenPresented = false
    }

    private func handleFullscreenDismiss() {
        playerStore.isFullscreen = false
        OrientationManager.shared.exitFullscreen()
    }

    #if !os(tvOS)
    private func handleDeviceOrientationChange() {
        guard OrientationManager.isPhone else { return }
        rotationDebounceTask?.cancel()
        rotationDebounceTask = Task {
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled else { return }
            let physical = OrientationManager.physicalOrientation()
            switch rotationState.handlePhysicalOrientation(physical, isFullscreen: isFullscreenPresented) {
            case .none:
                break
            case .enterFullscreen(let target):
                guard playerStore.activeChannel != nil, !isFullscreenPresented else { return }
                enterFullscreen(preferred: target, isManual: false)
            case .exitFullscreen:
                guard isFullscreenPresented else { return }
                exitFullscreen(isManual: false)
            }
        }
    }
    #endif

    private func retryPlayback() {
        playerStore.retryCurrentChannel(
            serversByID: serversByID,
            engineType: appStore.preferredEngine,
            autoDeinterlace: appStore.hardwareDeinterlace,
            allowsPiP: appStore.backgroundPiPEnabled
        )
    }
}
