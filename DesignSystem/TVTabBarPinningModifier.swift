import SwiftUI
#if os(tvOS)
import UIKit
#endif

extension View {
    @ViewBuilder
    func tvPinTopTabBar() -> some View {
        #if os(tvOS)
        background(
            TVTabBarPinningBridge()
                .frame(width: 0, height: 0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        )
        #else
        self
        #endif
    }
}

#if os(tvOS)
private struct TVTabBarPinningBridge: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> TVTabBarPinningController {
        TVTabBarPinningController()
    }

    func updateUIViewController(_ uiViewController: TVTabBarPinningController, context: Context) {
        uiViewController.pinTabBarScrollTracking()
    }
}

@MainActor
private final class TVTabBarPinningController: UIViewController {
    /// A per-instance non-scrolling dummy scroll view passed to ancestor view controllers so
    /// UITabBarController does not bind to and auto-hide the top tab bar when child content scrolls.
    private let pinnedScrollView: UIScrollView = {
        let scrollView = UIScrollView()
        scrollView.isScrollEnabled = false
        scrollView.isUserInteractionEnabled = false
        scrollView.contentInsetAdjustmentBehavior = .never
        return scrollView
    }()

    override func loadView() {
        let rootView = UIView()
        rootView.isUserInteractionEnabled = false
        rootView.backgroundColor = .clear
        view = rootView
    }

    override func didMove(toParent parent: UIViewController?) {
        super.didMove(toParent: parent)
        pinTabBarScrollTracking()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        pinTabBarScrollTracking()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        pinTabBarScrollTracking()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        pinTabBarScrollTracking()
    }

    func pinTabBarScrollTracking() {
        var current = parent
        while let controller = current {
            if controller is UITabBarController {
                break
            }
            if controller.contentScrollView(for: .top) !== pinnedScrollView {
                controller.setContentScrollView(pinnedScrollView, for: .top)
            }
            current = controller.parent
        }
        if let tabBarController, tabBarController.isTabBarHidden {
            tabBarController.setTabBarHidden(false, animated: false)
        }
    }
}
#endif
