import CloudKit
import Foundation
import Observation
import SwiftData

@Observable
@MainActor
final class CloudSyncStore {
    private static let enabledKey = "whatsonlive.cloudSync.enabled"
    private static let lastSyncedAtKey = "whatsonlive.cloudSync.lastSyncedAt"
    private static let metadataKey = "whatsonlive.cloudSync.metadata"

    private struct SyncMetadata: Codable {
        var serverUpdatedAtByID: [String: Date] = [:]
        var deletedServersByID: [String: SyncedServerPayload] = [:]
        var categoriesUpdatedAtByServerID: [String: Date] = [:]
        var favoritesUpdatedAtByServerID: [String: Date] = [:]
        var removedRecentByServerID: [String: [SyncedRemovedRecentItem]] = [:]
        var overrideUpdatedAtByID: [String: Date] = [:]
        var preferencesUpdatedAt: Date?

        init() {}

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            serverUpdatedAtByID = try container.decodeIfPresent([String: Date].self, forKey: .serverUpdatedAtByID) ?? [:]
            deletedServersByID = try container.decodeIfPresent([String: SyncedServerPayload].self, forKey: .deletedServersByID) ?? [:]
            categoriesUpdatedAtByServerID = try container.decodeIfPresent([String: Date].self, forKey: .categoriesUpdatedAtByServerID) ?? [:]
            favoritesUpdatedAtByServerID = try container.decodeIfPresent([String: Date].self, forKey: .favoritesUpdatedAtByServerID) ?? [:]
            removedRecentByServerID = try container.decodeIfPresent([String: [SyncedRemovedRecentItem]].self, forKey: .removedRecentByServerID) ?? [:]
            overrideUpdatedAtByID = try container.decodeIfPresent([String: Date].self, forKey: .overrideUpdatedAtByID) ?? [:]
            preferencesUpdatedAt = try container.decodeIfPresent(Date.self, forKey: .preferencesUpdatedAt)
        }
    }

    private let service = CloudKitSyncService()

    var status: CloudSyncStatus = .idle
    var isSyncEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isSyncEnabled, forKey: Self.enabledKey)
            if !isSyncEnabled {
                pushTask?.cancel()
                status = .idle
            } else {
                scheduleFullSync()
            }
        }
    }
    var lastSyncedAt: Date? {
        didSet {
            if let lastSyncedAt {
                UserDefaults.standard.set(lastSyncedAt, forKey: Self.lastSyncedAtKey)
            } else {
                UserDefaults.standard.removeObject(forKey: Self.lastSyncedAtKey)
            }
        }
    }

    @ObservationIgnored private var metadata: SyncMetadata
    @ObservationIgnored private var isApplyingRemoteChanges = false
    @ObservationIgnored private var isSyncInProgress = false
    @ObservationIgnored private var hasPendingLocalSync = false
    @ObservationIgnored private var pushTask: Task<Void, Never>?
    @ObservationIgnored private var syncTask: Task<Void, Never>?

    @ObservationIgnored private weak var boundAppStore: AppStore?
    @ObservationIgnored private weak var boundServerStore: ServerStore?
    @ObservationIgnored private var boundModelContext: ModelContext?

    init() {
        if UserDefaults.standard.object(forKey: Self.enabledKey) != nil {
            self.isSyncEnabled = UserDefaults.standard.bool(forKey: Self.enabledKey)
        } else {
            self.isSyncEnabled = true
        }
        self.lastSyncedAt = UserDefaults.standard.object(forKey: Self.lastSyncedAtKey) as? Date
        if let data = UserDefaults.standard.data(forKey: Self.metadataKey),
           let decoded = try? JSONDecoder().decode(SyncMetadata.self, from: data) {
            self.metadata = decoded
        } else {
            self.metadata = SyncMetadata()
        }
        if let lastSyncedAt {
            self.status = .synced(lastSyncedAt)
        }
    }

    func configure(modelContext: ModelContext, appStore: AppStore, serverStore: ServerStore) {
        boundModelContext = modelContext
        boundAppStore = appStore
        boundServerStore = serverStore

        appStore.onPreferencesChanged = { [weak self] in
            self?.handleLocalPreferencesChanged()
        }
        serverStore.onServerSaved = { [weak self] serverID in
            self?.handleLocalServerSaved(serverID)
        }
        serverStore.onServerDeleted = { [weak self] server in
            self?.handleLocalServerDeleted(server)
        }
        serverStore.onCategoriesChanged = { [weak self] serverID in
            self?.handleLocalCategoriesChanged(serverID)
        }
        serverStore.onFavoritesChanged = { [weak self] serverID in
            self?.handleLocalFavoritesChanged(serverID)
        }
        serverStore.onChannelWatched = { [weak self] serverID, streamID, watchedAt in
            self?.handleLocalChannelWatched(serverID: serverID, streamID: streamID, watchedAt: watchedAt)
        }
        serverStore.onRecentChannelRemoved = { [weak self] serverID, streamID, removedAt in
            self?.handleLocalRecentChannelRemoved(serverID: serverID, streamID: streamID, removedAt: removedAt)
        }
    }

    func syncNow(modelContext: ModelContext, appStore: AppStore, serverStore: ServerStore) async {
        configure(modelContext: modelContext, appStore: appStore, serverStore: serverStore)
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
        guard isSyncEnabled else { return }
        guard !isSyncInProgress else { return }

        isSyncInProgress = true
        hasPendingLocalSync = false
        status = .syncing
        var syncSucceeded = false
        defer {
            isSyncInProgress = false
            if syncSucceeded && hasPendingLocalSync && isSyncEnabled {
                hasPendingLocalSync = false
                scheduleFullSync()
            }
        }

        let accountStatus = await service.checkAccountStatus()
        guard accountStatus == .available else {
            status = .unavailable("Sign in to iCloud in Settings to sync.")
            return
        }

        do {
            try await service.ensureZoneExists()
            let remote = try await service.fetchAllRecords()
            let localSnapshot = buildLocalSnapshot(modelContext: modelContext, appStore: appStore)

            let serverMerge = CloudSyncMergeEngine.mergeServers(
                local: localSnapshot.servers,
                remote: remote.servers
            )

            var categoryPayloadsToPush: [SyncedCategoriesPayload] = []
            var favoritePayloadsToPush: [SyncedFavoritesPayload] = []
            var overridePayloadsToPush: [SyncedChannelOverridePayload] = []
            var preferencesToPush: SyncedPreferencesPayload?
            var newlySyncedServerIDs: [UUID] = []

            isApplyingRemoteChanges = true
            defer { isApplyingRemoteChanges = false }

            // 1. Apply remote server creations, updates, and deletions locally.
            let localServersByID = Dictionary(
                uniqueKeysWithValues: ((try? modelContext.fetch(FetchDescriptor<XtreamServer>())) ?? []).map { ($0.id, $0) }
            )

            for serverID in serverMerge.serverIDsToDelete {
                if let existing = localServersByID[serverID] {
                    if let remoteTombstone = remote.servers.first(where: { $0.id == serverID }) {
                        metadata.deletedServersByID[serverID.uuidString] = remoteTombstone
                    }
                    metadata.serverUpdatedAtByID.removeValue(forKey: serverID.uuidString)
                    metadata.removedRecentByServerID.removeValue(forKey: serverID.uuidString)
                    serverStore.deleteServer(existing, modelContext: modelContext, recordCloudDeletion: false)
                }
            }

            for remoteServer in serverMerge.serversToUpsert {
                metadata.deletedServersByID.removeValue(forKey: remoteServer.id.uuidString)
                metadata.serverUpdatedAtByID[remoteServer.id.uuidString] = remoteServer.updatedAt

                if let existing = localServersByID[remoteServer.id] {
                    existing.name = remoteServer.name
                    existing.baseURL = remoteServer.baseURL
                    existing.username = remoteServer.username
                    existing.password = remoteServer.password
                    existing.sourceKindRaw = remoteServer.sourceKindRaw
                    existing.colorTokenRaw = remoteServer.colorTokenRaw
                    existing.userAgent = remoteServer.userAgent
                    existing.preferredFormatRaw = remoteServer.preferredFormatRaw
                    existing.customEPGURL = remoteServer.customEPGURL
                    existing.epgOffsetMinutes = remoteServer.epgOffsetMinutes
                } else {
                    let created = XtreamServer(
                        id: remoteServer.id,
                        name: remoteServer.name,
                        baseURL: remoteServer.baseURL,
                        username: remoteServer.username,
                        password: remoteServer.password,
                        sourceKind: ServerSourceKind(rawValue: remoteServer.sourceKindRaw) ?? .xtream,
                        colorToken: ServerColorToken(rawValue: remoteServer.colorTokenRaw) ?? .blue,
                        userAgent: remoteServer.userAgent,
                        preferredFormat: StreamOutputFormat(rawValue: remoteServer.preferredFormatRaw) ?? .auto,
                        customEPGURL: remoteServer.customEPGURL,
                        epgOffsetMinutes: remoteServer.epgOffsetMinutes,
                        createdAt: remoteServer.createdAt
                    )
                    modelContext.insert(created)
                    newlySyncedServerIDs.append(remoteServer.id)
                }
            }

            // Record remote tombstones that are already deleted locally so they stay resolved.
            for remoteServer in remote.servers where remoteServer.isDeleted && localServersByID[remoteServer.id] == nil {
                metadata.deletedServersByID[remoteServer.id.uuidString] = remoteServer
            }

            let activeServerIDs = Set(
                ((try? modelContext.fetch(FetchDescriptor<XtreamServer>())) ?? []).map(\.id)
            )
            let remoteDeletedIDs = Set(serverMerge.serverIDsToDelete)

            // 2. Merge enabled categories per active server.
            for serverID in activeServerIDs where !remoteDeletedIDs.contains(serverID) {
                let localCat = localSnapshot.categoriesByServerID[serverID]
                let remoteCat = remote.categoriesByServerID[serverID]
                let hasLocalCategories = hasStoredCategories(serverID: serverID, modelContext: modelContext)
                let resolution = CloudSyncMergeEngine.resolve(
                    local: hasLocalCategories ? localCat?.enabledCategoryIDs : nil,
                    remote: remoteCat?.enabledCategoryIDs,
                    localUpdatedAt: localCat?.updatedAt,
                    remoteUpdatedAt: remoteCat?.updatedAt
                )
                switch resolution {
                case .keepLocalOnly(let ids):
                    let stamp = localCat?.updatedAt ?? .now
                    metadata.categoriesUpdatedAtByServerID[serverID.uuidString] = stamp
                    categoryPayloadsToPush.append(
                        SyncedCategoriesPayload(serverID: serverID, enabledCategoryIDs: ids, updatedAt: stamp)
                    )
                case .pushLocal(let ids):
                    let stamp = localCat?.updatedAt ?? .now
                    metadata.categoriesUpdatedAtByServerID[serverID.uuidString] = stamp
                    categoryPayloadsToPush.append(
                        SyncedCategoriesPayload(serverID: serverID, enabledCategoryIDs: ids, updatedAt: stamp)
                    )
                case .applyRemote(let ids):
                    if let remoteCat {
                        metadata.categoriesUpdatedAtByServerID[serverID.uuidString] = remoteCat.updatedAt
                    }
                    let idSet = Set(ids)
                    if hasLocalCategories {
                        serverStore.applySyncedEnabledCategories(idSet, for: serverID, modelContext: modelContext)
                    } else {
                        serverStore.pendingSyncedEnabledCategoryIDs[serverID] = idSet
                    }
                case .inSync:
                    break
                }

                // 3. Merge favorites per active server.
                let localFav = localSnapshot.favoritesByServerID[serverID]
                let remoteFav = remote.favoritesByServerID[serverID]
                let hasLocalChannels = hasStoredChannels(serverID: serverID, modelContext: modelContext)
                let favResolution = CloudSyncMergeEngine.resolve(
                    local: hasLocalChannels ? localFav?.favoriteStreamIDs : nil,
                    remote: remoteFav?.favoriteStreamIDs,
                    localUpdatedAt: localFav?.updatedAt,
                    remoteUpdatedAt: remoteFav?.updatedAt
                )
                switch favResolution {
                case .keepLocalOnly(let ids), .pushLocal(let ids):
                    let stamp = localFav?.updatedAt ?? .now
                    metadata.favoritesUpdatedAtByServerID[serverID.uuidString] = stamp
                    favoritePayloadsToPush.append(
                        SyncedFavoritesPayload(serverID: serverID, favoriteStreamIDs: ids, updatedAt: stamp)
                    )
                case .applyRemote(let ids):
                    if let remoteFav {
                        metadata.favoritesUpdatedAtByServerID[serverID.uuidString] = remoteFav.updatedAt
                    }
                    let idSet = Set(ids)
                    if hasLocalChannels {
                        serverStore.applySyncedFavorites(idSet, for: serverID, modelContext: modelContext)
                    } else {
                        serverStore.pendingSyncedFavoriteStreamIDs[serverID] = idSet
                    }
                case .inSync:
                    break
                }
            }

            // 3b. Merge recently watched channels across active servers.
            let syncableServerIDs = activeServerIDs.subtracting(remoteDeletedIDs)
            let serversWithLocalChannels = Set(
                syncableServerIDs.filter { hasStoredChannels(serverID: $0, modelContext: modelContext) }
            )
            let recentMerge = CloudSyncMergeEngine.mergeRecentChannels(
                activeServerIDs: syncableServerIDs,
                serversWithLocalChannels: serversWithLocalChannels,
                localByServerID: localSnapshot.recentChannelsByServerID,
                remoteByServerID: remote.recentChannelsByServerID,
                maxTotalEntries: ServerStore.maxRecentChannels
            )
            for serverID in syncableServerIDs {
                if let mergedRemovals = recentMerge.mergedRemovalsByServerID[serverID], !mergedRemovals.isEmpty {
                    metadata.removedRecentByServerID[serverID.uuidString] = mergedRemovals
                } else {
                    metadata.removedRecentByServerID.removeValue(forKey: serverID.uuidString)
                }
            }
            for serverID in recentMerge.serverIDsToApplyLocally {
                let mergedEntries = recentMerge.mergedEntriesByServerID[serverID] ?? []
                let watchedAtByStreamID = Dictionary(
                    uniqueKeysWithValues: mergedEntries.map { ($0.streamID, $0.lastWatchedAt) }
                )
                if serversWithLocalChannels.contains(serverID) {
                    serverStore.applySyncedRecentChannels(watchedAtByStreamID, for: serverID, modelContext: modelContext)
                } else {
                    serverStore.pendingSyncedRecentChannelsByServerID[serverID] = watchedAtByStreamID
                }
            }
            for serverID in syncableServerIDs where !serversWithLocalChannels.contains(serverID) {
                if (recentMerge.mergedEntriesByServerID[serverID] ?? []).isEmpty {
                    serverStore.pendingSyncedRecentChannelsByServerID.removeValue(forKey: serverID)
                }
            }

            // 4. Merge ChannelOverrides.
            let localOverrides = (try? modelContext.fetch(FetchDescriptor<ChannelOverride>())) ?? []
            let localOverridesByID = Dictionary(uniqueKeysWithValues: localOverrides.map { ($0.id, $0) })
            let allOverrideIDs = Set(localOverridesByID.keys).union(remote.overridesByID.keys)

            for overrideID in allOverrideIDs {
                let localPayload = localSnapshot.overridesByID[overrideID]
                let remotePayload = remote.overridesByID[overrideID]
                let resolution = CloudSyncMergeEngine.resolve(
                    local: localPayload.map {
                        OverrideValue(
                            mappedNetworkID: $0.mappedNetworkID,
                            mappedRegionRaw: $0.mappedRegionRaw,
                            isHidden: $0.isHidden
                        )
                    },
                    remote: remotePayload.map {
                        OverrideValue(
                            mappedNetworkID: $0.mappedNetworkID,
                            mappedRegionRaw: $0.mappedRegionRaw,
                            isHidden: $0.isHidden
                        )
                    },
                    localUpdatedAt: localPayload?.updatedAt,
                    remoteUpdatedAt: remotePayload?.updatedAt
                )
                switch resolution {
                case .keepLocalOnly, .pushLocal:
                    if let localPayload {
                        metadata.overrideUpdatedAtByID[overrideID] = localPayload.updatedAt
                        overridePayloadsToPush.append(localPayload)
                    }
                case .applyRemote:
                    if let remotePayload {
                        metadata.overrideUpdatedAtByID[overrideID] = remotePayload.updatedAt
                        if let existing = localOverridesByID[overrideID] {
                            existing.mappedNetworkID = remotePayload.mappedNetworkID
                            existing.mappedRegionRaw = remotePayload.mappedRegionRaw
                            existing.isHidden = remotePayload.isHidden
                        } else {
                            let created = ChannelOverride(
                                serverID: remotePayload.serverID,
                                streamID: remotePayload.streamID,
                                mappedNetworkID: remotePayload.mappedNetworkID,
                                mappedRegionRaw: remotePayload.mappedRegionRaw,
                                isHidden: remotePayload.isHidden
                            )
                            modelContext.insert(created)
                        }
                    }
                case .inSync:
                    break
                }
            }

            // 5. Merge global Preferences.
            let localPrefs = localSnapshot.preferences
            let remotePrefs = remote.preferences
            let prefResolution = CloudSyncMergeEngine.resolve(
                local: localPrefs.map {
                    PreferenceValue(
                        preferredRegions: $0.preferredRegions,
                        watchableOnly: $0.watchableOnly,
                        autoPlayTopChannel: $0.autoPlayTopChannel,
                        hardwareDeinterlace: $0.hardwareDeinterlace
                    )
                },
                remote: remotePrefs.map {
                    PreferenceValue(
                        preferredRegions: $0.preferredRegions,
                        watchableOnly: $0.watchableOnly,
                        autoPlayTopChannel: $0.autoPlayTopChannel,
                        hardwareDeinterlace: $0.hardwareDeinterlace
                    )
                },
                localUpdatedAt: localPrefs?.updatedAt,
                remoteUpdatedAt: remotePrefs?.updatedAt
            )
            switch prefResolution {
            case .keepLocalOnly, .pushLocal:
                if let localPrefs {
                    metadata.preferencesUpdatedAt = localPrefs.updatedAt
                    preferencesToPush = localPrefs
                }
            case .applyRemote:
                if let remotePrefs {
                    metadata.preferencesUpdatedAt = remotePrefs.updatedAt
                    let decodedRegions = remotePrefs.preferredRegions.compactMap { BroadcastRegion(rawValue: $0) }
                    if !decodedRegions.isEmpty {
                        appStore.preferredRegions = decodedRegions
                    }
                    appStore.watchableOnly = remotePrefs.watchableOnly
                    appStore.autoPlayTopChannel = remotePrefs.autoPlayTopChannel
                    appStore.hardwareDeinterlace = remotePrefs.hardwareDeinterlace
                }
            case .inSync:
                break
            }

            try? modelContext.save()
            persistMetadata()

            if !serverMerge.serversToUpsert.isEmpty || !serverMerge.serverIDsToDelete.isEmpty {
                serverStore.notifySyncedServerListChanged()
            }

            isApplyingRemoteChanges = false

            // 6. Push merged local deltas to CloudKit.
            try await service.savePayloads(
                servers: serverMerge.serversToPush,
                categories: categoryPayloadsToPush,
                favorites: favoritePayloadsToPush,
                recentChannels: recentMerge.payloadsToPush,
                overrides: overridePayloadsToPush,
                preferences: preferencesToPush
            )

            // Stamp servers pushed for the first time.
            for server in serverMerge.serversToPush {
                if server.isDeleted {
                    metadata.deletedServersByID[server.id.uuidString] = server
                } else {
                    metadata.serverUpdatedAtByID[server.id.uuidString] = server.updatedAt
                }
            }
            persistMetadata()

            let now = Date.now
            lastSyncedAt = now
            status = .synced(now)
            syncSucceeded = true

            // 7. Auto-sync channel catalogs on newly pulled servers from iCloud.
            if !newlySyncedServerIDs.isEmpty {
                let latestServers = (try? modelContext.fetch(FetchDescriptor<XtreamServer>())) ?? []
                for server in latestServers where newlySyncedServerIDs.contains(server.id) && server.lastSyncedAt == nil {
                    _ = try? await serverStore.syncServer(server, modelContext: modelContext)
                }
            }
        } catch {
            status = .error(error.localizedDescription)
        }
    }

    func syncIfStale(
        minInterval: TimeInterval = 15,
        modelContext: ModelContext,
        appStore: AppStore,
        serverStore: ServerStore
    ) async {
        guard isSyncEnabled else { return }
        if let lastSyncedAt, Date.now.timeIntervalSince(lastSyncedAt) < minInterval {
            return
        }
        await syncNow(modelContext: modelContext, appStore: appStore, serverStore: serverStore)
    }

    // MARK: - Local Mutation Hooks

    private func handleLocalServerSaved(_ serverID: UUID) {
        guard !isApplyingRemoteChanges else { return }
        metadata.deletedServersByID.removeValue(forKey: serverID.uuidString)
        metadata.serverUpdatedAtByID[serverID.uuidString] = .now
        persistMetadata()
        scheduleFullSync()
    }

    private func handleLocalServerDeleted(_ server: XtreamServer) {
        guard !isApplyingRemoteChanges else { return }
        let now = Date.now
        let tombstone = SyncedServerPayload(
            id: server.id,
            name: server.name,
            baseURL: server.baseURL,
            username: server.username,
            password: server.password,
            sourceKindRaw: server.sourceKindRaw,
            colorTokenRaw: server.colorTokenRaw,
            userAgent: server.userAgent,
            preferredFormatRaw: server.preferredFormatRaw,
            customEPGURL: server.customEPGURL,
            epgOffsetMinutes: server.epgOffsetMinutes,
            createdAt: server.createdAt,
            updatedAt: now,
            isDeleted: true
        )
        metadata.serverUpdatedAtByID.removeValue(forKey: server.id.uuidString)
        metadata.removedRecentByServerID.removeValue(forKey: server.id.uuidString)
        metadata.deletedServersByID[server.id.uuidString] = tombstone
        persistMetadata()
        scheduleFullSync()
    }

    private func handleLocalCategoriesChanged(_ serverID: UUID) {
        guard !isApplyingRemoteChanges else { return }
        metadata.categoriesUpdatedAtByServerID[serverID.uuidString] = .now
        persistMetadata()
        scheduleFullSync()
    }

    private func handleLocalFavoritesChanged(_ serverID: UUID) {
        guard !isApplyingRemoteChanges else { return }
        metadata.favoritesUpdatedAtByServerID[serverID.uuidString] = .now
        persistMetadata()
        scheduleFullSync()
    }

    private func handleLocalChannelWatched(serverID: UUID, streamID: Int, watchedAt: Date) {
        guard !isApplyingRemoteChanges else { return }
        let key = serverID.uuidString
        if var removals = metadata.removedRecentByServerID[key] {
            let previousCount = removals.count
            removals.removeAll { item in
                item.streamID == streamID && watchedAt.timeIntervalSince(item.removedAt) > 0.001
            }
            if removals.count != previousCount {
                if removals.isEmpty {
                    metadata.removedRecentByServerID.removeValue(forKey: key)
                } else {
                    metadata.removedRecentByServerID[key] = removals
                }
                persistMetadata()
            }
        }
        scheduleFullSync()
    }

    private func handleLocalRecentChannelRemoved(serverID: UUID, streamID: Int, removedAt: Date) {
        guard !isApplyingRemoteChanges else { return }
        let key = serverID.uuidString
        var removals = metadata.removedRecentByServerID[key] ?? []
        if let index = removals.firstIndex(where: { $0.streamID == streamID }) {
            let maxDate = max(removals[index].removedAt, removedAt)
            removals[index] = SyncedRemovedRecentItem(streamID: streamID, removedAt: maxDate)
        } else {
            removals.append(SyncedRemovedRecentItem(streamID: streamID, removedAt: removedAt))
        }
        removals.sort {
            if $0.removedAt != $1.removedAt {
                return $0.removedAt > $1.removedAt
            }
            return $0.streamID < $1.streamID
        }
        if removals.count > 100 {
            removals = Array(removals.prefix(100))
        }
        metadata.removedRecentByServerID[key] = removals
        persistMetadata()
        scheduleFullSync()
    }

    private func handleLocalPreferencesChanged() {
        guard !isApplyingRemoteChanges else { return }
        metadata.preferencesUpdatedAt = .now
        persistMetadata()
        scheduleFullSync()
    }

    private func scheduleFullSync() {
        guard isSyncEnabled else { return }
        if isSyncInProgress {
            hasPendingLocalSync = true
            return
        }
        pushTask?.cancel()
        pushTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(800))
            guard !Task.isCancelled,
                  let self,
                  let modelContext = self.boundModelContext,
                  let appStore = self.boundAppStore,
                  let serverStore = self.boundServerStore else {
                return
            }
            await self.syncNow(modelContext: modelContext, appStore: appStore, serverStore: serverStore)
        }
    }

    // MARK: - Local Snapshot Helpers

    private struct OverrideValue: Equatable, Sendable {
        let mappedNetworkID: String?
        let mappedRegionRaw: String?
        let isHidden: Bool
    }

    private struct PreferenceValue: Equatable, Sendable {
        let preferredRegions: [String]
        let watchableOnly: Bool
        let autoPlayTopChannel: Bool
        let hardwareDeinterlace: Bool
    }

    private func buildLocalSnapshot(modelContext: ModelContext, appStore: AppStore) -> CloudSyncSnapshot {
        var snapshot = CloudSyncSnapshot()

        let activeServers = (try? modelContext.fetch(FetchDescriptor<XtreamServer>())) ?? []
        var serverPayloads: [SyncedServerPayload] = activeServers.map { server in
            let updatedAt = metadata.serverUpdatedAtByID[server.id.uuidString] ?? server.createdAt
            return SyncedServerPayload(
                id: server.id,
                name: server.name,
                baseURL: server.baseURL,
                username: server.username,
                password: server.password,
                sourceKindRaw: server.sourceKindRaw,
                colorTokenRaw: server.colorTokenRaw,
                userAgent: server.userAgent,
                preferredFormatRaw: server.preferredFormatRaw,
                customEPGURL: server.customEPGURL,
                epgOffsetMinutes: server.epgOffsetMinutes,
                createdAt: server.createdAt,
                updatedAt: updatedAt,
                isDeleted: false
            )
        }
        let activeIDs = Set(activeServers.map(\.id.uuidString))
        for (idString, tombstone) in metadata.deletedServersByID where !activeIDs.contains(idString) {
            serverPayloads.append(tombstone)
        }
        snapshot.servers = serverPayloads

        let enabledCategories = (try? modelContext.fetch(
            FetchDescriptor<LiveCategory>(
                predicate: #Predicate { $0.isEnabled == true }
            )
        )) ?? []
        var categoriesByServer: [UUID: [String]] = [:]
        for category in enabledCategories {
            categoriesByServer[category.serverID, default: []].append(category.categoryID)
        }
        for server in activeServers {
            let ids = (categoriesByServer[server.id] ?? []).sorted()
            let updatedAt = metadata.categoriesUpdatedAtByServerID[server.id.uuidString] ?? server.createdAt
            snapshot.categoriesByServerID[server.id] = SyncedCategoriesPayload(
                serverID: server.id,
                enabledCategoryIDs: ids,
                updatedAt: updatedAt
            )
        }

        let favoriteChannels = (try? modelContext.fetch(
            FetchDescriptor<LiveChannel>(
                predicate: #Predicate { $0.isFavorite == true }
            )
        )) ?? []
        var favoritesByServer: [UUID: [Int]] = [:]
        for channel in favoriteChannels {
            favoritesByServer[channel.serverID, default: []].append(channel.streamID)
        }
        for server in activeServers {
            let ids = (favoritesByServer[server.id] ?? []).sorted()
            let updatedAt = metadata.favoritesUpdatedAtByServerID[server.id.uuidString] ?? server.createdAt
            snapshot.favoritesByServerID[server.id] = SyncedFavoritesPayload(
                serverID: server.id,
                favoriteStreamIDs: ids,
                updatedAt: updatedAt
            )
        }

        let recentChannels = (try? modelContext.fetch(
            FetchDescriptor<LiveChannel>(
                predicate: #Predicate { $0.lastWatchedAt != nil }
            )
        )) ?? []
        var recentEntriesByServer: [UUID: [SyncedRecentChannelItem]] = [:]
        for channel in recentChannels {
            guard let watchedAt = channel.lastWatchedAt else { continue }
            recentEntriesByServer[channel.serverID, default: []].append(
                SyncedRecentChannelItem(streamID: channel.streamID, lastWatchedAt: watchedAt)
            )
        }
        for server in activeServers {
            let entries = (recentEntriesByServer[server.id] ?? []).sorted {
                if $0.lastWatchedAt != $1.lastWatchedAt {
                    return $0.lastWatchedAt > $1.lastWatchedAt
                }
                return $0.streamID < $1.streamID
            }
            let removals = metadata.removedRecentByServerID[server.id.uuidString] ?? []
            guard !entries.isEmpty || !removals.isEmpty else { continue }
            let updatedAt = (entries.map(\.lastWatchedAt) + removals.map(\.removedAt)).max() ?? server.createdAt
            snapshot.recentChannelsByServerID[server.id] = SyncedRecentChannelsPayload(
                serverID: server.id,
                entries: entries,
                removals: removals,
                updatedAt: updatedAt
            )
        }

        let overrides = (try? modelContext.fetch(FetchDescriptor<ChannelOverride>())) ?? []
        for overrideItem in overrides {
            let updatedAt = metadata.overrideUpdatedAtByID[overrideItem.id] ?? .distantPast
            snapshot.overridesByID[overrideItem.id] = SyncedChannelOverridePayload(
                id: overrideItem.id,
                serverID: overrideItem.serverID,
                streamID: overrideItem.streamID,
                mappedNetworkID: overrideItem.mappedNetworkID,
                mappedRegionRaw: overrideItem.mappedRegionRaw,
                isHidden: overrideItem.isHidden,
                updatedAt: updatedAt
            )
        }

        let prefStamp = metadata.preferencesUpdatedAt
            ?? (activeServers.isEmpty ? Date.distantPast : (activeServers.map(\.createdAt).max() ?? .now))
        snapshot.preferences = SyncedPreferencesPayload(
            preferredRegions: appStore.preferredRegions.map(\.rawValue),
            watchableOnly: appStore.watchableOnly,
            autoPlayTopChannel: appStore.autoPlayTopChannel,
            hardwareDeinterlace: appStore.hardwareDeinterlace,
            updatedAt: prefStamp
        )

        return snapshot
    }

    private func hasStoredCategories(serverID: UUID, modelContext: ModelContext) -> Bool {
        let count = (try? modelContext.fetchCount(
            FetchDescriptor<LiveCategory>(predicate: #Predicate { $0.serverID == serverID })
        )) ?? 0
        return count > 0
    }

    private func hasStoredChannels(serverID: UUID, modelContext: ModelContext) -> Bool {
        let count = (try? modelContext.fetchCount(
            FetchDescriptor<LiveChannel>(predicate: #Predicate { $0.serverID == serverID })
        )) ?? 0
        return count > 0
    }

    private func persistMetadata() {
        if let encoded = try? JSONEncoder().encode(metadata) {
            UserDefaults.standard.set(encoded, forKey: Self.metadataKey)
        }
    }
}
