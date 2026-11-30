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
}
