import UIKit

@MainActor
final class AppDelegate: NSObject, UIApplicationDelegate {
    #if !os(tvOS)
    func application(
        _ application: UIApplication,
        supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        OrientationManager.shared.allowedOrientations
    }
    #endif
}
