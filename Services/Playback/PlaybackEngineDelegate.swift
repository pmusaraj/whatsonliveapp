import Foundation

@MainActor
protocol PlaybackEngineDelegate: AnyObject {
    func engineDidUpdateState(_ state: PlaybackState)
    func engineDidUpdateTelemetry(_ telemetry: StreamTelemetry)
    func engineDidUpdateAudioTracks(_ tracks: [AudioTrackOption])
    func engineDidUpdatePiPActive(_ isActive: Bool)
    func engineDidRequestRestoreFromPiP()
    func engineDidFail(message: String, recoverable: Bool)
}

extension PlaybackEngineDelegate {
    func engineDidRequestRestoreFromPiP() {}
}
