import Foundation

enum MergeResolution<T: Equatable & Sendable>: Equatable, Sendable {
    case keepLocalOnly(T)
    case pushLocal(T)
    case applyRemote(T)
    case inSync
}

struct ServerMergeResult: Equatable, Sendable {
    var serversToUpsert: [SyncedServerPayload] = []
    var serverIDsToDelete: [UUID] = []
    var serversToPush: [SyncedServerPayload] = []
}

struct RecentChannelsMergeResult: Equatable, Sendable {
    var mergedEntriesByServerID: [UUID: [SyncedRecentChannelItem]] = [:]
    var mergedRemovalsByServerID: [UUID: [SyncedRemovedRecentItem]] = [:]
    var serverIDsToApplyLocally: [UUID] = []
    var payloadsToPush: [SyncedRecentChannelsPayload] = []
}

enum CloudSyncMergeEngine {
    private static let clockSkewTolerance: TimeInterval = 0.001

    static func mergeServers(
        local: [SyncedServerPayload],
        remote: [SyncedServerPayload]
    ) -> ServerMergeResult {
        let localByID = Dictionary(uniqueKeysWithValues: local.map { ($0.id, $0) })
        let remoteByID = Dictionary(uniqueKeysWithValues: remote.map { ($0.id, $0) })
        let allIDs = Set(localByID.keys).union(remoteByID.keys)

        var result = ServerMergeResult()

        for id in allIDs.sorted(by: { $0.uuidString < $1.uuidString }) {
            switch (localByID[id], remoteByID[id]) {
            case (.some(let localItem), nil):
                result.serversToPush.append(localItem)

            case (nil, .some(let remoteItem)):
                if !remoteItem.isDeleted {
                    result.serversToUpsert.append(remoteItem)
                }

            case (.some(let localItem), .some(let remoteItem)):
                let delta = remoteItem.updatedAt.timeIntervalSince(localItem.updatedAt)
                if delta > clockSkewTolerance {
                    if remoteItem.isDeleted {
                        if !localItem.isDeleted {
                            result.serverIDsToDelete.append(id)
                        }
                    } else {
                        result.serversToUpsert.append(remoteItem)
                    }
                } else if delta < -clockSkewTolerance {
                    result.serversToPush.append(localItem)
                } else if localItem != remoteItem {
                    // Deterministic tie-breaker: prefer deletion tombstone, else remote.
                    if remoteItem.isDeleted && !localItem.isDeleted {
                        result.serverIDsToDelete.append(id)
                    } else if localItem.isDeleted && !remoteItem.isDeleted {
                        result.serversToPush.append(localItem)
                    } else if !remoteItem.isDeleted {
                        result.serversToUpsert.append(remoteItem)
                    }
                }

            case (nil, nil):
                break
            }
        }

        return result
    }

    static func resolve<T: Equatable & Sendable>(
        local: T?,
        remote: T?,
        localUpdatedAt: Date?,
        remoteUpdatedAt: Date?
    ) -> MergeResolution<T> {
        switch (local, remote) {
        case (.some(let localValue), nil):
            return .keepLocalOnly(localValue)

        case (nil, .some(let remoteValue)):
            return .applyRemote(remoteValue)

        case (nil, nil):
            return .inSync

        case (.some(let localValue), .some(let remoteValue)):
            if localValue == remoteValue {
                return .inSync
            }
            let localDate = localUpdatedAt ?? .distantPast
            let remoteDate = remoteUpdatedAt ?? .distantPast
            let delta = remoteDate.timeIntervalSince(localDate)
            if delta > clockSkewTolerance {
                return .applyRemote(remoteValue)
            } else if delta < -clockSkewTolerance {
                return .pushLocal(localValue)
            } else {
                return .applyRemote(remoteValue)
            }
        }
    }

    static func mergeRecentChannels(
        activeServerIDs: Set<UUID>,
        serversWithLocalChannels: Set<UUID>,
        localByServerID: [UUID: SyncedRecentChannelsPayload],
        remoteByServerID: [UUID: SyncedRecentChannelsPayload],
        maxTotalEntries: Int = 30,
        maxRemovalsPerServer: Int = 100,
        now: Date = .now
    ) -> RecentChannelsMergeResult {
        struct CandidateEntry {
            let serverID: UUID
            let streamID: Int
            let lastWatchedAt: Date
        }

        let sortedServerIDs = activeServerIDs.sorted { $0.uuidString < $1.uuidString }
        var allActiveCandidates: [CandidateEntry] = []
        var localWatchesByServerID: [UUID: [Int: Date]] = [:]
        var mergedRemovalsByServerID: [UUID: [SyncedRemovedRecentItem]] = [:]

        for serverID in sortedServerIDs {
            let localPayload = localByServerID[serverID]
            let remotePayload = remoteByServerID[serverID]

            let localWatches: [Int: Date] = if serversWithLocalChannels.contains(serverID) {
                deduplicatedTimestamps(localPayload?.entries ?? [], id: \.streamID, date: \.lastWatchedAt)
            } else {
                [:]
            }
            localWatchesByServerID[serverID] = localWatches

            let localRemovals = deduplicatedTimestamps(localPayload?.removals ?? [], id: \.streamID, date: \.removedAt)
            let remoteWatches = deduplicatedTimestamps(remotePayload?.entries ?? [], id: \.streamID, date: \.lastWatchedAt)
            let remoteRemovals = deduplicatedTimestamps(remotePayload?.removals ?? [], id: \.streamID, date: \.removedAt)

            let allStreamIDs = Set(localWatches.keys)
                .union(localRemovals.keys)
                .union(remoteWatches.keys)
                .union(remoteRemovals.keys)

            var serverRemovals: [SyncedRemovedRecentItem] = []

            for streamID in allStreamIDs {
                let latestWatch = maxOptionalDate(localWatches[streamID], remoteWatches[streamID])
                let latestRemoval = maxOptionalDate(localRemovals[streamID], remoteRemovals[streamID])

                switch (latestWatch, latestRemoval) {
                case (.some(let watchDate), .some(let removalDate)):
                    if watchDate.timeIntervalSince(removalDate) > clockSkewTolerance {
                        allActiveCandidates.append(
                            CandidateEntry(serverID: serverID, streamID: streamID, lastWatchedAt: watchDate)
                        )
                    } else {
                        serverRemovals.append(SyncedRemovedRecentItem(streamID: streamID, removedAt: removalDate))
                    }
                case (.some(let watchDate), nil):
                    allActiveCandidates.append(
                        CandidateEntry(serverID: serverID, streamID: streamID, lastWatchedAt: watchDate)
                    )
                case (nil, .some(let removalDate)):
                    serverRemovals.append(SyncedRemovedRecentItem(streamID: streamID, removedAt: removalDate))
                case (nil, nil):
                    break
                }
            }

            if !serverRemovals.isEmpty {
                let cappedRemovals = serverRemovals
                    .sorted {
                        if $0.removedAt != $1.removedAt {
                            return $0.removedAt > $1.removedAt
                        }
                        return $0.streamID < $1.streamID
                    }
                    .prefix(max(0, maxRemovalsPerServer))
                mergedRemovalsByServerID[serverID] = Array(cappedRemovals)
            }
        }

        let retainedCandidates = allActiveCandidates
            .sorted {
                if $0.lastWatchedAt != $1.lastWatchedAt {
                    return $0.lastWatchedAt > $1.lastWatchedAt
                }
                return "\($0.serverID.uuidString):\($0.streamID)" < "\($1.serverID.uuidString):\($1.streamID)"
            }
            .prefix(max(0, maxTotalEntries))

        var mergedEntriesByServerID: [UUID: [SyncedRecentChannelItem]] = [:]
        for candidate in retainedCandidates {
            mergedEntriesByServerID[candidate.serverID, default: []].append(
                SyncedRecentChannelItem(streamID: candidate.streamID, lastWatchedAt: candidate.lastWatchedAt)
            )
        }
        for (serverID, entries) in mergedEntriesByServerID {
            mergedEntriesByServerID[serverID] = entries.sorted {
                if $0.lastWatchedAt != $1.lastWatchedAt {
                    return $0.lastWatchedAt > $1.lastWatchedAt
                }
                return $0.streamID < $1.streamID
            }
        }

        var result = RecentChannelsMergeResult()
        for serverID in sortedServerIDs {
            let mergedEntries = mergedEntriesByServerID[serverID] ?? []
            let mergedRemovals = mergedRemovalsByServerID[serverID] ?? []
            if !mergedEntries.isEmpty {
                result.mergedEntriesByServerID[serverID] = mergedEntries
            }
            if !mergedRemovals.isEmpty {
                result.mergedRemovalsByServerID[serverID] = mergedRemovals
            }

            let mergedEntriesMap = Dictionary(uniqueKeysWithValues: mergedEntries.map { ($0.streamID, $0.lastWatchedAt) })
            let mergedRemovalsMap = Dictionary(uniqueKeysWithValues: mergedRemovals.map { ($0.streamID, $0.removedAt) })

            if serversWithLocalChannels.contains(serverID) {
                let localEntriesMap = localWatchesByServerID[serverID] ?? [:]
                if !timestampsMatch(localEntriesMap, mergedEntriesMap) {
                    result.serverIDsToApplyLocally.append(serverID)
                }
            } else if !mergedEntries.isEmpty {
                result.serverIDsToApplyLocally.append(serverID)
            }

            let remotePayload = remoteByServerID[serverID]
            let shouldPush: Bool
            if let remotePayload {
                let remoteEntriesMap = deduplicatedTimestamps(remotePayload.entries, id: \.streamID, date: \.lastWatchedAt)
                let remoteRemovalsMap = deduplicatedTimestamps(remotePayload.removals, id: \.streamID, date: \.removedAt)
                shouldPush = !timestampsMatch(remoteEntriesMap, mergedEntriesMap)
                    || !timestampsMatch(remoteRemovalsMap, mergedRemovalsMap)
            } else {
                shouldPush = !mergedEntries.isEmpty || !mergedRemovals.isEmpty
            }

            if shouldPush {
                let updatedAt = (mergedEntries.map(\.lastWatchedAt) + mergedRemovals.map(\.removedAt)).max() ?? now
                result.payloadsToPush.append(
                    SyncedRecentChannelsPayload(
                        serverID: serverID,
                        entries: mergedEntries,
                        removals: mergedRemovals,
                        updatedAt: updatedAt
                    )
                )
            }
        }

        return result
    }

    private static func deduplicatedTimestamps<Item>(
        _ items: [Item],
        id: KeyPath<Item, Int>,
        date: KeyPath<Item, Date>
    ) -> [Int: Date] {
        var map: [Int: Date] = [:]
        map.reserveCapacity(items.count)
        for item in items {
            let key = item[keyPath: id]
            let value = item[keyPath: date]
            if let existing = map[key] {
                if value > existing {
                    map[key] = value
                }
            } else {
                map[key] = value
            }
        }
        return map
    }

    private static func maxOptionalDate(_ lhs: Date?, _ rhs: Date?) -> Date? {
        switch (lhs, rhs) {
        case (.some(let l), .some(let r)): max(l, r)
        case (.some(let l), nil): l
        case (nil, .some(let r)): r
        case (nil, nil): nil
        }
    }

    private static func timestampsMatch(_ lhs: [Int: Date], _ rhs: [Int: Date]) -> Bool {
        guard lhs.count == rhs.count else { return false }
        for (key, lhsDate) in lhs {
            guard let rhsDate = rhs[key],
                  abs(lhsDate.timeIntervalSince(rhsDate)) <= clockSkewTolerance else {
                return false
            }
        }
        return true
    }
}
