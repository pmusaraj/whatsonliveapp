import Foundation
import SwiftData
import Testing
@testable import WhatsOnLive

private final class RecentSyncMockURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var handler: (@Sendable (URLRequest) throws -> (HTTPURLResponse, Data))?

    override class func canInit(with request: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }

        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

@Suite("RecentChannels", .serialized)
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

    @Test("setCategoryEnabled and toggleCategory persist, bump matchingRevision, fire onCategoriesChanged, and no-op when unchanged")
    func categoryToggleMutationsAndCallbacks() throws {
        let container = try makeInMemoryContainer()
        let context = container.mainContext
        let serverStore = ServerStore()
        let server = seedServer(in: context)
        let category = LiveCategory(
            serverID: server.id,
            categoryID: "cat-1",
            name: "UK Sports",
            isSportsDetected: true,
            isEnabled: true
        )
        context.insert(category)
        try context.save()

        var callbackServerIDs: [UUID] = []
        serverStore.onCategoriesChanged = { serverID in
            callbackServerIDs.append(serverID)
        }

        let initialRevision = serverStore.matchingRevision

        // Setting the same value is a no-op.
        serverStore.setCategoryEnabled(category, isEnabled: true, modelContext: context)
        #expect(category.isEnabled == true)
        #expect(serverStore.matchingRevision == initialRevision)
        #expect(callbackServerIDs.isEmpty)

        // Changing to false persists, bumps matchingRevision, and notifies CloudSync hook.
        serverStore.setCategoryEnabled(category, isEnabled: false, modelContext: context)
        #expect(category.isEnabled == false)
        #expect(serverStore.matchingRevision == initialRevision + 1)
        #expect(callbackServerIDs == [server.id])

        // Re-fetching confirms persistence in SwiftData.
        let persisted = try context.fetch(FetchDescriptor<LiveCategory>()).first
        #expect(persisted?.isEnabled == false)

        // toggleCategory delegates cleanly and fires callback.
        serverStore.toggleCategory(category, modelContext: context)
        #expect(category.isEnabled == true)
        #expect(serverStore.matchingRevision == initialRevision + 2)
        #expect(callbackServerIDs == [server.id, server.id])
    }

    @Test("recordChannelWatched and removeFromRecent fire CloudSync callbacks")
    func recentMutationCallbacksFire() throws {
        let container = try makeInMemoryContainer()
        let context = container.mainContext
        let serverStore = ServerStore()
        let server = seedServer(in: context)
        let ch1 = seedChannel(in: context, serverID: server.id, streamID: 101, name: "Sky Sports")
        try context.save()

        var watchedEvents: [(UUID, Int, Date)] = []
        var removedEvents: [(UUID, Int, Date)] = []
        serverStore.onChannelWatched = { serverID, streamID, watchedAt in
            watchedEvents.append((serverID, streamID, watchedAt))
        }
        serverStore.onRecentChannelRemoved = { serverID, streamID, removedAt in
            removedEvents.append((serverID, streamID, removedAt))
        }

        let watchedAt = Date(timeIntervalSince1970: 1_760_000_100)
        let removedAt = Date(timeIntervalSince1970: 1_760_000_200)

        serverStore.recordChannelWatched(channelID: ch1.id, at: watchedAt, modelContext: context)
        #expect(watchedEvents.count == 1)
        #expect(watchedEvents[0].0 == server.id)
        #expect(watchedEvents[0].1 == 101)
        #expect(watchedEvents[0].2 == watchedAt)

        serverStore.removeFromRecent(channelID: ch1.id, at: removedAt, modelContext: context)
        #expect(removedEvents.count == 1)
        #expect(removedEvents[0].0 == server.id)
        #expect(removedEvents[0].1 == 101)
        #expect(removedEvents[0].2 == removedAt)

        // Removing an already non-recent channel does not fire callback.
        serverStore.removeFromRecent(channelID: ch1.id, at: removedAt.addingTimeInterval(10), modelContext: context)
        #expect(removedEvents.count == 1)
    }

    @Test("applySyncedRecentChannels updates timestamps, ignores sub-millisecond drift, and skips local callbacks")
    func applySyncedRecentChannelsBehavior() throws {
        let container = try makeInMemoryContainer()
        let context = container.mainContext
        let serverStore = ServerStore()
        let server = seedServer(in: context)
        let ch1 = seedChannel(in: context, serverID: server.id, streamID: 1, name: "Channel 1")
        let ch2 = seedChannel(in: context, serverID: server.id, streamID: 2, name: "Channel 2")
        let base = Date(timeIntervalSince1970: 1_760_000_000)
        ch1.lastWatchedAt = base
        try context.save()

        var callbackFired = false
        serverStore.onChannelWatched = { _, _, _ in callbackFired = true }
        serverStore.onRecentChannelRemoved = { _, _, _ in callbackFired = true }

        // Sub-millisecond drift only -> no change, recentRevision stays 0.
        serverStore.applySyncedRecentChannels(
            [1: base.addingTimeInterval(0.0005)],
            for: server.id,
            modelContext: context
        )
        #expect(serverStore.recentRevision == 0)
        #expect(ch1.lastWatchedAt == base)
        #expect(!callbackFired)

        // Real change: clears ch1 and sets ch2.
        let newer = base.addingTimeInterval(120)
        serverStore.applySyncedRecentChannels(
            [2: newer],
            for: server.id,
            modelContext: context
        )
        #expect(serverStore.recentRevision == 1)
        #expect(ch1.lastWatchedAt == nil)
        #expect(ch2.lastWatchedAt == newer)
        #expect(!callbackFired)
    }

    @Test("pendingSyncedRecentChannelsByServerID applies during initial syncServer and bumps recentRevision")
    func pendingSyncedRecentChannelsApplyDuringSyncServer() async throws {
        let container = try makeInMemoryContainer()
        let context = container.mainContext

        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [RecentSyncMockURLProtocol.self]
        let session = URLSession(configuration: config)
        let serverStore = ServerStore(
            xtreamClient: XtreamClient(session: session),
            m3uClient: M3UClient(session: session),
            xmltvParser: XMLTVParser()
        )

        let server = seedServer(in: context)
        try context.save()

        let syncedWatchedAt = Date(timeIntervalSince1970: 1_760_005_000)
        serverStore.pendingSyncedRecentChannelsByServerID[server.id] = [1001: syncedWatchedAt]

        RecentSyncMockURLProtocol.handler = { request in
            let url = try #require(request.url)
            let response = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            let action = query.first(where: { $0.name == "action" })?.value

            let json: String
            switch action {
            case "get_live_categories":
                json = """
                [
                  { "category_id": "42", "category_name": "UK Sports" }
                ]
                """
            case "get_live_streams":
                json = """
                [
                  { "stream_id": 1001, "name": "Sky Sports PL", "epg_channel_id": "SkySportsPL.uk", "category_id": "42" },
                  { "stream_id": 1002, "name": "TNT Sports 1", "epg_channel_id": "TNTSports1.uk", "category_id": "42" }
                ]
                """
            default:
                json = """
                {
                  "user_info": {
                    "username": "u1",
                    "status": "Active",
                    "auth": 1,
                    "active_cons": 0,
                    "max_connections": 2,
                    "allowed_output_formats": ["ts", "m3u8"]
                  },
                  "server_info": {
                    "timezone": "UTC"
                  }
                }
                """
            }
            return (response, Data(json.utf8))
        }
        defer { RecentSyncMockURLProtocol.handler = nil }

        let revisionBefore = serverStore.recentRevision
        try await serverStore.syncServer(server, modelContext: context)

        #expect(serverStore.pendingSyncedRecentChannelsByServerID[server.id] == nil)
        #expect(serverStore.recentRevision == revisionBefore + 1)

        let channels = try context.fetch(FetchDescriptor<LiveChannel>())
        let channel1001 = try #require(channels.first(where: { $0.streamID == 1001 }))
        let channel1002 = try #require(channels.first(where: { $0.streamID == 1002 }))
        #expect(channel1001.lastWatchedAt == syncedWatchedAt)
        #expect(channel1002.lastWatchedAt == nil)
    }
}
