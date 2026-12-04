import UIKit

@MainActor
protocol PlaybackEngine: AnyObject {
    var engineType: PlaybackEngineType { get }
    var renderView: UIView { get }
    var delegate: PlaybackEngineDelegate? { get set }
    var isMuted: Bool { get set }
    var isAspectFill: Bool { get set }
    var isPiPSupported: Bool { get }

    func load(_ request: PlaybackRequest) async
    func play()
    func pause()
    func stopAndTeardown() async
    func selectAudioTrack(id: String)
    func setDeinterlace(_ enabled: Bool)
    func togglePictureInPicture()
    @discardableResult func startPictureInPictureIfPossible() -> Bool
    func stopPictureInPictureIfActive()
    func prepareForSurfaceTransition()
    func handleRenderSurfaceAttached()
}
