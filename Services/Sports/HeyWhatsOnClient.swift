import Foundation

actor HeyWhatsOnClient: SportsScheduleProvider {
    static let defaultFeedURL = URL(string: "https://heywhatson.tv/data/editors-picks.json")
    static let liveSportsFeedURL = URL(string: "https://heywhatson.tv/data/live-sports.json")
    static let stableEPGURLString = "https://heywhatson.tv/data/uhf/epg-stable.xml.gz"
    static let sportsEPGURLString = "https://heywhatson.tv/data/uhf/epg-sports.xml.gz"
    static let channelAliasesURL = URL(string: "https://heywhatson.tv/data/uhf/channel-aliases.json")

    private static let nonLiveProgramExclusions: [String] = [
        "replay", "reprise", "replica", "repeticion", "highlight", "resumen",
        "magazine", "news", "noticias", "classic", "archive", "studio",
        "preview", "postgame", "pregame", "interview", "pelicula",
        "documentary", "films presents", "onboards", "the big interview",
        "voyages", "tekrar", "compact", "rewind"
    ]

    private static let liveSignalKeywords: [String] = [
        "live", "direto", "en direct", "en directo", "diretta", "ao vivo",
        "rennen", "qualifying", "grand prix", "ufc", "boxing", "fight night",
        "final", "semifinal"
    ]

    private let session: URLSession
    private let feedURL: URL?
    private let liveSportsURL: URL?
    private let channelAliasesURL: URL?
    private let decoder = JSONDecoder()

    private var cachedResult: SportsFeedResult?
    private var lastFetchedAt: Date?
    private var cachedLiveSportsResult: SportsFeedResult?
    private var lastLiveSportsFetchedAt: Date?
    private var cachedAliases: [HeyWhatsOnChannelAliasDTO]?
    private var lastAliasesFetchedAt: Date?
    private var cachedPremiumByRegion: [BroadcastRegion: (fetchedAt: Date, events: [SportsEvent])] = [:]
    private let cacheTTL: TimeInterval = 300
    private let aliasesCacheTTL: TimeInterval = 86_400

    init(
        session: URLSession = .shared,
        feedURL: URL? = HeyWhatsOnClient.defaultFeedURL,
        liveSportsURL: URL? = HeyWhatsOnClient.liveSportsFeedURL,
        channelAliasesURL: URL? = HeyWhatsOnClient.channelAliasesURL
    ) {
        self.session = session
        self.feedURL = feedURL
        self.liveSportsURL = liveSportsURL
        self.channelAliasesURL = channelAliasesURL
    }

    static func premiumFeedURL(for region: BroadcastRegion) -> URL? {
        guard BroadcastRegion.priorityRegions.contains(region) else {
            return nil
        }
        return URL(string: "https://heywhatson.tv/data/premium-\(region.rawValue).json")
    }

    func fetchSportsFeed(forceRefresh: Bool = false) async throws -> SportsFeedResult {
        if !forceRefresh,
           let cachedResult,
           let lastFetchedAt,
           Date.now.timeIntervalSince(lastFetchedAt) < cacheTTL {
            return cachedResult
        }

        let result = try await fetchAndMapPicksFeed(from: feedURL, forceRefresh: forceRefresh, isEditorsPick: true)
        cachedResult = result
        lastFetchedAt = .now
        return result
    }

    func fetchLiveSportsFeed(forceRefresh: Bool = false) async -> SportsFeedResult? {
        if !forceRefresh,
           let cachedLiveSportsResult,
           let lastLiveSportsFetchedAt,
           Date.now.timeIntervalSince(lastLiveSportsFetchedAt) < cacheTTL {
            return cachedLiveSportsResult
        }

        guard let result = try? await fetchAndMapPicksFeed(from: liveSportsURL, forceRefresh: forceRefresh, isEditorsPick: false) else {
            return nil
        }
        cachedLiveSportsResult = result
        lastLiveSportsFetchedAt = .now
        return result
    }

    func fetchChannelAliases(forceRefresh: Bool = false) async -> [HeyWhatsOnChannelAliasDTO] {
        if !forceRefresh,
           let cachedAliases,
           let lastAliasesFetchedAt,
           Date.now.timeIntervalSince(lastAliasesFetchedAt) < aliasesCacheTTL {
            return cachedAliases
        }

        guard let channelAliasesURL else { return [] }
        var request = URLRequest(url: channelAliasesURL)
        request.timeoutInterval = 15
        request.cachePolicy = forceRefresh ? .reloadIgnoringLocalCacheData : .useProtocolCachePolicy

        guard let (data, response) = try? await session.data(for: request),
              let httpResponse = response as? HTTPURLResponse,
              (200 ... 299).contains(httpResponse.statusCode),
              let decoded = try? decoder.decode(HeyWhatsOnChannelAliasesResponse.self, from: data) else {
            return []
        }

        cachedAliases = decoded.aliases
        lastAliasesFetchedAt = .now
        return decoded.aliases
    }

    private func fetchAndMapPicksFeed(
        from url: URL?,
        forceRefresh: Bool,
        isEditorsPick: Bool
    ) async throws -> SportsFeedResult {
        guard let url else {
            throw SportsFeedError.invalidEndpoint
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.cachePolicy = forceRefresh ? .reloadIgnoringLocalCacheData : .useProtocolCachePolicy

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw SportsFeedError.networkError(error.localizedDescription)
        }

        if let httpResponse = response as? HTTPURLResponse,
           !(200 ... 299).contains(httpResponse.statusCode) {
            throw SportsFeedError.httpError(httpResponse.statusCode)
        }

        let decoded: HeyWhatsOnPicksResponse
        do {
            decoded = try decoder.decode(HeyWhatsOnPicksResponse.self, from: data)
        } catch {
            throw SportsFeedError.decodingFailed
        }

        return Self.mapResponse(decoded, isEditorsPick: isEditorsPick)
    }

    func fetchPremiumSportsEvents(
        for regions: [BroadcastRegion],
        forceRefresh: Bool = false
    ) async -> [SportsEvent] {
        let now = Date.now
        let targets = regions.filter { Self.premiumFeedURL(for: $0) != nil }
        guard !targets.isEmpty else { return [] }

        var freshEvents: [SportsEvent] = []
        var regionsToFetch: [(BroadcastRegion, URL)] = []

        for region in targets {
            if !forceRefresh,
               let cached = cachedPremiumByRegion[region],
               now.timeIntervalSince(cached.fetchedAt) < cacheTTL {
                freshEvents.append(contentsOf: cached.events)
            } else if let url = Self.premiumFeedURL(for: region) {
                regionsToFetch.append((region, url))
            }
        }

        guard !regionsToFetch.isEmpty else {
            return freshEvents
        }

        let session = self.session
        let fetchedByRegion: [(BroadcastRegion, [SportsEvent])] = await withTaskGroup(
            of: (BroadcastRegion, [SportsEvent]?).self
        ) { group in
            for (region, url) in regionsToFetch {
                group.addTask {
                    let events = await Self.fetchSinglePremiumRegion(
                        url: url,
                        session: session,
                        forceRefresh: forceRefresh,
                        now: now
                    )
                    return (region, events)
                }
            }

            var pairs: [(BroadcastRegion, [SportsEvent])] = []
            for await (region, maybeEvents) in group {
                if let maybeEvents {
                    pairs.append((region, maybeEvents))
                }
            }
            return pairs
        }

        let fetchedAt = Date.now
        for (region, regionEvents) in fetchedByRegion {
            cachedPremiumByRegion[region] = (fetchedAt: fetchedAt, events: regionEvents)
            freshEvents.append(contentsOf: regionEvents)
        }

        return freshEvents
    }

    private static func fetchSinglePremiumRegion(
        url: URL,
        session: URLSession,
        forceRefresh: Bool,
        now: Date
    ) async -> [SportsEvent]? {
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.cachePolicy = forceRefresh ? .reloadIgnoringLocalCacheData : .useProtocolCachePolicy

        guard let (data, response) = try? await session.data(for: request),
              let httpResponse = response as? HTTPURLResponse,
              (200 ... 299).contains(httpResponse.statusCode),
              let decoded = try? JSONDecoder().decode(HeyWhatsOnPremiumResponse.self, from: data) else {
            return nil
        }

        return mapPremiumResponse(decoded, now: now)
    }

    static func mapResponse(_ response: HeyWhatsOnPicksResponse, isEditorsPick: Bool = false) -> SportsFeedResult {
        let generatedAt = ISO8601DateParser.parse(response.generatedAt)
        let events = response.picks.compactMap { mapPick($0, isEditorsPick: isEditorsPick) }
        return SportsFeedResult(generatedAt: generatedAt, events: events)
    }

    static func mapPremiumResponse(
        _ response: HeyWhatsOnPremiumResponse,
        now: Date = .now
    ) -> [SportsEvent] {
        let region = BroadcastRegion(countryCode: response.country)
        let lookaheadCutoff = now.addingTimeInterval(48 * 3600)
        var events: [SportsEvent] = []

        for channel in response.channels {
            guard let programs = channel.programs, !programs.isEmpty else { continue }

            let strippedID = stripProviderPrefix(from: channel.id)
            let normalizedInfo = ChannelNormalizer.normalize(
                name: channel.name,
                categoryName: "",
                hintRegion: region
            )

            for program in programs {
                guard let startAt = ISO8601DateParser.parse(program.startAt),
                      let endAt = ISO8601DateParser.parse(program.endAt),
                      endAt > now,
                      startAt < endAt,
                      startAt <= lookaheadCutoff else {
                    continue
                }

                if program.isReplay == true {
                    continue
                }
                if program.isLive == false && program.isPPV != true {
                    continue
                }

                let hasSportsSignal = !(program.sportType ?? "").isEmpty ||
                    !(program.competition ?? "").isEmpty ||
                    program.isPPV == true ||
                    (program.categories ?? []).contains(where: { SportsCategoryDetector.isSportsOrTargetBroadcastCategory($0) })
                guard hasSportsSignal else { continue }

                if program.isLive == nil && program.isPPV != true {
                    let combinedText = [program.title, program.subtitle ?? "", program.description ?? ""]
                        .joined(separator: " ")
                        .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
                        .lowercased()

                    if nonLiveProgramExclusions.contains(where: { combinedText.contains($0) }) {
                        continue
                    }

                    let hasMatchup = MatchupTextParser.containsMatchupSeparator(program.title) ||
                        MatchupTextParser.containsMatchupSeparator(program.subtitle ?? "")
                    let hasLiveKeyword = liveSignalKeywords.contains(where: { combinedText.contains($0) })
                    guard hasMatchup || hasLiveKeyword else { continue }
                }

                let resolvedTitle: String
                if let subtitle = program.subtitle,
                   !subtitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                   MatchupTextParser.containsMatchupSeparator(subtitle),
                   !MatchupTextParser.containsMatchupSeparator(program.title) {
                    resolvedTitle = "\(program.title): \(subtitle)"
                } else {
                    resolvedTitle = program.title
                }

                let isPPV = program.isPPV ?? PPVChannelClassifier.isPPVOrEventChannel(name: channel.name, categoryName: "")
                let resolvedNetworkID = normalizedInfo.canonicalNetworkID ?? channel.canonicalNetworkId
                let broadcast = EventBroadcast(
                    id: "prem:\(region.rawValue):\(strippedID):\(Int(startAt.timeIntervalSince1970))",
                    country: response.country,
                    region: region,
                    channelID: channel.id,
                    strippedChannelID: strippedID,
                    channelName: channel.name,
                    canonicalNetworkID: resolvedNetworkID,
                    sourceTitle: program.title,
                    startAt: startAt,
                    endAt: endAt
                )

                events.append(
                    SportsEvent(
                        id: "prem:\(region.rawValue):\(strippedID):\(Int(startAt.timeIntervalSince1970)):\(events.count)",
                        title: resolvedTitle,
                        subtitle: program.subtitle,
                        description: program.description,
                        sportType: program.sportType,
                        competition: program.competition,
                        startAt: startAt,
                        endAt: endAt,
                        broadcasts: [broadcast],
                        isPPV: isPPV
                    )
                )
            }
        }

        return events.sorted { $0.startAt < $1.startAt }
    }

    static func stripProviderPrefix(from channelID: String) -> String {
        guard let colonIndex = channelID.firstIndex(of: ":") else {
            return channelID
        }
        let remainder = channelID[channelID.index(after: colonIndex)...]
        return String(remainder)
    }

    private static func mapPick(_ pick: HeyWhatsOnPickDTO, isEditorsPick: Bool) -> SportsEvent? {
        let isSport = pick.highlightType == "liveSport" || !(pick.sportType ?? "").isEmpty
        guard isSport,
              pick.isLive != false || pick.isPPV == true,
              let startAt = ISO8601DateParser.parse(pick.startAt),
              let endAt = ISO8601DateParser.parse(pick.endAt) else {
            return nil
        }

        var rawBroadcasts: [HeyWhatsOnChannelDTO] = pick.channels ?? []
        if rawBroadcasts.isEmpty,
           let country = pick.country,
           let channelID = pick.channelId,
           let channelName = pick.channelName {
            rawBroadcasts = [
                HeyWhatsOnChannelDTO(
                    country: country,
                    countryName: pick.countryName,
                    channelId: channelID,
                    channelName: channelName,
                    sourceTitle: nil,
                    startAt: pick.startAt,
                    endAt: pick.endAt
                )
            ]
        }

        var seenKeys = Set<String>()
        var broadcasts: [EventBroadcast] = []

        for dto in rawBroadcasts {
            let region = BroadcastRegion(countryCode: dto.country)
            let strippedID = stripProviderPrefix(from: dto.channelId)
            let normalizedInfo = ChannelNormalizer.normalize(
                name: dto.channelName,
                categoryName: "",
                hintRegion: region
            )
            let resolvedNetworkID = normalizedInfo.canonicalNetworkID ?? dto.canonicalNetworkId
            let dedupeKey = "\(region.rawValue)|\(resolvedNetworkID ?? normalizedInfo.cleanedName.lowercased())"
            guard seenKeys.insert(dedupeKey).inserted else { continue }

            let broadcast = EventBroadcast(
                id: "\(pick.id):\(dedupeKey):\(strippedID)",
                country: dto.country,
                region: region,
                channelID: dto.channelId,
                strippedChannelID: strippedID,
                channelName: dto.channelName,
                canonicalNetworkID: resolvedNetworkID,
                sourceTitle: dto.sourceTitle,
                startAt: dto.startAt.flatMap(ISO8601DateParser.parse),
                endAt: dto.endAt.flatMap(ISO8601DateParser.parse)
            )
            broadcasts.append(broadcast)
        }

        let isPPV = pick.isPPV ?? rawBroadcasts.contains(where: {
            PPVChannelClassifier.isPPVOrEventChannel(name: $0.channelName, categoryName: "")
        })

        return SportsEvent(
            id: pick.id,
            title: pick.title,
            subtitle: pick.subtitle,
            description: pick.description,
            sportType: pick.sportType,
            competition: pick.competition,
            startAt: startAt,
            endAt: endAt,
            broadcasts: broadcasts,
            isPPV: isPPV,
            isEditorsPick: isEditorsPick
        )
    }
}
