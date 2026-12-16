import CloudKit
import Foundation

enum CloudSyncServiceError: LocalizedError {
    case invalidRecordData(String)
    case partialFailure(String)

    var errorDescription: String? {
        switch self {
        case .invalidRecordData(let message):
            message
        case .partialFailure(let message):
            message
        }
    }
}

struct CloudKitSyncService: Sendable {
    static let containerIdentifier = "iCloud.com.musaraj.WhatsOnLive"
    static let zoneID = CKRecordZone.ID(
        zoneName: "WhatsOnLiveSync",
        ownerName: CKCurrentUserDefaultName
    )

    private enum RecordType {
        static let server = "SyncedServer"
        static let categories = "SyncedServerCategories"
        static let favorites = "SyncedServerFavorites"
        static let recentChannels = "SyncedServerRecentChannels"
        static let override = "SyncedChannelOverride"
        static let preferences = "SyncedPreferences"
    }

    private struct RecentChannelsWirePayload: Codable {
        let entries: [SyncedRecentChannelItem]
        let removals: [SyncedRemovedRecentItem]

        init(entries: [SyncedRecentChannelItem], removals: [SyncedRemovedRecentItem]) {
            self.entries = entries
            self.removals = removals
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            entries = try container.decodeIfPresent([SyncedRecentChannelItem].self, forKey: .entries) ?? []
            removals = try container.decodeIfPresent([SyncedRemovedRecentItem].self, forKey: .removals) ?? []
        }
    }

    private var container: CKContainer {
        CKContainer(identifier: Self.containerIdentifier)
    }

    private var database: CKDatabase {
        container.privateCloudDatabase
    }

    func checkAccountStatus() async -> CKAccountStatus {
        do {
            return try await container.accountStatus()
        } catch {
            return .couldNotDetermine
        }
    }

    func ensureZoneExists() async throws {
        let zone = CKRecordZone(zoneID: Self.zoneID)
        do {
            _ = try await database.modifyRecordZones(saving: [zone], deleting: [])
        } catch let error as CKError where error.code == .zoneNotFound {
            _ = try await database.save(zone)
        }
    }

    func fetchAllRecords() async throws -> CloudSyncSnapshot {
        do {
            var snapshot = CloudSyncSnapshot()
            var changeToken: CKServerChangeToken?
            var moreComing = false

            repeat {
                let batch = try await database.recordZoneChanges(
                    inZoneWith: Self.zoneID,
                    since: changeToken
                )
                for (_, result) in batch.modificationResultsByID {
                    if case .success(let modification) = result {
                        applyRecord(modification.record, into: &snapshot)
                    }
                }
                changeToken = batch.changeToken
                moreComing = batch.moreComing
            } while moreComing

            return snapshot
        } catch let error as CKError where error.code == .zoneNotFound || error.code == .userDeletedZone {
            try await ensureZoneExists()
            return CloudSyncSnapshot()
        }
    }

    func savePayloads(
        servers: [SyncedServerPayload] = [],
        categories: [SyncedCategoriesPayload] = [],
        favorites: [SyncedFavoritesPayload] = [],
        recentChannels: [SyncedRecentChannelsPayload] = [],
        overrides: [SyncedChannelOverridePayload] = [],
        preferences: SyncedPreferencesPayload? = nil
    ) async throws {
        var records: [CKRecord] = []
        records.reserveCapacity(
            servers.count + categories.count + favorites.count + recentChannels.count + overrides.count + 1
        )

        for server in servers {
            records.append(try makeServerRecord(from: server))
        }
        for category in categories {
            records.append(try makeCategoriesRecord(from: category))
        }
        for favorite in favorites {
            records.append(try makeFavoritesRecord(from: favorite))
        }
        for recent in recentChannels {
            records.append(try makeRecentChannelsRecord(from: recent))
        }
        for overrideItem in overrides {
            records.append(makeOverrideRecord(from: overrideItem))
        }
        if let preferences {
            records.append(try makePreferencesRecord(from: preferences))
        }

        guard !records.isEmpty else { return }

        try await ensureZoneExists()

        // Process in manageable CloudKit batches (< 200 records per request).
        for start in stride(from: 0, to: records.count, by: 150) {
            let chunk = Array(records[start..<min(start + 150, records.count)])
            let response = try await database.modifyRecords(
                saving: chunk,
                deleting: [],
                savePolicy: .allKeys,
                atomically: true
            )
            for (_, result) in response.saveResults {
                if case .failure(let error) = result {
                    throw error
                }
            }
        }
    }

    // MARK: - Record Construction

    private func makeServerRecord(from payload: SyncedServerPayload) throws -> CKRecord {
        let recordID = CKRecord.ID(
            recordName: "server:\(payload.id.uuidString)",
            zoneID: Self.zoneID
        )
        let record = CKRecord(recordType: RecordType.server, recordID: recordID)
        record["serverID"] = payload.id.uuidString as NSString
        record["name"] = payload.name as NSString
        record["baseURL"] = payload.baseURL as NSString
        record["username"] = payload.username as NSString
        record.encryptedValues["password"] = payload.password.isEmpty ? nil : (payload.password as NSString)
        record["sourceKindRaw"] = payload.sourceKindRaw as NSString
        record["colorTokenRaw"] = payload.colorTokenRaw as NSString
        record["userAgent"] = payload.userAgent as NSString
        record["preferredFormatRaw"] = payload.preferredFormatRaw as NSString
        record["customEPGURL"] = payload.customEPGURL as NSString
        record["epgOffsetMinutes"] = NSNumber(value: payload.epgOffsetMinutes)
        record["createdAt"] = payload.createdAt as NSDate
        record["updatedAt"] = payload.updatedAt as NSDate
        record["isDeleted"] = NSNumber(value: payload.isDeleted ? 1 : 0)
        return record
    }

    private func makeCategoriesRecord(from payload: SyncedCategoriesPayload) throws -> CKRecord {
        let recordID = CKRecord.ID(
            recordName: "categories:\(payload.serverID.uuidString)",
            zoneID: Self.zoneID
        )
        let record = CKRecord(recordType: RecordType.categories, recordID: recordID)
        let jsonData = try JSONEncoder().encode(payload.enabledCategoryIDs)
        guard let jsonString = String(data: jsonData, encoding: .utf8) else {
            throw CloudSyncServiceError.invalidRecordData("Failed to encode synced categories.")
        }
        record["serverID"] = payload.serverID.uuidString as NSString
        record["enabledCategoryIDsJSON"] = jsonString as NSString
        record["updatedAt"] = payload.updatedAt as NSDate
        return record
    }

    private func makeFavoritesRecord(from payload: SyncedFavoritesPayload) throws -> CKRecord {
        let recordID = CKRecord.ID(
            recordName: "favorites:\(payload.serverID.uuidString)",
            zoneID: Self.zoneID
        )
        let record = CKRecord(recordType: RecordType.favorites, recordID: recordID)
        let jsonData = try JSONEncoder().encode(payload.favoriteStreamIDs)
        guard let jsonString = String(data: jsonData, encoding: .utf8) else {
            throw CloudSyncServiceError.invalidRecordData("Failed to encode synced favorites.")
        }
        record["serverID"] = payload.serverID.uuidString as NSString
        record["favoriteStreamIDsJSON"] = jsonString as NSString
        record["updatedAt"] = payload.updatedAt as NSDate
        return record
    }

    private func makeRecentChannelsRecord(from payload: SyncedRecentChannelsPayload) throws -> CKRecord {
        let recordID = CKRecord.ID(
            recordName: "recent:\(payload.serverID.uuidString)",
            zoneID: Self.zoneID
        )
        let record = CKRecord(recordType: RecordType.recentChannels, recordID: recordID)
        let wire = RecentChannelsWirePayload(entries: payload.entries, removals: payload.removals)
        let jsonData = try JSONEncoder().encode(wire)
        guard let jsonString = String(data: jsonData, encoding: .utf8) else {
            throw CloudSyncServiceError.invalidRecordData("Failed to encode synced recent channels.")
        }
        record["serverID"] = payload.serverID.uuidString as NSString
        record["recentChannelsJSON"] = jsonString as NSString
        record["updatedAt"] = payload.updatedAt as NSDate
        return record
    }

    private func makeOverrideRecord(from payload: SyncedChannelOverridePayload) -> CKRecord {
        let recordID = CKRecord.ID(
            recordName: "override:\(payload.id)",
            zoneID: Self.zoneID
        )
        let record = CKRecord(recordType: RecordType.override, recordID: recordID)
        record["overrideID"] = payload.id as NSString
        record["serverID"] = payload.serverID.uuidString as NSString
        record["streamID"] = NSNumber(value: payload.streamID)
        record["mappedNetworkID"] = (payload.mappedNetworkID ?? "") as NSString
        record["mappedRegionRaw"] = (payload.mappedRegionRaw ?? "") as NSString
        record["isHidden"] = NSNumber(value: payload.isHidden ? 1 : 0)
        record["updatedAt"] = payload.updatedAt as NSDate
        return record
    }

    private func makePreferencesRecord(from payload: SyncedPreferencesPayload) throws -> CKRecord {
        let recordID = CKRecord.ID(
            recordName: "preferences:global",
            zoneID: Self.zoneID
        )
        let record = CKRecord(recordType: RecordType.preferences, recordID: recordID)
        let jsonData = try JSONEncoder().encode(payload.preferredRegions)
        guard let jsonString = String(data: jsonData, encoding: .utf8) else {
            throw CloudSyncServiceError.invalidRecordData("Failed to encode synced preferences.")
        }
        record["preferredRegionsJSON"] = jsonString as NSString
        record["watchableOnly"] = NSNumber(value: payload.watchableOnly ? 1 : 0)
        record["autoPlayTopChannel"] = NSNumber(value: payload.autoPlayTopChannel ? 1 : 0)
        record["hardwareDeinterlace"] = NSNumber(value: payload.hardwareDeinterlace ? 1 : 0)
        record["updatedAt"] = payload.updatedAt as NSDate
        return record
    }

    // MARK: - Record Decoding

    private func applyRecord(_ record: CKRecord, into snapshot: inout CloudSyncSnapshot) {
        switch record.recordType {
        case RecordType.server:
            guard let idString = record["serverID"] as? String,
                  let id = UUID(uuidString: idString),
                  let name = record["name"] as? String,
                  let baseURL = record["baseURL"] as? String else {
                return
            }
            let username = (record["username"] as? String) ?? ""
            let password = (record.encryptedValues["password"] as? String) ?? ""
            let sourceKindRaw = (record["sourceKindRaw"] as? String) ?? ServerSourceKind.xtream.rawValue
            let isDeleted = ((record["isDeleted"] as? NSNumber)?.intValue ?? 0) != 0
            let payload = SyncedServerPayload(
                id: id,
                name: name,
                baseURL: baseURL,
                username: username,
                password: password,
                sourceKindRaw: sourceKindRaw,
                colorTokenRaw: (record["colorTokenRaw"] as? String) ?? ServerColorToken.blue.rawValue,
                userAgent: (record["userAgent"] as? String) ?? "",
                preferredFormatRaw: (record["preferredFormatRaw"] as? String) ?? StreamOutputFormat.auto.rawValue,
                customEPGURL: (record["customEPGURL"] as? String) ?? "",
                epgOffsetMinutes: (record["epgOffsetMinutes"] as? NSNumber)?.intValue ?? 0,
                createdAt: (record["createdAt"] as? Date) ?? record.creationDate ?? .now,
                updatedAt: (record["updatedAt"] as? Date) ?? record.modificationDate ?? .now,
                isDeleted: isDeleted
            )
            snapshot.servers.append(payload)

        case RecordType.categories:
            guard let idString = record["serverID"] as? String,
                  let serverID = UUID(uuidString: idString),
                  let json = record["enabledCategoryIDsJSON"] as? String,
                  let data = json.data(using: .utf8),
                  let ids = try? JSONDecoder().decode([String].self, from: data) else {
                return
            }
            let updatedAt = (record["updatedAt"] as? Date) ?? record.modificationDate ?? .now
            snapshot.categoriesByServerID[serverID] = SyncedCategoriesPayload(
                serverID: serverID,
                enabledCategoryIDs: ids.sorted(),
                updatedAt: updatedAt
            )

        case RecordType.favorites:
            guard let idString = record["serverID"] as? String,
                  let serverID = UUID(uuidString: idString),
                  let json = record["favoriteStreamIDsJSON"] as? String,
                  let data = json.data(using: .utf8),
                  let ids = try? JSONDecoder().decode([Int].self, from: data) else {
                return
            }
            let updatedAt = (record["updatedAt"] as? Date) ?? record.modificationDate ?? .now
            snapshot.favoritesByServerID[serverID] = SyncedFavoritesPayload(
                serverID: serverID,
                favoriteStreamIDs: ids.sorted(),
                updatedAt: updatedAt
            )

        case RecordType.recentChannels:
            guard let idString = record["serverID"] as? String,
                  let serverID = UUID(uuidString: idString),
                  let json = record["recentChannelsJSON"] as? String,
                  let data = json.data(using: .utf8),
                  let wire = try? JSONDecoder().decode(RecentChannelsWirePayload.self, from: data) else {
                return
            }
            let updatedAt = (record["updatedAt"] as? Date) ?? record.modificationDate ?? .now
            snapshot.recentChannelsByServerID[serverID] = SyncedRecentChannelsPayload(
                serverID: serverID,
                entries: wire.entries,
                removals: wire.removals,
                updatedAt: updatedAt
            )

        case RecordType.override:
            guard let overrideID = record["overrideID"] as? String,
                  let serverIDString = record["serverID"] as? String,
                  let serverID = UUID(uuidString: serverIDString),
                  let streamID = (record["streamID"] as? NSNumber)?.intValue else {
                return
            }
            let networkRaw = (record["mappedNetworkID"] as? String) ?? ""
            let regionRaw = (record["mappedRegionRaw"] as? String) ?? ""
            let payload = SyncedChannelOverridePayload(
                id: overrideID,
                serverID: serverID,
                streamID: streamID,
                mappedNetworkID: networkRaw.isEmpty ? nil : networkRaw,
                mappedRegionRaw: regionRaw.isEmpty ? nil : regionRaw,
                isHidden: ((record["isHidden"] as? NSNumber)?.intValue ?? 0) != 0,
                updatedAt: (record["updatedAt"] as? Date) ?? record.modificationDate ?? .now
            )
            snapshot.overridesByID[overrideID] = payload

        case RecordType.preferences:
            guard let json = record["preferredRegionsJSON"] as? String,
                  let data = json.data(using: .utf8),
                  let regions = try? JSONDecoder().decode([String].self, from: data) else {
                return
            }
            let updatedAt = (record["updatedAt"] as? Date) ?? record.modificationDate ?? .now
            snapshot.preferences = SyncedPreferencesPayload(
                preferredRegions: regions,
                watchableOnly: ((record["watchableOnly"] as? NSNumber)?.intValue ?? 0) != 0,
                autoPlayTopChannel: ((record["autoPlayTopChannel"] as? NSNumber)?.intValue ?? 1) != 0,
                hardwareDeinterlace: ((record["hardwareDeinterlace"] as? NSNumber)?.intValue ?? 1) != 0,
                updatedAt: updatedAt
            )

        default:
            break
        }
    }
}
