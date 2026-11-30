import Testing
@testable import WhatsOnLive

@Suite("RotationFullscreenState")
struct RotationFullscreenStateTests {
    @Test("Rotating portrait to landscape auto-enters fullscreen with matching interface side")
    func portraitToLandscapeEntersFullscreen() {
        var state = RotationFullscreenState()

        #expect(
            state.handlePhysicalOrientation(.landscapeLeft, isFullscreen: false)
                == .enterFullscreen(.interfaceLandscapeRight)
        )
        #expect(
            state.handlePhysicalOrientation(.landscapeRight, isFullscreen: false)
                == .enterFullscreen(.interfaceLandscapeLeft)
        )
    }

    @Test("Rotating fullscreen to portrait auto-exits fullscreen")
    func landscapeToPortraitExitsFullscreen() {
        var state = RotationFullscreenState()

        #expect(state.handlePhysicalOrientation(.portrait, isFullscreen: true) == .exitFullscreen)
        #expect(state.handlePhysicalOrientation(.portrait, isFullscreen: false) == .none)
    }

    @Test("FaceUp, faceDown, and unknown orientations are ignored without clearing suppression")
    func transientOrientationsAreIgnored() {
        var state = RotationFullscreenState()
        state.didManuallyEnterFullscreen(currentOrientation: .portrait)

        #expect(state.handlePhysicalOrientation(.other, isFullscreen: true) == .none)
        #expect(state.suppressAutoExitUntilLandscape)
        #expect(state.handlePhysicalOrientation(.portrait, isFullscreen: true) == .none)
    }

    @Test("Manual fullscreen from portrait stays open until device visits landscape then returns to portrait")
    func manualEnterSuppressesExitUntilLandscapeVisited() {
        var state = RotationFullscreenState()
        state.didManuallyEnterFullscreen(currentOrientation: .portrait)

        #expect(state.handlePhysicalOrientation(.portrait, isFullscreen: true) == .none)
        #expect(state.handlePhysicalOrientation(.landscapeLeft, isFullscreen: true) == .none)
        #expect(!state.suppressAutoExitUntilLandscape)
        #expect(state.handlePhysicalOrientation(.portrait, isFullscreen: true) == .exitFullscreen)
    }

    @Test("Manual exit while held in landscape stays portrait until device returns upright then rotates")
    func manualExitInLandscapeSuppressesReenterUntilPortrait() {
        var state = RotationFullscreenState()
        state.didManuallyExitFullscreen(currentOrientation: .landscapeLeft)

        #expect(state.handlePhysicalOrientation(.landscapeLeft, isFullscreen: false) == .none)
        #expect(state.handlePhysicalOrientation(.landscapeRight, isFullscreen: false) == .none)
        #expect(state.handlePhysicalOrientation(.portrait, isFullscreen: false) == .none)
        #expect(!state.suppressAutoEnterUntilPortrait)
        #expect(
            state.handlePhysicalOrientation(.landscapeRight, isFullscreen: false)
                == .enterFullscreen(.interfaceLandscapeLeft)
        )
    }

    @Test("Manual exit while held in portrait allows immediate auto-enter on landscape tilt")
    func manualExitInPortraitDoesNotSuppressAutoEnter() {
        var state = RotationFullscreenState()
        state.didManuallyExitFullscreen(currentOrientation: .portrait)

        #expect(!state.suppressAutoEnterUntilPortrait)
        #expect(
            state.handlePhysicalOrientation(.landscapeLeft, isFullscreen: false)
                == .enterFullscreen(.interfaceLandscapeRight)
        )
    }
}
