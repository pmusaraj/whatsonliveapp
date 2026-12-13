import Foundation
import SwiftData

@MainActor
final class AppDependencies {
    static let shared = AppDependencies()

    let modelContainer: ModelContainer
    let appStore: AppStore
    let serverStore: ServerStore
    let cloudSyncStore: CloudSyncStore
    let sportsGridStore: SportsGridStore
    let playerStore: PlayerStore
    let radioGridStore: RadioGridStore
    let radioPlaybackController: RadioPlaybackController

    private init() {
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
            self.modelContainer = try ModelContainer(for: schema, configurations: [configuration])
        } catch {
            fatalError("Could not create ModelContainer: \(error)")
        }

        let appStore = AppStore()
        let serverStore = ServerStore()
        let cloudSyncStore = CloudSyncStore()
        let sportsGridStore = SportsGridStore()
        let playerStore = PlayerStore()
        let radioGridStore = RadioGridStore()
        let radioPlaybackController = RadioPlaybackController()

        playerStore.onWillStartPlayback = {
            radioPlaybackController.stop(deactivateAudioSession: false)
        }
        radioPlaybackController.onWillStartPlayback = {
            playerStore.stop(deactivateAudioSession: false)
        }

        self.appStore = appStore
        self.serverStore = serverStore
        self.cloudSyncStore = cloudSyncStore
        self.sportsGridStore = sportsGridStore
        self.playerStore = playerStore
        self.radioGridStore = radioGridStore
        self.radioPlaybackController = radioPlaybackController
    }
}
