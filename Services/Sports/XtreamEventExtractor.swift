import Foundation

enum XtreamEventExtractor {
    private struct ChannelCandidate {
        let channel: LiveChannelSnapshot
        let extracted: ExtractedPPVEvent
        let startAt: Date
        let endAt: Date
        let descriptionText: String?
    }

    static func extractEvents(
        from channels: [LiveChannelSnapshot],
        epgProgramsByKey: [String: [EPGProgramSnapshot]],
        now: Date
    ) -> [SportsEvent] {
        var candidatesByKey: [String: [ChannelCandidate]] = [:]

        for channel in channels {
            if SportsCategoryDetector.isAdultCategory(channel.categoryName) ||
                SportsCategoryDetector.isAdultCategory(channel.name) {
                continue
            }

            let isPPV = channel.isEventChannel || PPVChannelClassifier.isPPVOrEventChannel(
                name: channel.name,
                categoryName: channel.categoryName
            )
            guard isPPV else { continue }

            if let extracted = PPVChannelClassifier.extractEventInfo(
                from: channel.name,
                categoryName: channel.categoryName
            ) {
                let candidate = ChannelCandidate(
                    channel: channel,
                    extracted: extracted,
                    startAt: now.addingTimeInterval(-300),
                    endAt: now.addingTimeInterval(3 * 3600),
                    descriptionText: nil
                )
                candidatesByKey[extracted.canonicalKey, default: []].append(candidate)
                continue
            }

            let epgID = HeyWhatsOnClient.stripProviderPrefix(from: channel.epgChannelID)
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            guard !epgID.isEmpty else { continue }

            let epgKey = "\(channel.serverID.uuidString):\(epgID)"
            if let liveProgram = epgProgramsByKey[epgKey]?.first(where: { $0.isLive(at: now) }),
               let extracted = PPVChannelClassifier.extractEventInfo(
                   from: liveProgram.title,
                   categoryName: channel.categoryName
               ) {
                let candidate = ChannelCandidate(
                    channel: channel,
                    extracted: extracted,
                    startAt: liveProgram.startAt,
                    endAt: liveProgram.endAt,
                    descriptionText: liveProgram.descriptionText
                )
                candidatesByKey[extracted.canonicalKey, default: []].append(candidate)
            }
        }

        var events: [SportsEvent] = []
        events.reserveCapacity(candidatesByKey.count)

        for (canonicalKey, group) in candidatesByKey {
            guard let lead = group.first else { continue }
            let startAt = group.map(\.startAt).min() ?? lead.startAt
            let endAt = group.map(\.endAt).max() ?? lead.endAt
            let descriptionText = group.compactMap(\.descriptionText).first

            var seenBroadcastKeys = Set<String>()
            var broadcasts: [EventBroadcast] = []
            for entry in group {
                let ch = entry.channel
                let dedupeKey = "\(ch.region.rawValue)|\(ch.canonicalNetworkID ?? ch.normalizedName.lowercased())|\(ch.id)"
                guard seenBroadcastKeys.insert(dedupeKey).inserted else { continue }

                broadcasts.append(
                    EventBroadcast(
                        id: "ppv:\(canonicalKey):\(ch.id)",
                        country: ch.region.displayName,
                        region: ch.region,
                        channelID: ch.epgChannelID.isEmpty ? ch.id : ch.epgChannelID,
                        strippedChannelID: HeyWhatsOnClient.stripProviderPrefix(from: ch.epgChannelID),
                        channelName: ch.normalizedName,
                        canonicalNetworkID: ch.canonicalNetworkID,
                        sourceTitle: entry.extracted.title,
                        startAt: entry.startAt,
                        endAt: entry.endAt
                    )
                )
            }

            events.append(
                SportsEvent(
                    id: "ppv:\(canonicalKey)",
                    title: lead.extracted.title,
                    subtitle: nil,
                    description: descriptionText,
                    sportType: lead.extracted.sportType,
                    competition: lead.extracted.competition,
                    startAt: startAt,
                    endAt: endAt,
                    broadcasts: broadcasts,
                    isPPV: true
                )
            )
        }

        return events.sorted { $0.startAt < $1.startAt }
    }
}
