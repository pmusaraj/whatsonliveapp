#if os(tvOS)
import Foundation
import SwiftData

struct TVChannelSession: Identifiable, Hashable, Sendable {
    let id: String
    let initialChannel: MatchedChannel
    let channels: [MatchedChannel]
    let contextTitle: String?

    static func build(
        initialChannelID: String,
        orderedChannelIDs: [String],
        maxWindow: Int = 80,
        contextTitle: String?,
        modelContext: ModelContext,
        serversByID: [UUID: XtreamServer]
    ) -> TVChannelSession? {
        let dedupedIDs: [String] = {
            var seen = Set<String>()
            var ordered: [String] = []
            ordered.reserveCapacity(orderedChannelIDs.count)
            for channelID in orderedChannelIDs where seen.insert(channelID).inserted {
                ordered.append(channelID)
            }
            if seen.insert(initialChannelID).inserted {
                ordered.insert(initialChannelID, at: 0)
            }
            return ordered
        }()

        let windowIDs: [String]
        if dedupedIDs.count <= maxWindow {
            windowIDs = dedupedIDs
        } else if let center = dedupedIDs.firstIndex(of: initialChannelID) {
            let half = maxWindow / 2
            var start = max(center - half, 0)
            var end = min(start + maxWindow, dedupedIDs.count)
            if end - start < maxWindow {
                start = max(end - maxWindow, 0)
                end = min(start + maxWindow, dedupedIDs.count)
            }
            windowIDs = Array(dedupedIDs[start..<end])
        } else {
            windowIDs = Array(dedupedIDs.prefix(maxWindow))
        }

        let targetIDs = windowIDs
        let descriptor = FetchDescriptor<LiveChannel>(
            predicate: #Predicate { targetIDs.contains($0.id) }
        )
        let fetched = (try? modelContext.fetch(descriptor)) ?? []
        let byID = Dictionary(uniqueKeysWithValues: fetched.map { ($0.id, $0) })

        var built: [MatchedChannel] = []
        built.reserveCapacity(windowIDs.count)
        for channelID in windowIDs {
            guard let channel = byID[channelID],
                  let server = serversByID[channel.serverID] else {
                continue
            }
            built.append(
                MatchedChannel(
                    id: channel.id,
                    channel: channel.toSnapshot(),
                    serverName: server.name,
                    serverColorToken: server.colorToken,
                    preferredFormat: server.preferredFormat,
                    matchTier: .networkMatch,
                    matchReason: channel.categoryName.isEmpty ? "Live Channel" : channel.categoryName,
                    score: 0
                )
            )
        }

        guard let initial = built.first(where: { $0.id == initialChannelID }) ?? built.first else {
            return nil
        }

        return TVChannelSession(
            id: initial.id,
            initialChannel: initial,
            channels: built,
            contextTitle: contextTitle
        )
    }
}
#endif
