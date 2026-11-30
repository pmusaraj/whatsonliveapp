import SwiftData
import SwiftUI

@main
struct WhatsOnLiveApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    private let sharedModelContainer: ModelContainer = {
        let schema = Schema([
            XtreamServer.self,
            LiveCategory.self,
            LiveChannel.self,
            EPGProgram.self,
            ChannelOverride.self
        ])
        let configuration = ModelConfiguration(
            schema: schema,
            isStoredInMemoryOnly: false,
            cloudKitDatabase: .none
        )
        do {
            return try ModelContainer(for: schema, configurations: [configuration])
        } catch {
            fatalError("Could not create ModelContainer: \(error)")
        }
    }()

    @State private var appStore = AppStore()
    @State private var serverStore = ServerStore()
    @State private var cloudSyncStore = CloudSyncStore()
    @State private var sportsGridStore = SportsGridStore()
    @State private var playerStore = PlayerStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(appStore)
                .environment(serverStore)
                .environment(cloudSyncStore)
                .environment(sportsGridStore)
                .environment(playerStore)
                .preferredColorScheme(.dark)
        }
        .modelContainer(sharedModelContainer)
    }
}
