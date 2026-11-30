import SwiftUI

struct VideoRenderContainerView: UIViewRepresentable {
    let renderView: UIView

    func makeUIView(context: Context) -> UIView {
        let host = UIView()
        host.backgroundColor = .black
        attachRenderView(to: host)
        return host
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        if renderView.superview !== uiView {
            attachRenderView(to: uiView)
        }
    }

    private func attachRenderView(to host: UIView) {
        for subview in host.subviews where subview !== renderView {
            subview.removeFromSuperview()
        }
        if renderView.superview != nil {
            renderView.removeFromSuperview()
        }
        renderView.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(renderView)
        NSLayoutConstraint.activate([
            renderView.topAnchor.constraint(equalTo: host.topAnchor),
            renderView.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            renderView.bottomAnchor.constraint(equalTo: host.bottomAnchor),
            renderView.trailingAnchor.constraint(equalTo: host.trailingAnchor)
        ])
    }
}
