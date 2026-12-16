import Foundation
import Testing
@testable import WhatsOnLive

@Suite("CloudSyncMergeEngine")
struct CloudSyncMergeEngineTests {
    private func makeServer(
        id: UUID = UUID(),
        name: String = "Server",
        updatedAt: Date,
        isDeleted: Bool = false
    ) -> SyncedServerPayload {
        SyncedServerPayload(
            id: id,
            name: name,
            baseURL: "http://panel.example.com:8080",
            username: "user",
            password: "secret",
            colorTokenRaw: "blue",
            userAgent: "",
            preferredFormatRaw: "auto",
            customEPGURL: "",
            epgOffsetMinutes: 0,
            createdAt: Date(timeIntervalSince1970: 100),
            updatedAt: updatedAt,
            isDeleted: isDeleted
        )
    }

    @Test("First sync preserves local servers and pushes them to empty iCloud")
    func firstSyncPushesLocalServers() {
        let id1 = UUID()
        let localServer = makeServer(id: id1, name: "Home Server", updatedAt: Date(timeIntervalSince1970: 500))

        let result = CloudSyncMergeEngine.mergeServers(local: [localServer], remote: [])
        #expect(result.serversToPush == [localServer])
        #expect(result.serversToUpsert.isEmpty)
        #expect(result.serverIDsToDelete.isEmpty)
    }

    @Test("Merges servers across two devices and honors newer deletion tombstone")
    func mergesUnionAndDeletionTombstone() {
        let sharedID = UUID()
        let tvOnlyID = UUID()
        let deletedID = UUID()

        let phoneShared = makeServer(id: sharedID, name: "Phone Old", updatedAt: Date(timeIntervalSince1970: 100))
        let phoneDeletedLocal = makeServer(id: deletedID, name: "To Delete", updatedAt: Date(timeIntervalSince1970: 100))

        let tvSharedNewer = makeServer(id: sharedID, name: "TV Renamed", updatedAt: Date(timeIntervalSince1970: 250))
        let tvOnly = makeServer(id: tvOnlyID, name: "TV Extra", updatedAt: Date(timeIntervalSince1970: 150))
        let tvTombstone = makeServer(id: deletedID, name: "To Delete", updatedAt: Date(timeIntervalSince1970: 300), isDeleted: true)

        let result = CloudSyncMergeEngine.mergeServers(
            local: [phoneShared, phoneDeletedLocal],
            remote: [tvSharedNewer, tvOnly, tvTombstone]
        )

        let upsertedIDs = Set(result.serversToUpsert.map(\.id))
        let expectedIDs: Set<UUID> = [sharedID, tvOnlyID]
        #expect(upsertedIDs == expectedIDs)
        #expect(result.serversToUpsert.first(where: { $0.id == sharedID })?.name == "TV Renamed")
        #expect(result.serverIDsToDelete == [deletedID])
        #expect(result.serversToPush.isEmpty)
    }

    @Test("Last-write-wins resolution picks newer timestamp for categories, favorites, and preferences")
    func lastWriteWinsResolution() {
        let older = Date(timeIntervalSince1970: 100)
        let newer = Date(timeIntervalSince1970: 200)

        let remoteWins = CloudSyncMergeEngine.resolve(
            local: [101, 102],
            remote: [101, 205],
            localUpdatedAt: older,
            remoteUpdatedAt: newer
        )
        #expect(remoteWins == .applyRemote([101, 205]))

        let localWins = CloudSyncMergeEngine.resolve(
            local: ["10", "20"],
            remote: ["10"],
            localUpdatedAt: newer,
            remoteUpdatedAt: older
        )
        #expect(localWins == .pushLocal(["10", "20"]))

        let localOnly = CloudSyncMergeEngine.resolve(
            local: ["uk", "us"],
            remote: nil as [String]?,
            localUpdatedAt: older,
            remoteUpdatedAt: nil
        )
        #expect(localOnly == .keepLocalOnly(["uk", "us"]))
    }

    // MARK: - Recently Watched Merge

    @Test("Merges disjoint recently watched channels across two devices")
    func mergesDisjointRecentChannels() {
        let serverID = UUID()
        let t1 = Date(timeIntervalSince1970: 1_000)
        let t2 = Date(timeIntervalSince1970: 2_000)

        let local = SyncedRecentChannelsPayload(
            serverID: serverID,
            entries: [SyncedRecentChannelItem(streamID: 10, lastWatchedAt: t1)],
            removals: [],
            updatedAt: t1
        )
        let remote = SyncedRecentChannelsPayload(
            serverID: serverID,
            entries: [SyncedRecentChannelItem(streamID: 20, lastWatchedAt: t2)],
            removals: [],
            updatedAt: t2
        )

        let result = CloudSyncMergeEngine.mergeRecentChannels(
            activeServerIDs: [serverID],
            serversWithLocalChannels: [serverID],
            localByServerID: [serverID: local],
            remoteByServerID: [serverID: remote],
            now: t2
        )

        #expect(result.mergedEntriesByServerID[serverID] == [
            SyncedRecentChannelItem(streamID: 20, lastWatchedAt: t2),
            SyncedRecentChannelItem(streamID: 10, lastWatchedAt: t1)
        ])
        #expect(result.serverIDsToApplyLocally == [serverID])
        #expect(result.payloadsToPush.count == 1)
        #expect(result.payloadsToPush.first?.entries == result.mergedEntriesByServerID[serverID])
    }

    @Test("Promotes re-watched channel to newer timestamp")
    func promotesRewatchedRecentChannel() {
        let serverID = UUID()
        let older = Date(timeIntervalSince1970: 1_000)
        let middle = Date(timeIntervalSince1970: 1_500)
        let newer = Date(timeIntervalSince1970: 2_000)

        let local = SyncedRecentChannelsPayload(
            serverID: serverID,
            entries: [SyncedRecentChannelItem(streamID: 10, lastWatchedAt: newer)],
            removals: [],
            updatedAt: newer
        )
        let remote = SyncedRecentChannelsPayload(
            serverID: serverID,
            entries: [
                SyncedRecentChannelItem(streamID: 20, lastWatchedAt: middle),
                SyncedRecentChannelItem(streamID: 10, lastWatchedAt: older)
            ],
            removals: [],
            updatedAt: middle
        )

        let result = CloudSyncMergeEngine.mergeRecentChannels(
            activeServerIDs: [serverID],
            serversWithLocalChannels: [serverID],
            localByServerID: [serverID: local],
            remoteByServerID: [serverID: remote],
            now: newer
        )

        #expect(result.mergedEntriesByServerID[serverID] == [
            SyncedRecentChannelItem(streamID: 10, lastWatchedAt: newer),
            SyncedRecentChannelItem(streamID: 20, lastWatchedAt: middle)
        ])
        #expect(result.serverIDsToApplyLocally == [serverID])
        #expect(result.payloadsToPush.count == 1)
    }

    @Test("Propagates explicit removal tombstone from remote to local and local to remote")
    func propagatesRecentRemovalTombstones() {
        let serverID = UUID()
        let watchedAt = Date(timeIntervalSince1970: 1_000)
        let removedAt = Date(timeIntervalSince1970: 1_500)

        // Remote removed channel 10 more recently than local watched it.
        let localWithWatch = SyncedRecentChannelsPayload(
            serverID: serverID,
            entries: [SyncedRecentChannelItem(streamID: 10, lastWatchedAt: watchedAt)],
            removals: [],
            updatedAt: watchedAt
        )
        let remoteWithRemoval = SyncedRecentChannelsPayload(
            serverID: serverID,
            entries: [],
            removals: [SyncedRemovedRecentItem(streamID: 10, removedAt: removedAt)],
            updatedAt: removedAt
        )

        let remoteDeleteResult = CloudSyncMergeEngine.mergeRecentChannels(
            activeServerIDs: [serverID],
            serversWithLocalChannels: [serverID],
            localByServerID: [serverID: localWithWatch],
            remoteByServerID: [serverID: remoteWithRemoval],
            now: removedAt
        )
        #expect(remoteDeleteResult.mergedEntriesByServerID[serverID] == nil)
        #expect(remoteDeleteResult.mergedRemovalsByServerID[serverID] == [
            SyncedRemovedRecentItem(streamID: 10, removedAt: removedAt)
        ])
        #expect(remoteDeleteResult.serverIDsToApplyLocally == [serverID])
        #expect(remoteDeleteResult.payloadsToPush.isEmpty)

        // Local removed channel 10 more recently than remote watched it.
        let localDeleteResult = CloudSyncMergeEngine.mergeRecentChannels(
            activeServerIDs: [serverID],
            serversWithLocalChannels: [serverID],
            localByServerID: [serverID: remoteWithRemoval],
            remoteByServerID: [serverID: localWithWatch],
            now: removedAt
        )
        #expect(localDeleteResult.mergedEntriesByServerID[serverID] == nil)
        #expect(localDeleteResult.mergedRemovalsByServerID[serverID] == [
            SyncedRemovedRecentItem(streamID: 10, removedAt: removedAt)
        ])
        #expect(localDeleteResult.serverIDsToApplyLocally.isEmpty)
        #expect(localDeleteResult.payloadsToPush.count == 1)
        #expect(localDeleteResult.payloadsToPush.first?.entries.isEmpty == true)
        #expect(localDeleteResult.payloadsToPush.first?.removals == [
            SyncedRemovedRecentItem(streamID: 10, removedAt: removedAt)
        ])
    }

    @Test("Resurrects a previously removed channel when re-watched at a newer timestamp")
    func resurrectsRemovedChannelWhenRewatched() {
        let serverID = UUID()
        let removedAt = Date(timeIntervalSince1970: 1_000)
        let rewatchedAt = Date(timeIntervalSince1970: 1_500)

        let local = SyncedRecentChannelsPayload(
            serverID: serverID,
            entries: [SyncedRecentChannelItem(streamID: 10, lastWatchedAt: rewatchedAt)],
            removals: [],
            updatedAt: rewatchedAt
        )
        let remote = SyncedRecentChannelsPayload(
            serverID: serverID,
            entries: [],
            removals: [SyncedRemovedRecentItem(streamID: 10, removedAt: removedAt)],
            updatedAt: removedAt
        )

        let result = CloudSyncMergeEngine.mergeRecentChannels(
            activeServerIDs: [serverID],
            serversWithLocalChannels: [serverID],
            localByServerID: [serverID: local],
            remoteByServerID: [serverID: remote],
            now: rewatchedAt
        )

        #expect(result.mergedEntriesByServerID[serverID] == [
            SyncedRecentChannelItem(streamID: 10, lastWatchedAt: rewatchedAt)
        ])
        #expect(result.mergedRemovalsByServerID[serverID] == nil)
        #expect(result.serverIDsToApplyLocally.isEmpty)
        #expect(result.payloadsToPush.count == 1)
        #expect(result.payloadsToPush.first?.removals.isEmpty == true)
    }

    @Test("Enforces global cap across multiple servers and stays quiescent when remote matches")
    func enforcesGlobalCapAcrossServers() {
        let serverA = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        let serverB = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
        let t1 = Date(timeIntervalSince1970: 100)
        let t2 = Date(timeIntervalSince1970: 200)
        let t3 = Date(timeIntervalSince1970: 300)
        let t4 = Date(timeIntervalSince1970: 400)

        let localA = SyncedRecentChannelsPayload(
            serverID: serverA,
            entries: [
                SyncedRecentChannelItem(streamID: 1, lastWatchedAt: t1),
                SyncedRecentChannelItem(streamID: 2, lastWatchedAt: t3)
            ],
            removals: [],
            updatedAt: t3
        )
        let localB = SyncedRecentChannelsPayload(
            serverID: serverB,
            entries: [
                SyncedRecentChannelItem(streamID: 1, lastWatchedAt: t2),
                SyncedRecentChannelItem(streamID: 2, lastWatchedAt: t4)
            ],
            removals: [],
            updatedAt: t4
        )

        // Cap at 2: serverB:2 (t4) and serverA:2 (t3) survive; serverB:1 (t2) and serverA:1 (t1) are evicted.
        let result = CloudSyncMergeEngine.mergeRecentChannels(
            activeServerIDs: [serverA, serverB],
            serversWithLocalChannels: [serverA, serverB],
            localByServerID: [serverA: localA, serverB: localB],
            remoteByServerID: [:],
            maxTotalEntries: 2,
            now: t4
        )

        #expect(result.mergedEntriesByServerID[serverA] == [SyncedRecentChannelItem(streamID: 2, lastWatchedAt: t3)])
        #expect(result.mergedEntriesByServerID[serverB] == [SyncedRecentChannelItem(streamID: 2, lastWatchedAt: t4)])
        #expect(Set(result.serverIDsToApplyLocally) == [serverA, serverB])
        #expect(result.payloadsToPush.count == 2)

        // Running again once both local and remote hold the capped entries produces no redundant pushes or applies.
        let remoteA = result.payloadsToPush.first { $0.serverID == serverA }!
        let remoteB = result.payloadsToPush.first { $0.serverID == serverB }!
        let steadyState = CloudSyncMergeEngine.mergeRecentChannels(
            activeServerIDs: [serverA, serverB],
            serversWithLocalChannels: [serverA, serverB],
            localByServerID: [serverA: remoteA, serverB: remoteB],
            remoteByServerID: [serverA: remoteA, serverB: remoteB],
            maxTotalEntries: 2,
            now: t4
        )
        #expect(steadyState.serverIDsToApplyLocally.isEmpty)
        #expect(steadyState.payloadsToPush.isEmpty)
    }

    @Test("Queues remote recent channels when local server has no synced catalog yet")
    func queuesRemoteRecentWhenLocalCatalogMissing() {
        let serverID = UUID()
        let t1 = Date(timeIntervalSince1970: 1_000)
        let remote = SyncedRecentChannelsPayload(
            serverID: serverID,
            entries: [SyncedRecentChannelItem(streamID: 77, lastWatchedAt: t1)],
            removals: [],
            updatedAt: t1
        )

        let result = CloudSyncMergeEngine.mergeRecentChannels(
            activeServerIDs: [serverID],
            serversWithLocalChannels: [],
            localByServerID: [:],
            remoteByServerID: [serverID: remote],
            now: t1
        )

        #expect(result.mergedEntriesByServerID[serverID] == [
            SyncedRecentChannelItem(streamID: 77, lastWatchedAt: t1)
        ])
        #expect(result.serverIDsToApplyLocally == [serverID])
        #expect(result.payloadsToPush.isEmpty)
    }

    @Test("Stays quiescent within clock-skew tolerance or when both sides are empty")
    func staysQuiescentWithinToleranceOrEmpty() {
        let serverID = UUID()
        let base = Date(timeIntervalSince1970: 1_760_000_000)
        let skewed = base.addingTimeInterval(0.0004)

        let local = SyncedRecentChannelsPayload(
            serverID: serverID,
            entries: [SyncedRecentChannelItem(streamID: 5, lastWatchedAt: base)],
            removals: [SyncedRemovedRecentItem(streamID: 9, removedAt: base)],
            updatedAt: base
        )
        let remote = SyncedRecentChannelsPayload(
            serverID: serverID,
            entries: [SyncedRecentChannelItem(streamID: 5, lastWatchedAt: skewed)],
            removals: [SyncedRemovedRecentItem(streamID: 9, removedAt: skewed)],
            updatedAt: skewed
        )

        let skewedResult = CloudSyncMergeEngine.mergeRecentChannels(
            activeServerIDs: [serverID],
            serversWithLocalChannels: [serverID],
            localByServerID: [serverID: local],
            remoteByServerID: [serverID: remote],
            now: base
        )
        #expect(skewedResult.serverIDsToApplyLocally.isEmpty)
        #expect(skewedResult.payloadsToPush.isEmpty)

        let emptyResult = CloudSyncMergeEngine.mergeRecentChannels(
            activeServerIDs: [serverID],
            serversWithLocalChannels: [serverID],
            localByServerID: [:],
            remoteByServerID: [:],
            now: base
        )
        #expect(emptyResult.serverIDsToApplyLocally.isEmpty)
        #expect(emptyResult.payloadsToPush.isEmpty)
    }
}
