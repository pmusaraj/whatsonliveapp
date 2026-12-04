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

    #if !os(tvOS)
    private var rotationState = RotationFullscreenState()
    @ObservationIgnored
    private var rotationDebounceTask: Task<Void, Never>?
    #endif

    func enterFullscreen(
        playerStore: PlayerStore,
        preferred: FullscreenLandscapeTarget? = nil,
        isManual: Bool = true
    ) {
        guard !isFullscreenPresented, !playerStore.isTransitioningFullscreen else { return }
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
    }

    func exitFullscreen(
        playerStore: PlayerStore,
        isManual: Bool
    ) {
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
        isFullscreenCoverActive = true
        playerStore.completeFullscreenEnter()
    }

    func handleFullscreenDismiss(playerStore: PlayerStore) {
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
            isFullscreenPresented = false
        }
    }

    func handleHostAppear() {
        OrientationManager.shared.beginObservingPhysicalRotation()
    }

    func handleHostDisappear(playerStore: PlayerStore, ownsActivePlayback: Bool = true) {
        #if !os(tvOS)
        rotationDebounceTask?.cancel()
        #endif
        OrientationManager.shared.endObservingPhysicalRotation()
        guard ownsActivePlayback else { return }
        guard !isFullscreenPresented, !playerStore.isFullscreen, !playerStore.isTransitioningFullscreen else {
            return
        }
        #if os(tvOS)
        if shouldStopPlaybackOnDisappear(playerStore: playerStore) {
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
    }

    #if !os(tvOS)
    func handleDeviceOrientationChange(playerStore: PlayerStore) {
        guard OrientationManager.isPhone, !playerStore.isTransitioningFullscreen, !playerStore.isPiPActive else { return }
        rotationDebounceTask?.cancel()
        rotationDebounceTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(120))
            guard let self, !Task.isCancelled, !playerStore.isTransitioningFullscreen else { return }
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
