#if !os(tvOS)
import Foundation
import Testing
@testable import WhatsOnLive

@Suite("VLCPiPMediaController")
struct VLCPiPMediaControllerTests {
    @Test("Reports live non-seekable metadata and tracks playing state")
    @MainActor
    func metadataAndPlayingState() {
        let controller = VLCPiPMediaController()

        #expect(controller.mediaLength() == 0)
        #expect(controller.mediaTime() == 0)
        #expect(!controller.isMediaSeekable())
        #expect(!controller.isMediaPlaying())

        controller.setPlaying(true)
        #expect(controller.isMediaPlaying())

        controller.setPlaying(false)
        #expect(!controller.isMediaPlaying())
    }

    @Test("Play and pause invoke configured handlers synchronously on main thread and reset clears them")
    @MainActor
    func playPauseAndReset() {
        let controller = VLCPiPMediaController()
        var playCalls = 0
        var pauseCalls = 0

        controller.configure(
            onPlay: { playCalls += 1 },
            onPause: { pauseCalls += 1 }
        )

        controller.play()
        #expect(controller.isMediaPlaying())
        #expect(playCalls == 1)
        #expect(pauseCalls == 0)

        controller.pause()
        #expect(!controller.isMediaPlaying())
        #expect(playCalls == 1)
        #expect(pauseCalls == 1)

        controller.reset()
        #expect(!controller.isMediaPlaying())

        controller.play()
        controller.pause()
        #expect(playCalls == 1)
        #expect(pauseCalls == 1)
    }

    @Test("Seek completes immediately for live non-seekable streams")
    func seekCompletesImmediately() {
        let controller = VLCPiPMediaController()
        let box = LockedCompletionFlag()

        controller.seek(by: 15_000) {
            box.markCompleted()
        }

        #expect(box.isCompleted)
    }
}

private final class LockedCompletionFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var completed = false

    var isCompleted: Bool {
        lock.withLock { completed }
    }

    func markCompleted() {
        lock.withLock { completed = true }
    }
}
#endif
