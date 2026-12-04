#if !os(tvOS)
import Foundation
import os
@preconcurrency import VLCKit

/// Bridges libVLC 4 Picture in Picture media callbacks without MainActor isolation so
/// AVKit/libVLC status queries can execute synchronously from any thread.
final class VLCPiPMediaController: NSObject, VLCPictureInPictureMediaControlling, @unchecked Sendable {
    private struct State: @unchecked Sendable {
        var isPlaying = false
        var onPlay: (@MainActor () -> Void)?
        var onPause: (@MainActor () -> Void)?
    }

    private let stateLock = OSAllocatedUnfairLock(initialState: State())

    @MainActor
    func configure(
        onPlay: @escaping @MainActor () -> Void,
        onPause: @escaping @MainActor () -> Void
    ) {
        stateLock.withLock { state in
            state.onPlay = onPlay
            state.onPause = onPause
        }
    }

    @MainActor
    func setPlaying(_ playing: Bool) {
        stateLock.withLock { state in
            state.isPlaying = playing
        }
    }

    @MainActor
    func reset() {
        stateLock.withLock { state in
            state.isPlaying = false
            state.onPlay = nil
            state.onPause = nil
        }
    }

    // MARK: - VLCPictureInPictureMediaControlling

    func play() {
        let handler = stateLock.withLock { state -> (@MainActor () -> Void)? in
            state.isPlaying = true
            return state.onPlay
        }
        invokeOnMainActor(handler)
    }

    func pause() {
        let handler = stateLock.withLock { state -> (@MainActor () -> Void)? in
            state.isPlaying = false
            return state.onPause
        }
        invokeOnMainActor(handler)
    }

    func seek(by offset: Int64, completion: (@Sendable () -> Void)!) {
        _ = offset
        completion?()
    }

    func mediaLength() -> Int64 {
        // VLC_TICK_INVALID == 0 tells libVLC's PiP controller to use a live (infinite) time range.
        0
    }

    func mediaTime() -> Int64 {
        0
    }

    func isMediaSeekable() -> Bool {
        false
    }

    func isMediaPlaying() -> Bool {
        stateLock.withLock { $0.isPlaying }
    }

    private func invokeOnMainActor(_ handler: (@MainActor () -> Void)?) {
        guard let handler else { return }
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                handler()
            }
        } else {
            Task { @MainActor in
                handler()
            }
        }
    }
}
#endif
