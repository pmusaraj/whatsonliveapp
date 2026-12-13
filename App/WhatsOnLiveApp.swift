import SwiftData
import SwiftUI

@main
struct WhatsOnLiveApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    private let dependencies = AppDependencies.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(dependencies.appStore)
                .environment(dependencies.serverStore)
                .environment(dependencies.cloudSyncStore)
                .environment(dependencies.sportsGridStore)
                .environment(dependencies.playerStore)
                .environment(dependencies.radioGridStore)
                .environment(dependencies.radioPlaybackController)
                .preferredColorScheme(.dark)
        }
        .modelContainer(dependencies.modelContainer)
    }
}
