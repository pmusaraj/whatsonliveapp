import SwiftUI

struct VideoRenderContainerView: UIViewRepresentable {
    let renderView: UIView
    var onAttachedToWindow: (@MainActor () -> Void)? = nil
    var onWillDetachFromWindow: (@MainActor (VideoRenderHostView) -> Void)? = nil

    func makeUIView(context: Context) -> VideoRenderHostView {
        let host = VideoRenderHostView()
        host.onAttachedToWindow = onAttachedToWindow
        host.onWillDetachFromWindow = onWillDetachFromWindow
        host.attach(renderView)
        return host
    }

    func updateUIView(_ uiView: VideoRenderHostView, context: Context) {
        uiView.onAttachedToWindow = onAttachedToWindow
        uiView.onWillDetachFromWindow = onWillDetachFromWindow
        if uiView.targetRenderView !== renderView || renderView.superview !== uiView {
            uiView.attach(renderView)
        }
    }

    static func dismantleUIView(_ uiView: VideoRenderHostView, coordinator: ()) {
        uiView.detachHost()
    }
}
