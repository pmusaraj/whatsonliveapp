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
}
