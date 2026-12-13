import UIKit

@MainActor
final class VideoRenderHostView: UIView {
    weak var targetRenderView: UIView?
    var onAttachedToWindow: (@MainActor () -> Void)?
    var onWillDetachFromWindow: (@MainActor (VideoRenderHostView) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func attach(_ renderView: UIView) {
        targetRenderView = renderView

        for subview in subviews where subview !== renderView {
            subview.removeFromSuperview()
        }

        if renderView.superview !== self {
            renderView.translatesAutoresizingMaskIntoConstraints = false
            addSubview(renderView)
            NSLayoutConstraint.activate([
                renderView.topAnchor.constraint(equalTo: topAnchor),
                renderView.leadingAnchor.constraint(equalTo: leadingAnchor),
                renderView.bottomAnchor.constraint(equalTo: bottomAnchor),
                renderView.trailingAnchor.constraint(equalTo: trailingAnchor)
            ])
        }

        if window != nil {
            layoutIfNeeded()
            onAttachedToWindow?()
        }
    }

    func detachHost() {
        let detachCallback = onWillDetachFromWindow
        onAttachedToWindow = nil
        onWillDetachFromWindow = nil
        targetRenderView = nil
        detachCallback?(self)
    }

    override func willMove(toWindow newWindow: UIWindow?) {
        if newWindow == nil, window != nil {
            onWillDetachFromWindow?(self)
        }
        super.willMove(toWindow: newWindow)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil, let renderView = targetRenderView else { return }
        if renderView.superview !== self {
            attach(renderView)
        } else {
            layoutIfNeeded()
            onAttachedToWindow?()
        }
    }
}
