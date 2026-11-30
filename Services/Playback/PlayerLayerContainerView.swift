import AVFoundation
import UIKit

final class PlayerLayerContainerView: UIView {
    override static var layerClass: AnyClass {
        AVPlayerLayer.self
    }

    var playerLayer: AVPlayerLayer {
        if let casted = layer as? AVPlayerLayer {
            return casted
        }
        fatalError("Expected AVPlayerLayer backing layer")
    }
}
