import Foundation
import Observation

@Observable
@MainActor
final class RadioGridStore {
    private let feedClient: HeyWhatsOnClient

    private(set) var stations: [RadioStation] = BuiltInRadioStations.all
    private(set) var multiplexes: [RadioMultiplexShow] = []
    private(set) var events: [SoccerRadioEvent] = []
    private(set) var matchedStationsByID: [String: [MatchedRadioStation]] = [:]
    private(set) var generatedAt: Date?
    private(set) var lastRefreshedAt: Date?
    private(set) var isLoading = false

    @ObservationIgnored private var matchGeneration = 0

    init(feedClient: HeyWhatsOnClient = HeyWhatsOnClient()) {
        self.feedClient = feedClient
    }

    func refreshFeed(
        forceRefresh: Bool,
        channels: [LiveChannelSnapshot],
        serversByID: [UUID: ServerSummary],
        preferredLanguages: [BroadcastLanguage]
    ) async {
        isLoading = true
        defer { isLoading = false }

        if let result = await feedClient.fetchLiveSoccerRadioFeed(forceRefresh: forceRefresh) {
            stations = result.stations.isEmpty ? BuiltInRadioStations.all : result.stations
            multiplexes = result.multiplexes
            events = result.events
            generatedAt = result.generatedAt
            lastRefreshedAt = result.fetchedAt
        } else if stations.isEmpty {
            stations = BuiltInRadioStations.all
        }

        await rematch(
            channels: channels,
            serversByID: serversByID,
            preferredLanguages: preferredLanguages
        )
    }

    func rematch(
        channels: [LiveChannelSnapshot],
        serversByID: [UUID: ServerSummary],
        preferredLanguages: [BroadcastLanguage]
    ) async {
        matchGeneration += 1
        let generation = matchGeneration
        let currentStations = stations

        let computed = await Task.detached(priority: .utility) {
            RadioStationMatcher.match(
                stations: currentStations,
                channels: channels,
                serversByID: serversByID,
                preferredLanguages: preferredLanguages
            )
        }.value

        guard matchGeneration == generation, !Task.isCancelled else { return }
        matchedStationsByID = computed
    }

    func isStale(
        minInterval: TimeInterval = AutoRefreshPolicy.defaultSportsFeedMaxAge,
        now: Date = .now
    ) -> Bool {
        guard !isLoading else { return false }
        if let lastRefreshedAt, now.timeIntervalSince(lastRefreshedAt) <= minInterval {
            return false
        }
        return true
    }

    func refreshIfStale(
        minInterval: TimeInterval = AutoRefreshPolicy.defaultSportsFeedMaxAge,
        now: Date = .now,
        channels: [LiveChannelSnapshot],
        serversByID: [UUID: ServerSummary],
        preferredLanguages: [BroadcastLanguage]
    ) async {
        guard isStale(minInterval: minInterval, now: now) else { return }
        await refreshFeed(
            forceRefresh: true,
            channels: channels,
            serversByID: serversByID,
            preferredLanguages: preferredLanguages
        )
    }

    func station(for id: String) -> RadioStation? {
        stations.first { $0.id == id }
    }

    func matchedStations(for stationID: String) -> [MatchedRadioStation] {
        matchedStationsByID[stationID] ?? []
    }

    func matchedStations(for event: SoccerRadioEvent, languages: [BroadcastLanguage]) -> [MatchedRadioStation] {
        let allowed = Set(languages)
        let languageOrder = Dictionary(
            uniqueKeysWithValues: languages.enumerated().map { ($0.element, $0.offset) }
        )

        var seenChannelIDs = Set<String>()
        var collected: [MatchedRadioStation] = []
        for stationID in event.radioStationIDs {
            for match in matchedStations(for: stationID) where allowed.contains(match.station.language) {
                if seenChannelIDs.insert(match.channel.id).inserted {
                    collected.append(match)
                }
            }
        }

        return collected.sorted { lhs, rhs in
            let lhsRank = languageOrder[lhs.station.language] ?? Int.max
            let rhsRank = languageOrder[rhs.station.language] ?? Int.max
            if lhsRank != rhsRank {
                return lhsRank < rhsRank
            }
            if lhs.isAudioOnlyStream != rhs.isAudioOnlyStream {
                return lhs.isAudioOnlyStream && !rhs.isAudioOnlyStream
            }
            return lhs.score > rhs.score
        }
    }

    func activeMultiplexes(
        at now: Date,
        languages: [BroadcastLanguage],
        playableOnly: Bool = true
    ) -> [RadioMultiplexShow] {
        let allowed = Set(languages)
        let languageOrder = Dictionary(
            uniqueKeysWithValues: languages.enumerated().map { ($0.element, $0.offset) }
        )
        return multiplexes
            .filter { show in
                guard show.isLive(at: now), allowed.contains(show.language) else { return false }
                return !playableOnly || !matchedStations(for: show.stationID).isEmpty
            }
            .sorted { lhs, rhs in
                let lhsRank = languageOrder[lhs.language] ?? Int.max
                let rhsRank = languageOrder[rhs.language] ?? Int.max
                if lhsRank != rhsRank {
                    return lhsRank < rhsRank
                }
                if lhs.eventCount != rhs.eventCount {
                    return lhs.eventCount > rhs.eventCount
                }
                return lhs.stationName.localizedStandardCompare(rhs.stationName) == .orderedAscending
            }
    }

    func liveEvents(
        at now: Date,
        languages: [BroadcastLanguage],
        playableOnly: Bool = true
    ) -> [SoccerRadioEvent] {
        let allowed = Set(languages)
        return events
            .filter { event in
                guard event.isLive(at: now) else { return false }
                if playableOnly {
                    return !matchedStations(for: event, languages: languages).isEmpty
                }
                return event.radioStationIDs.contains { sid in
                    guard let st = station(for: sid) else { return false }
                    return allowed.contains(st.language)
                }
            }
            .sorted { $0.startAt < $1.startAt }
    }

    func upcomingEvents(
        at now: Date,
        languages: [BroadcastLanguage],
        withinHours hours: Double = 24,
        playableOnly: Bool = true
    ) -> [SoccerRadioEvent] {
        let allowed = Set(languages)
        let cutoff = now.addingTimeInterval(hours * 3600)
        return events
            .filter { event in
                guard event.isUpcoming(at: now), event.startAt <= cutoff else { return false }
                if playableOnly {
                    return !matchedStations(for: event, languages: languages).isEmpty
                }
                return event.radioStationIDs.contains { sid in
                    guard let st = station(for: sid) else { return false }
                    return allowed.contains(st.language)
                }
            }
            .sorted { $0.startAt < $1.startAt }
    }

    func playableStations(for languages: [BroadcastLanguage]) -> [MatchedRadioStation] {
        let allowed = Set(languages)
        let languageOrder = Dictionary(
            uniqueKeysWithValues: languages.enumerated().map { ($0.element, $0.offset) }
        )

        var bestByStationID: [MatchedRadioStation] = []
        for station in stations where allowed.contains(station.language) {
            if let best = matchedStations(for: station.id).first {
                bestByStationID.append(best)
            }
        }

        return bestByStationID.sorted { lhs, rhs in
            let lhsRank = languageOrder[lhs.station.language] ?? Int.max
            let rhsRank = languageOrder[rhs.station.language] ?? Int.max
            if lhsRank != rhsRank {
                return lhsRank < rhsRank
            }
            return lhs.station.name.localizedStandardCompare(rhs.station.name) == .orderedAscending
        }
    }

    func homeBadgeCount(
        at now: Date,
        languages: [BroadcastLanguage],
        watchableOnly: Bool
    ) -> Int {
        let liveCount = liveEvents(at: now, languages: languages, playableOnly: watchableOnly).count
        let upcomingCount = upcomingEvents(at: now, languages: languages, withinHours: 24, playableOnly: watchableOnly).count
        let eventCount = liveCount + upcomingCount
        if eventCount > 0 {
            return eventCount
        }
        return playableStations(for: languages).count
    }

    func sortedActiveMultiplexes(
        at now: Date,
        languages: [BroadcastLanguage],
        playableOnly: Bool
    ) -> [RadioMultiplexShow] {
        let shows = activeMultiplexes(at: now, languages: languages, playableOnly: playableOnly)
        guard !playableOnly else {
            return shows
        }
        let languageOrder = Dictionary(
            uniqueKeysWithValues: languages.enumerated().map { ($0.element, $0.offset) }
        )
        return shows.sorted { lhs, rhs in
            let lhsPlayable = !matchedStations(for: lhs.stationID).isEmpty
            let rhsPlayable = !matchedStations(for: rhs.stationID).isEmpty
            if lhsPlayable != rhsPlayable {
                return lhsPlayable && !rhsPlayable
            }
            let lhsRank = languageOrder[lhs.language] ?? Int.max
            let rhsRank = languageOrder[rhs.language] ?? Int.max
            if lhsRank != rhsRank {
                return lhsRank < rhsRank
            }
            if lhs.eventCount != rhs.eventCount {
                return lhs.eventCount > rhs.eventCount
            }
            return lhs.stationName.localizedStandardCompare(rhs.stationName) == .orderedAscending
        }
    }
}
