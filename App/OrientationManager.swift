import UIKit

@MainActor
final class OrientationManager {
    static let shared = OrientationManager()

    #if !os(tvOS)
    static var isPhone: Bool {
        UIDevice.current.userInterfaceIdiom == .phone
    }

    private(set) var allowedOrientations: UIInterfaceOrientationMask
    private var physicalRotationObserverCount = 0

    private init() {
        allowedOrientations = UIDevice.current.userInterfaceIdiom == .pad ? .all : .portrait
    }

    func beginObservingPhysicalRotation() {
        guard Self.isPhone else { return }
        physicalRotationObserverCount += 1
        if physicalRotationObserverCount == 1 {
            UIDevice.current.beginGeneratingDeviceOrientationNotifications()
        }
    }

    func endObservingPhysicalRotation() {
        guard Self.isPhone, physicalRotationObserverCount > 0 else { return }
        physicalRotationObserverCount -= 1
        if physicalRotationObserverCount == 0 {
            UIDevice.current.endGeneratingDeviceOrientationNotifications()
        }
    }

    static func physicalOrientation(
        from deviceOrientation: UIDeviceOrientation = UIDevice.current.orientation
    ) -> DevicePhysicalOrientation {
        switch deviceOrientation {
        case .portrait: .portrait
        case .landscapeLeft: .landscapeLeft
        case .landscapeRight: .landscapeRight
        default: .other
        }
    }

    static func interfaceMask(for target: FullscreenLandscapeTarget) -> UIInterfaceOrientationMask {
        switch target {
        case .interfaceLandscapeRight: .landscapeRight
        case .interfaceLandscapeLeft: .landscapeLeft
        }
    }

    func enterFullscreenLandscape(preferred: FullscreenLandscapeTarget? = nil) {
        guard Self.isPhone else { return }
        allowedOrientations = .landscape
        let target: UIInterfaceOrientationMask = if let preferred {
            Self.interfaceMask(for: preferred)
        } else {
            UIDevice.current.orientation == .landscapeRight ? .landscapeLeft : .landscapeRight
        }
        applyOrientation(target)
    }

    func exitFullscreen() {
        guard Self.isPhone else { return }
        let needsRotation = allowedOrientations != .portrait || UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .contains { !$0.effectiveGeometry.interfaceOrientation.isPortrait }
        allowedOrientations = .portrait
        guard needsRotation else { return }
        applyOrientation(.portrait)
    }

    private func applyOrientation(_ requestedMask: UIInterfaceOrientationMask) {
        for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
            for window in scene.windows {
                var controller = window.rootViewController
                while let current = controller {
                    current.setNeedsUpdateOfSupportedInterfaceOrientations()
                    controller = current.presentedViewController
                }
            }
            scene.requestGeometryUpdate(
                UIWindowScene.GeometryPreferences.iOS(interfaceOrientations: requestedMask)
            ) { _ in }
        }
    }
    #else
    private init() {}

    func beginObservingPhysicalRotation() {}

    func endObservingPhysicalRotation() {}

    func enterFullscreenLandscape(preferred: FullscreenLandscapeTarget? = nil) {}

    func exitFullscreen() {}
    #endif
}
