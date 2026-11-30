import AVFoundation

@MainActor
enum AudioSessionConfigurator {
    static func activatePlaybackSession() {
        let session = AVAudioSession.sharedInstance()
        #if os(tvOS)
        try? session.setCategory(.playback, mode: .moviePlayback)
        #else
        try? session.setCategory(.playback, mode: .moviePlayback, options: [.allowAirPlay])
        #endif
        try? session.setActive(true)
    }
}
