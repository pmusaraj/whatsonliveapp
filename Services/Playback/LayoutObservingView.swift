import UIKit

@MainActor
class LayoutObservingView: UIView {
    var onBoundsChange: (@MainActor (CGSize) -> Void)?

    private var lastReportedSize: CGSize = .zero

    override func didMoveToWindow() {
        super.didMoveToWindow()
        syncBackingScaleAndSubviews()
        if window != nil {
            setNeedsLayout()
            layoutIfNeeded()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        syncBackingScaleAndSubviews()

        let currentSize = bounds.size
        guard currentSize.width > 0, currentSize.height > 0, currentSize != lastReportedSize else {
            return
        }
        lastReportedSize = currentSize
        onBoundsChange?(currentSize)
    }

    private func syncBackingScaleAndSubviews() {
        #if os(tvOS)
        let rawScale = window?.windowScene?.screen.nativeScale ?? traitCollection.displayScale
        #else
        let rawScale = window?.windowScene?.screen.scale ?? traitCollection.displayScale
        #endif
        let targetScale = max(rawScale, 1.0)

        if abs(contentScaleFactor - targetScale) > 0.01 {
            contentScaleFactor = targetScale
        }
        if abs(layer.contentsScale - targetScale) > 0.01 {
            layer.contentsScale = targetScale
        }

        let hasValidBounds = bounds.width > 0 && bounds.height > 0
        for subview in subviews {
            if abs(subview.contentScaleFactor - targetScale) > 0.01 {
                subview.contentScaleFactor = targetScale
            }
            if abs(subview.layer.contentsScale - targetScale) > 0.01 {
                subview.layer.contentsScale = targetScale
            }
            if hasValidBounds && subview.frame != bounds {
                subview.frame = bounds
                subview.setNeedsLayout()
            }
        }
    }
}
