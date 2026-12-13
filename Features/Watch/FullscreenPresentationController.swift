import Foundation
import Observation
#if !os(tvOS)
import UIKit
#endif

@Observable
@MainActor
final class FullscreenPresentationController {
    var isFullscreenPresented = false
    private(set) var isFullscreenCoverActive = false

    private let presentationTimeout: Duration
    @ObservationIgnored
    private var presentationWatchdogTask: Task<Void, Never>?

    #if !os(tvOS)
    private var rotationState = RotationFullscreenState()
    @ObservationIgnored
    private var rotationDebounceTask: Task<Void, Never>?
    #endif

    init(presentationTimeout: Duration = .milliseconds(1200)) {
        self.presentationTimeout = presentationTimeout
    }

    func enterFullscreen(
        playerStore: PlayerStore,
        preferred: FullscreenLandscapeTarget? = nil,
        isManual: Bool = true
    ) {
        guard !isFullscreenPresented, !playerStore.isTransitioningFullscreen, !playerStore.isPlayingAudioOnly else { return }
        #if !os(tvOS)
        rotationDebounceTask?.cancel()
        if isManual && OrientationManager.isPhone {
            rotationState.didManuallyEnterFullscreen(
                currentOrientation: OrientationManager.physicalOrientation()
            )
        }
        #endif
        playerStore.beginFullscreenEnter()
        OrientationManager.shared.enterFullscreenLandscape(preferred: preferred)
        isFullscreenPresented = true

        let timeout = presentationTimeout
        presentationWatchdogTask?.cancel()
        presentationWatchdogTask = Task { [weak self] in
            if timeout > .zero {
                try? await Task.sleep(for: timeout)
            }
            guard let self, !Task.isCancelled else { return }
            self.presentationWatchdogTask = nil
            guard self.isFullscreenPresented, !self.isFullscreenCoverActive else { return }
            self.handleFullscreenDismiss(playerStore: playerStore)
        }
    }

    func exitFullscreen(
        playerStore: PlayerStore,
        isManual: Bool
    ) {
        presentationWatchdogTask?.cancel()
        presentationWatchdogTask = nil
        #if !os(tvOS)
        rotationDebounceTask?.cancel()
        if isManual && OrientationManager.isPhone {
            rotationState.didManuallyExitFullscreen(
                currentOrientation: OrientationManager.physicalOrientation()
            )
        }
        #endif
        playerStore.beginFullscreenExit()
        OrientationManager.shared.exitFullscreen()
        if isFullscreenPresented {
            isFullscreenPresented = false
            if !isFullscreenCoverActive {
                handleFullscreenDismiss(playerStore: playerStore)
            }
        } else {
            handleFullscreenDismiss(playerStore: playerStore)
        }
    }

    func handleFullscreenPresented(playerStore: PlayerStore) {
        presentationWatchdogTask?.cancel()
        presentationWatchdogTask = nil
        isFullscreenCoverActive = true
        playerStore.completeFullscreenEnter()
    }

    func handleFullscreenDismiss(playerStore: PlayerStore) {
        presentationWatchdogTask?.cancel()
        presentationWatchdogTask = nil
        #if !os(tvOS)
        rotationDebounceTask?.cancel()
        #endif
        isFullscreenCoverActive = false
        isFullscreenPresented = false
        OrientationManager.shared.exitFullscreen()
        playerStore.completeFullscreenExit()
    }

    func syncExternalFullscreenChange(playerStore: PlayerStore) {
        if !playerStore.isFullscreen {
            presentationWatchdogTask?.cancel()
            presentationWatchdogTask = nil
            isFullscreenPresented = false
        }
    }

    func handleHostAppear() {
        OrientationManager.shared.beginObservingPhysicalRotation()
    }

    func handleHostDisappear(playerStore: PlayerStore, ownsActivePlayback: Bool = true) {
        presentationWatchdogTask?.cancel()
        presentationWatchdogTask = nil
        #if !os(tvOS)
        rotationDebounceTask?.cancel()
        #endif
        OrientationManager.shared.endObservingPhysicalRotation()
        guard ownsActivePlayback else { return }
        guard !isFullscreenPresented, !playerStore.isFullscreen, !playerStore.isTransitioningFullscreen else {
            return
        }
        #if os(tvOS)
        if playerStore.canContinueAudioOnScreenExit {
            _ = playerStore.transitionToPiPOnScreenExit()
        } else if shouldStopPlaybackOnDisappear(playerStore: playerStore) {
            playerStore.stop()
        }
        #else
        _ = playerStore.transitionToPiPOnScreenExit()
        #endif
    }

    func shouldStopPlaybackOnDisappear(playerStore: PlayerStore) -> Bool {
        !isFullscreenPresented
            && !playerStore.isFullscreen
            && !playerStore.isTransitioningFullscreen
            && !playerStore.isPiPActive
            && !playerStore.isStartingPiP
            && !playerStore.isDetachedAudioActive
    }

    #if !os(tvOS)
    func handleDeviceOrientationChange(playerStore: PlayerStore) {
        guard OrientationManager.isPhone,
              !playerStore.isTransitioningFullscreen,
              !playerStore.isPiPActive,
              !playerStore.isPlayingAudioOnly else { return }
        rotationDebounceTask?.cancel()
        rotationDebounceTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(120))
            guard let self,
                  !Task.isCancelled,
                  !playerStore.isTransitioningFullscreen,
                  !playerStore.isPlayingAudioOnly else { return }
            let physical = OrientationManager.physicalOrientation()
            switch self.rotationState.handlePhysicalOrientation(physical, isFullscreen: self.isFullscreenPresented) {
            case .none:
                break
            case .enterFullscreen(let target):
                guard playerStore.activeChannel != nil, !self.isFullscreenPresented else { return }
                self.enterFullscreen(playerStore: playerStore, preferred: target, isManual: false)
            case .exitFullscreen:
                guard self.isFullscreenPresented else { return }
                self.exitFullscreen(playerStore: playerStore, isManual: false)
            }
        }
    }
    #endif
}
