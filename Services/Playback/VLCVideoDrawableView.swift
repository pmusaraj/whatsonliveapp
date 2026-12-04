import os
import UIKit
@preconcurrency import VLCKit

#if !os(tvOS)
@MainActor
final class VLCVideoDrawableView: LayoutObservingView, VLCPictureInPictureDrawable {
    private final class PiPWindowControllerBox: @unchecked Sendable {
        let controller: any VLCPictureInPictureWindowControlling

        init(_ controller: any VLCPictureInPictureWindowControlling) {
            self.controller = controller
        }
    }

    private final class PiPReadyHandlerBox: @unchecked Sendable {
        let handler: @MainActor (any VLCPictureInPictureWindowControlling) -> Void

        init(_ handler: @escaping @MainActor (any VLCPictureInPictureWindowControlling) -> Void) {
            self.handler = handler
        }
    }

    private struct PiPState: Sendable {
        var allowsAutomaticPiP = false
        var onReady: PiPReadyHandlerBox?
    }

    private let _mediaController: VLCPiPMediaController
    private let pipStateLock = OSAllocatedUnfairLock(initialState: PiPState())

    init(mediaController: VLCPiPMediaController) {
        self._mediaController = mediaController
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setAllowsAutomaticPiP(_ enabled: Bool) {
        pipStateLock.withLock { $0.allowsAutomaticPiP = enabled }
    }

    func setOnPictureInPictureReady(
        _ handler: (@MainActor (any VLCPictureInPictureWindowControlling) -> Void)?
    ) {
        let box = handler.map(PiPReadyHandlerBox.init)
        pipStateLock.withLock { $0.onReady = box }
    }

    nonisolated func mediaController() -> (any VLCPictureInPictureMediaControlling)! {
        _mediaController
    }

    nonisolated func pictureInPictureReady() -> (((any VLCPictureInPictureWindowControlling)?) -> Void)! {
        return { [weak self] controller in
            guard let self, let controller else { return }
            let box = self.pipStateLock.withLock { $0.onReady }
            guard let box else { return }

            if Thread.isMainThread {
                MainActor.assumeIsolated {
                    box.handler(controller)
                }
            } else {
                let controllerBox = PiPWindowControllerBox(controller)
                Task { @MainActor in
                    box.handler(controllerBox.controller)
                }
            }
        }
    }

    @objc nonisolated func canStartPictureInPictureAutomaticallyFromInline() -> Bool {
        pipStateLock.withLock { $0.allowsAutomaticPiP }
    }
}
#else
@MainActor
final class VLCVideoDrawableView: LayoutObservingView {
    override init(frame: CGRect = .zero) {
        super.init(frame: frame)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}
#endif
