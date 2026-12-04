import AVFoundation

@MainActor
enum AudioSessionConfigurator {
    @discardableResult
    static func configurePlaybackCategory() -> Bool {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .moviePlayback)
            return true
        } catch {
            return false
        }
    }

    @discardableResult
    static func activatePlaybackSession() -> Bool {
        guard configurePlaybackCategory() else { return false }
        do {
            try AVAudioSession.sharedInstance().setActive(true)
            return true
        } catch {
            return false
        }
    }
}
