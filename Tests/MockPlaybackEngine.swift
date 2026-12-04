import UIKit
@testable import WhatsOnLive

@MainActor
final class MockPlaybackEngine: PlaybackEngine {
    let engineType: PlaybackEngineType
    let renderView = UIView()
    weak var delegate: PlaybackEngineDelegate?
    var isMuted = false
    var isAspectFill = false
    var isPiPSupported = true
    var canStartPiP = true

    private(set) var events: [String] = []
    private(set) var loadedRequests: [PlaybackRequest] = []
    private(set) var prepareTransitionCount = 0
    private(set) var surfaceAttachedCount = 0
    var loadDelay: Duration = .zero
    var teardownDelay: Duration = .zero
    var autoEmitPlayingOnLoad = true
    var failRemainingCount = 0
    var failureIsRecoverable = true

    init(engineType: PlaybackEngineType = .vlc) {
        self.engineType = engineType
    }

    func load(_ request: PlaybackRequest) async {
        events.append("load(\(request.url.lastPathComponent))")
        loadedRequests.append(request)
        if loadDelay > .zero {
            try? await Task.sleep(for: loadDelay)
        }
        if failRemainingCount > 0 {
            failRemainingCount -= 1
            delegate?.engineDidFail(message: "Simulated stream error", recoverable: failureIsRecoverable)
            return
        }
        if autoEmitPlayingOnLoad {
            delegate?.engineDidUpdateState(.playing)
        }
    }

    func play() {
        events.append("play")
        delegate?.engineDidUpdateState(.playing)
    }

    func pause() {
        events.append("pause")
        delegate?.engineDidUpdateState(.paused)
    }

    func stopAndTeardown() async {
        if teardownDelay > .zero {
            try? await Task.sleep(for: teardownDelay)
        }
        events.append("stop")
        delegate?.engineDidUpdateAudioTracks([])
        delegate?.engineDidUpdatePiPActive(false)
    }

    func selectAudioTrack(id: String) {
        events.append("audio(\(id))")
    }

    func setDeinterlace(_ enabled: Bool) {
        events.append("deinterlace(\(enabled))")
    }

    func togglePictureInPicture() {
        events.append("pip")
    }

    @discardableResult
    func startPictureInPictureIfPossible() -> Bool {
        events.append("startPiP")
        return canStartPiP
    }

    func stopPictureInPictureIfActive() {
        events.append("stopPiP")
    }

    func prepareForSurfaceTransition() {
        prepareTransitionCount += 1
    }

    func handleRenderSurfaceAttached() {
        surfaceAttachedCount += 1
    }
}
