import Foundation
import SwiftData
import Testing
@testable import WhatsOnLive

@Suite("RecentChannels")
@MainActor
struct RecentChannelsTests {
    private func makeInMemoryContainer() throws -> ModelContainer {
        let schema = Schema([
            XtreamServer.self,
            LiveCategory.self,
            LiveChannel.self,
            EPGProgram.self,
            ChannelOverride.self
        ])
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return try ModelContainer(for: schema, configurations: [configuration])
    }

    private func seedServer(in context: ModelContext, name: String = "Test IPTV") -> XtreamServer {
        let server = XtreamServer(
            name: name,
            baseURL: "http://panel.example.com:8080",
            username: "u1",
            password: "p1",
            sourceKind: .xtream
        )
        context.insert(server)
        return server
    }

    private func seedChannel(
        in context: ModelContext,
        serverID: UUID,
        streamID: Int,
        name: String,
        isFavorite: Bool = false
    ) -> LiveChannel {
        let channel = LiveChannel(
            serverID: serverID,
            streamID: streamID,
            name: name,
            normalizedName: name.lowercased(),
            canonicalNetworkID: nil,
            region: .uk,
            resolutionTier: .fhd,
            fpsHint: 50,
            isRaw: false,
            isBackup: false,
            isEventChannel: false,
            categoryID: "sports",
            categoryName: "Sports",
            epgChannelID: "",
            iconURL: "",
            isFavorite: isFavorite
        )
        context.insert(channel)
        return channel
    }

    @Test("Recording watched channels orders most recent first and promotes re-watched channels")
    func recordOrdersAndPromotes() async throws {
        let container = try makeInMemoryContainer()
        let context = container.mainContext
        let serverStore = ServerStore()
        let server = seedServer(in: context)
        let ch1 = seedChannel(in: context, serverID: server.id, streamID: 1, name: "Sky Sports 1")
        let ch2 = seedChannel(in: context, serverID: server.id, streamID: 2, name: "TNT Sports 1")
        let ch3 = seedChannel(in: context, serverID: server.id, streamID: 3, name: "DAZN 1")
        try context.save()

        let base = Date(timeIntervalSince1970: 1_760_000_000)
        serverStore.recordChannelWatched(channelID: ch1.id, at: base, modelContext: context)
        serverStore.recordChannelWatched(channelID: ch2.id, at: base.addingTimeInterval(60), modelContext: context)
        serverStore.recordChannelWatched(channelID: ch3.id, at: base.addingTimeInterval(120), modelContext: context)
        #expect(serverStore.recentRevision == 3)

        let viewModel = FavoritesGuideViewModel()
        await viewModel.loadChannels(
            mode: .recent,
            from: context,
            sportsEvents: [],
            matchedChannelsByEventID: [:],
            now: base.addingTimeInterval(150),
            forceRefreshEPG: false
        )
        #expect(viewModel.rows.map(\.id) == [ch3.id, ch2.id, ch1.id])

        // Re-watching ch1 promotes it to the top.
        serverStore.recordChannelWatched(channelID: ch1.id, at: base.addingTimeInterval(240), modelContext: context)
        await viewModel.loadChannels(
            mode: .recent,
            from: context,
            sportsEvents: [],
            matchedChannelsByEventID: [:],
            now: base.addingTimeInterval(250),
            forceRefreshEPG: false
        )
        #expect(viewModel.rows.map(\.id) == [ch1.id, ch3.id, ch2.id])
    }

    @Test("Caps recent history at maxRecentChannels and clears oldest entries")
    func capsRecentHistoryAtLimit() throws {
        let container = try makeInMemoryContainer()
        let context = container.mainContext
        let serverStore = ServerStore()
        let server = seedServer(in: context)
        let total = ServerStore.maxRecentChannels + 5

        let channels = (1 ... total).map { index in
            seedChannel(in: context, serverID: server.id, streamID: index, name: "Channel \(index)")
        }
        try context.save()

        let base = Date(timeIntervalSince1970: 1_760_000_000)
        for (offset, channel) in channels.enumerated() {
            serverStore.recordChannelWatched(
                channelID: channel.id,
                at: base.addingTimeInterval(TimeInterval(offset * 10)),
                modelContext: context
            )
        }

        let recentDescriptor = FetchDescriptor<LiveChannel>(
            predicate: #Predicate { $0.lastWatchedAt != nil }
        )
        let retained = try context.fetch(recentDescriptor)
        #expect(retained.count == ServerStore.maxRecentChannels)
        for index in 0 ..< 5 {
            #expect(channels[index].lastWatchedAt == nil)
        }
        for index in 5 ..< total {
            #expect(channels[index].lastWatchedAt != nil)
        }
    }

    @Test("Removing a channel from Recent clears lastWatchedAt without modifying isFavorite")
    func removeFromRecentPreservesFavorite() async throws {
        let container = try makeInMemoryContainer()
        let context = container.mainContext
        let serverStore = ServerStore()
        let server = seedServer(in: context)
        let fav = seedChannel(in: context, serverID: server.id, streamID: 1, name: "Starred Channel", isFavorite: true)
        let regular = seedChannel(in: context, serverID: server.id, streamID: 2, name: "Regular Channel", isFavorite: false)
        try context.save()

        let base = Date(timeIntervalSince1970: 1_760_000_000)
        serverStore.recordChannelWatched(channelID: fav.id, at: base, modelContext: context)
        serverStore.recordChannelWatched(channelID: regular.id, at: base.addingTimeInterval(30), modelContext: context)
        let revisionBeforeRemove = serverStore.recentRevision

        serverStore.removeFromRecent(channelID: fav.id, modelContext: context)
        #expect(fav.lastWatchedAt == nil)
        #expect(fav.isFavorite == true)
        #expect(serverStore.recentRevision == revisionBeforeRemove + 1)

        let viewModel = FavoritesGuideViewModel()
        await viewModel.loadChannels(
            mode: .recent,
            from: context,
            sportsEvents: [],
            matchedChannelsByEventID: [:],
            now: base.addingTimeInterval(60),
            forceRefreshEPG: false
        )
        #expect(viewModel.rows.map(\.id) == [regular.id])
    }

    @Test("Recent view model preserves accurate favorite state and aligned matchedChannels")
    func preservesFavoriteFlagsAndMatchedChannelsOrder() async throws {
        let container = try makeInMemoryContainer()
        let context = container.mainContext
        let serverStore = ServerStore()
        let server = seedServer(in: context)
        let starred = seedChannel(in: context, serverID: server.id, streamID: 10, name: "ESPN 1", isFavorite: true)
        let unstarred = seedChannel(in: context, serverID: server.id, streamID: 20, name: "ESPN 2", isFavorite: false)
        try context.save()

        let base = Date(timeIntervalSince1970: 1_760_000_000)
        serverStore.recordChannelWatched(channelID: starred.id, at: base, modelContext: context)
        serverStore.recordChannelWatched(channelID: unstarred.id, at: base.addingTimeInterval(60), modelContext: context)

        let viewModel = FavoritesGuideViewModel()
        await viewModel.loadChannels(
            mode: .recent,
            from: context,
            sportsEvents: [],
            matchedChannelsByEventID: [:],
            now: base.addingTimeInterval(90),
            forceRefreshEPG: false
        )

        #expect(viewModel.rows.map(\.id) == [unstarred.id, starred.id])
        #expect(viewModel.rows.map(\.channel.isFavorite) == [false, true])
        #expect(viewModel.matchedChannels.map(\.channel.id) == viewModel.rows.map(\.id))
        #expect(viewModel.matchedChannels.map(\.channel.isFavorite) == [false, true])
    }

    @Test("PlayerStore fires onPlaybackStarted once per successful zap and ignores failures or state bounces")
    func playerStoreFiresOncePerZapOnPlaying() async {
        let engine = MockPlaybackEngine(engineType: .vlc)
        engine.autoEmitPlayingOnLoad = false
        let store = PlayerStore(
            initialEngineType: .vlc,
            sameServerTeardownDelay: .zero,
            reconnectDelays: [],
            connectTimeout: .seconds(10),
            failureClassifier: { _, _, _, _ in
                StreamFailureDiagnosis(kind: .general, message: "Simulated stream error", isRecoverable: false)
            },
            engineFactory: { _ in engine }
        )

        var recordedIDs: [String] = []
        store.onPlaybackStarted = { channelID in
            recordedIDs.append(channelID)
        }

        let serverID = UUID()
        let server = ServerSummary(
            id: serverID,
            name: "Main",
            colorToken: .blue,
            preferredFormat: .ts,
            baseURL: "http://panel.example.com:8080",
            username: "u",
            password: "p",
            userAgent: ""
        )
        let ch1 = MatchedChannel(
            id: "direct:\(serverID.uuidString):1",
            channel: LiveChannelSnapshot(
                id: "\(serverID.uuidString):1",
                serverID: serverID,
                streamID: 1,
                name: "Channel One",
                normalizedName: "channel one",
                canonicalNetworkID: nil,
                region: .uk,
                resolutionTier: .fhd,
                fpsHint: 50,
                isRaw: false,
                isBackup: false,
                isEventChannel: false,
                categoryID: "1",
                categoryName: "Sports",
                epgChannelID: "",
                iconURL: "",
                isFavorite: false
            ),
            serverName: "Main",
            serverColorToken: .blue,
            preferredFormat: .ts,
            matchTier: .networkMatch,
            matchReason: "Sports",
            score: 0
        )
        let ch2 = MatchedChannel(
            id: "direct:\(serverID.uuidString):2",
            channel: LiveChannelSnapshot(
                id: "\(serverID.uuidString):2",
                serverID: serverID,
                streamID: 2,
                name: "Channel Two",
                normalizedName: "channel two",
                canonicalNetworkID: nil,
                region: .uk,
                resolutionTier: .fhd,
                fpsHint: 50,
                isRaw: false,
                isBackup: false,
                isEventChannel: false,
                categoryID: "1",
                categoryName: "Sports",
                epgChannelID: "",
                iconURL: "",
                isFavorite: false
            ),
            serverName: "Main",
            serverColorToken: .blue,
            preferredFormat: .ts,
            matchTier: .networkMatch,
            matchReason: "Sports",
            score: 0
        )

        store.zap(
            to: ch1,
            server: server,
            engineType: .vlc,
            autoDeinterlace: true,
            allowsPiP: true,
            restoreDestination: .recent(channelID: ch1.channel.id)
        )
        await waitUntil { engine.loadedRequests.count == 1 }

        // Playing triggers once; buffering/paused bounces back to playing do not re-trigger.
        store.engineDidUpdateState(.playing)
        store.engineDidUpdateState(.buffering)
        store.engineDidUpdateState(.playing)
        store.engineDidUpdateState(.paused)
        store.engineDidUpdateState(.playing)
        #expect(recordedIDs == [ch1.channel.id])

        // Non-recoverable failure before playing does not record.
        engine.failRemainingCount = 1
        engine.failureIsRecoverable = false
        store.zap(
            to: ch2,
            server: server,
            engineType: .vlc,
            autoDeinterlace: true,
            allowsPiP: true,
            restoreDestination: .recent(channelID: ch2.channel.id)
        )
        await waitUntil {
            if case .failed = store.playbackState { return true }
            return false
        }
        #expect(recordedIDs == [ch1.channel.id])

        // A new successful zap to ch2 records ch2.
        engine.autoEmitPlayingOnLoad = true
        store.zap(
            to: ch2,
            server: server,
            engineType: .vlc,
            autoDeinterlace: true,
            allowsPiP: true,
            restoreDestination: .recent(channelID: ch2.channel.id)
        )
        await waitUntil {
            store.playbackState == PlaybackState.playing && recordedIDs.count == 2
        }
        #expect(recordedIDs == [ch1.channel.id, ch2.channel.id])
    }

    private func waitUntil(
        timeout: Duration = .seconds(2),
        condition: @MainActor () -> Bool
    ) async {
        let clock = ContinuousClock()
        let deadline = clock.now + timeout
        while !condition(), clock.now < deadline {
            try? await Task.sleep(for: .milliseconds(5))
        }
    }

    @Test("ChannelGuideMode recent maps tab, contextTitle, and restoreDestination")
    func channelGuideModeMappings() {
        #expect(ChannelGuideMode.recent.tab == .recent)
        #expect(ChannelGuideMode.recent.contextTitle == "Recent")
        #expect(ChannelGuideMode.recent.restoreDestination(channelID: "srv:42") == .recent(channelID: "srv:42"))
        #expect(ChannelGuideMode.recent.restoredChannelID(from: .recent(channelID: "srv:42")) == "srv:42")
        #expect(ChannelGuideMode.recent.restoredChannelID(from: .favorites(channelID: "srv:42")) == nil)

        #expect(ChannelGuideMode.favorites.tab == .favorites)
        #expect(ChannelGuideMode.favorites.contextTitle == "Favorites")
        #expect(ChannelGuideMode.favorites.restoreDestination(channelID: "srv:42") == .favorites(channelID: "srv:42"))
        #expect(ChannelGuideMode.favorites.restoredChannelID(from: .favorites(channelID: "srv:42")) == "srv:42")
        #expect(ChannelGuideMode.favorites.restoredChannelID(from: .recent(channelID: "srv:42")) == nil)
    }
}
