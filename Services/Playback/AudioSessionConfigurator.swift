import AVFoundation

@MainActor
enum AudioSessionConfigurator {
    @discardableResult
    static func configurePlaybackCategory(force: Bool = false) -> Bool {
        let session = AVAudioSession.sharedInstance()
        if !force && session.category == .playback && session.mode == .moviePlayback {
            return true
        }
        do {
            try session.setCategory(.playback, mode: .moviePlayback)
            return true
        } catch {
            return false
        }
    }

    @discardableResult
    static func activatePlaybackSession(force: Bool = false) -> Bool {
        guard configurePlaybackCategory(force: force) else { return false }
        do {
            try AVAudioSession.sharedInstance().setActive(true)
            return true
        } catch {
            return false
        }
    }

    @discardableResult
    static func configureRadioPlaybackCategory(force: Bool = false) -> Bool {
        let session = AVAudioSession.sharedInstance()
        if !force && session.category == .playback && session.mode == .spokenAudio {
            return true
        }
        do {
            try session.setCategory(.playback, mode: .spokenAudio)
            return true
        } catch {
            return false
        }
    }

    @discardableResult
    static func activateRadioPlaybackSession(force: Bool = false) -> Bool {
        guard configureRadioPlaybackCategory(force: force) else { return false }
        do {
            try AVAudioSession.sharedInstance().setActive(true)
            return true
        } catch {
            return false
        }
    }

    static func deactivatePlaybackSession() {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
