import Foundation
import Observation

@Observable
@MainActor
final class StreamHealthTracker {
    private var statuses: [String: StreamHealthStatus] = [:]

    func recordSuccess(channelID: String) {
        statuses[channelID] = .healthy
    }

    func recordFailure(channelID: String, reason: String) {
        statuses[channelID] = .failed(.now, reason)
    }

    func status(for channelID: String) -> StreamHealthStatus {
        statuses[channelID] ?? .unknown
    }

    func isRecentlyFailed(
        _ channelID: String,
        within interval: TimeInterval = 300,
        at now: Date = .now
    ) -> Bool {
        guard case .failed(let failedAt, _) = statuses[channelID] else {
            return false
        }
        return now.timeIntervalSince(failedAt) < interval
    }

    func nextHealthyChannel(
        after currentChannelID: String?,
        in channels: [MatchedChannel]
    ) -> MatchedChannel? {
        guard !channels.isEmpty else { return nil }
        let startIndex: Int
        if let currentChannelID,
           let idx = channels.firstIndex(where: { $0.channel.id == currentChannelID }) {
            startIndex = idx
        } else {
            startIndex = -1
        }

        let orderedCandidates: [MatchedChannel]
        if startIndex >= 0 {
            let tail = Array(channels.dropFirst(startIndex + 1))
            let head = Array(channels.prefix(startIndex))
            orderedCandidates = tail + head
        } else {
            orderedCandidates = channels
        }

        if let healthyCandidate = orderedCandidates.first(where: { !isRecentlyFailed($0.channel.id) }) {
            return healthyCandidate
        }
        return orderedCandidates.first
    }
}
