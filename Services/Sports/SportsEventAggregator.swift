import Foundation

enum SportsEventAggregator {
    private static let mergeWindowSeconds: TimeInterval = 5400

    static func aggregate(
        editorsPicks: [SportsEvent],
        premiumEvents: [SportsEvent],
        ppvEvents: [SportsEvent]
    ) -> [SportsEvent] {
        var combined: [SportsEvent] = editorsPicks.map { pick in
            SportsEvent(
                id: pick.id,
                title: pick.title,
                subtitle: pick.subtitle,
                description: pick.description,
                sportType: pick.sportType,
                competition: pick.competition,
                startAt: pick.startAt,
                endAt: pick.endAt,
                broadcasts: pick.broadcasts,
                isPPV: pick.isPPV,
                isEditorsPick: true
            )
        }

        for incoming in premiumEvents + ppvEvents {
            if let existingIndex = matchingIndex(for: incoming, in: combined) {
                combined[existingIndex] = merge(existing: combined[existingIndex], incoming: incoming)
            } else {
                combined.append(incoming)
            }
        }

        return combined.sorted { $0.startAt < $1.startAt }
    }

    private static func matchingIndex(for incoming: SportsEvent, in existing: [SportsEvent]) -> Int? {
        let incomingKey = MatchupTextParser.canonicalMatchupKey(for: incoming.displayTitle)
        for (index, candidate) in existing.enumerated() {
            guard abs(candidate.startAt.timeIntervalSince(incoming.startAt)) <= mergeWindowSeconds else {
                continue
            }

            if let incomingKey,
               let candidateKey = MatchupTextParser.canonicalMatchupKey(for: candidate.displayTitle),
               incomingKey == candidateKey {
                return index
            }

            if MatchupTextParser.matchesEventTitle(candidate.displayTitle, againstChannelName: incoming.displayTitle),
               MatchupTextParser.matchesEventTitle(incoming.displayTitle, againstChannelName: candidate.displayTitle) {
                return index
            }
        }
        return nil
    }

    private static func merge(existing: SportsEvent, incoming: SportsEvent) -> SportsEvent {
        var mergedBroadcasts = existing.broadcasts
        var seenKeys = Set(mergedBroadcasts.map(broadcastDedupeKey))

        for broadcast in incoming.broadcasts {
            let key = broadcastDedupeKey(broadcast)
            if seenKeys.insert(key).inserted {
                mergedBroadcasts.append(broadcast)
            }
        }

        return SportsEvent(
            id: existing.id,
            title: existing.title,
            subtitle: existing.subtitle ?? incoming.subtitle,
            description: existing.description ?? incoming.description,
            sportType: existing.sportType ?? incoming.sportType,
            competition: existing.competition ?? incoming.competition,
            startAt: min(existing.startAt, incoming.startAt),
            endAt: max(existing.endAt, incoming.endAt),
            broadcasts: mergedBroadcasts,
            isPPV: existing.isPPV || incoming.isPPV,
            isEditorsPick: existing.isEditorsPick || incoming.isEditorsPick
        )
    }

    private static func broadcastDedupeKey(_ broadcast: EventBroadcast) -> String {
        "\(broadcast.region.rawValue)|\(broadcast.canonicalNetworkID ?? broadcast.channelName.lowercased())"
    }
}
