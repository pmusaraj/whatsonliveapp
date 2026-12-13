import Foundation

actor HeyWhatsOnClient: SportsScheduleProvider {
    static let defaultFeedURL = URL(string: "https://heywhatson.tv/data/editors-picks.json")
    static let liveSportsFeedURL = URL(string: "https://heywhatson.tv/data/live-sports.json")
    static let liveSoccerRadioFeedURL = URL(string: "https://heywhatson.tv/data/live-soccer-radio.json")
    static let defaultDataBaseURL = URL(string: "https://heywhatson.tv/data")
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

    static let defaultCacheTTL: TimeInterval = 12 * 3600

    static var defaultCacheDirectory: URL? {
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            return nil
        }
        return FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("HeyWhatsOnFeedCache", isDirectory: true)
    }

    private let session: URLSession
    private let feedURL: URL?
    private let liveSportsURL: URL?
    private let liveSoccerRadioURL: URL?
    private let channelAliasesURL: URL?
    private let dataBaseURL: URL?
    private let decoder = JSONDecoder()

    private var cachedResult: SportsFeedResult?
    private var lastFetchedAt: Date?
    private var cachedLiveSportsResult: SportsFeedResult?
    private var lastLiveSportsFetchedAt: Date?
    private var cachedLiveSoccerRadioResult: SoccerRadioFeedResult?
    private var lastLiveSoccerRadioFetchedAt: Date?
    private var cachedAliases: [HeyWhatsOnChannelAliasDTO]?
    private var lastAliasesFetchedAt: Date?
    private var cachedPremiumByRegion: [BroadcastRegion: (fetchedAt: Date, events: [SportsEvent])] = [:]
    private var cachedChannelSchedulesByRegion: [BroadcastRegion: (fetchedAt: Date, schedules: [HeyWhatsOnChannelSchedule])] = [:]
    private let cacheTTL: TimeInterval
    private let cacheDirectory: URL?
    private let channelSchedulesCacheTTL: TimeInterval = 900
    private let aliasesCacheTTL: TimeInterval = 86_400

    init(
        session: URLSession = .shared,
        feedURL: URL? = HeyWhatsOnClient.defaultFeedURL,
        liveSportsURL: URL? = HeyWhatsOnClient.liveSportsFeedURL,
        liveSoccerRadioURL: URL? = HeyWhatsOnClient.liveSoccerRadioFeedURL,
        channelAliasesURL: URL? = HeyWhatsOnClient.channelAliasesURL,
        dataBaseURL: URL? = HeyWhatsOnClient.defaultDataBaseURL,
        cacheTTL: TimeInterval = HeyWhatsOnClient.defaultCacheTTL,
        cacheDirectory: URL? = HeyWhatsOnClient.defaultCacheDirectory
    ) {
        self.session = session
        self.feedURL = feedURL
        self.liveSportsURL = liveSportsURL
        self.liveSoccerRadioURL = liveSoccerRadioURL
        self.channelAliasesURL = channelAliasesURL
        self.dataBaseURL = dataBaseURL
        self.cacheTTL = cacheTTL
        self.cacheDirectory = cacheDirectory
    }

    static func countryFeedURL(
        for region: BroadcastRegion,
        baseURL: URL? = HeyWhatsOnClient.defaultDataBaseURL
    ) -> URL? {
        guard BroadcastRegion.priorityRegions.contains(region) else {
            return nil
        }
        return baseURL?.appendingPathComponent("\(region.rawValue).json")
    }

    static func premiumFeedURL(
        for region: BroadcastRegion,
        baseURL: URL? = HeyWhatsOnClient.defaultDataBaseURL
    ) -> URL? {
        guard BroadcastRegion.priorityRegions.contains(region) else {
            return nil
        }
        return baseURL?.appendingPathComponent("premium-\(region.rawValue).json")
    }

    func fetchSportsFeed(forceRefresh: Bool = false) async throws -> SportsFeedResult {
        if !forceRefresh,
           let cachedResult,
           let lastFetchedAt,
           Date.now.timeIntervalSince(lastFetchedAt) < cacheTTL {
            return cachedResult
        }

        if !forceRefresh,
           let envelope = loadDiskCache(named: "editors-picks", maxAge: cacheTTL),
           let decoded = try? decoder.decode(HeyWhatsOnPicksResponse.self, from: envelope.payload) {
            let result = Self.mapResponse(decoded, isEditorsPick: true, fetchedAt: envelope.fetchedAt)
            cachedResult = result
            lastFetchedAt = envelope.fetchedAt
            return result
        }

        let (data, result) = try await fetchAndMapPicksFeed(from: feedURL, forceRefresh: forceRefresh, isEditorsPick: true)
        saveDiskCache(data, named: "editors-picks", fetchedAt: result.fetchedAt)
        cachedResult = result
        lastFetchedAt = result.fetchedAt
        return result
    }

    func fetchLiveSportsFeed(forceRefresh: Bool = false) async -> SportsFeedResult? {
        if !forceRefresh,
           let cachedLiveSportsResult,
           let lastLiveSportsFetchedAt,
           Date.now.timeIntervalSince(lastLiveSportsFetchedAt) < cacheTTL {
            return cachedLiveSportsResult
        }

        if !forceRefresh,
           let envelope = loadDiskCache(named: "live-sports", maxAge: cacheTTL),
           let decoded = try? decoder.decode(HeyWhatsOnPicksResponse.self, from: envelope.payload) {
            let result = Self.mapResponse(decoded, isEditorsPick: false, fetchedAt: envelope.fetchedAt)
            cachedLiveSportsResult = result
            lastLiveSportsFetchedAt = envelope.fetchedAt
            return result
        }

        guard let (data, result) = try? await fetchAndMapPicksFeed(from: liveSportsURL, forceRefresh: forceRefresh, isEditorsPick: false) else {
            return nil
        }
        saveDiskCache(data, named: "live-sports", fetchedAt: result.fetchedAt)
        cachedLiveSportsResult = result
        lastLiveSportsFetchedAt = result.fetchedAt
        return result
    }

    func fetchLiveSoccerRadioFeed(forceRefresh: Bool = false) async -> SoccerRadioFeedResult? {
        if !forceRefresh,
           let cachedLiveSoccerRadioResult,
           let lastLiveSoccerRadioFetchedAt,
           Date.now.timeIntervalSince(lastLiveSoccerRadioFetchedAt) < cacheTTL {
            return cachedLiveSoccerRadioResult
        }

        if !forceRefresh,
           let envelope = loadDiskCache(named: "live-soccer-radio", maxAge: cacheTTL),
           let decoded = try? decoder.decode(HeyWhatsOnSoccerRadioResponse.self, from: envelope.payload) {
            let mapped = Self.mapSoccerRadioResponse(decoded, fetchedAt: envelope.fetchedAt)
            cachedLiveSoccerRadioResult = mapped
            lastLiveSoccerRadioFetchedAt = envelope.fetchedAt
            return mapped
        }

        guard let liveSoccerRadioURL else { return nil }
        var request = URLRequest(url: liveSoccerRadioURL)
        request.timeoutInterval = 20
        request.cachePolicy = forceRefresh ? .reloadIgnoringLocalCacheData : .useProtocolCachePolicy

        guard let (data, response) = try? await session.data(for: request),
              let httpResponse = response as? HTTPURLResponse,
              (200 ... 299).contains(httpResponse.statusCode),
              let decoded = try? decoder.decode(HeyWhatsOnSoccerRadioResponse.self, from: data) else {
            return nil
        }

        let fetchedAt = Date.now
        let mapped = Self.mapSoccerRadioResponse(decoded, fetchedAt: fetchedAt)
        saveDiskCache(data, named: "live-soccer-radio", fetchedAt: fetchedAt)
        cachedLiveSoccerRadioResult = mapped
        lastLiveSoccerRadioFetchedAt = fetchedAt
        return mapped
    }

    func fetchChannelAliases(forceRefresh: Bool = false) async -> [HeyWhatsOnChannelAliasDTO] {
        if !forceRefresh,
           let cachedAliases,
           let lastAliasesFetchedAt,
           Date.now.timeIntervalSince(lastAliasesFetchedAt) < aliasesCacheTTL {
            return cachedAliases
        }

        if !forceRefresh,
           let envelope = loadDiskCache(named: "channel-aliases", maxAge: aliasesCacheTTL),
           let decoded = try? decoder.decode(HeyWhatsOnChannelAliasesResponse.self, from: envelope.payload) {
            cachedAliases = decoded.aliases
            lastAliasesFetchedAt = envelope.fetchedAt
            return decoded.aliases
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

        let fetchedAt = Date.now
        saveDiskCache(data, named: "channel-aliases", fetchedAt: fetchedAt)
        cachedAliases = decoded.aliases
        lastAliasesFetchedAt = fetchedAt
        return decoded.aliases
    }

    private func diskCacheFileURL(named name: String) -> URL? {
        cacheDirectory?.appendingPathComponent("\(name).json", isDirectory: false)
    }

    private func loadDiskCache(
        named name: String,
        maxAge: TimeInterval,
        now: Date = .now
    ) -> (payload: Data, fetchedAt: Date)? {
        guard let url = diskCacheFileURL(named: name),
              let resourceValues = try? url.resourceValues(forKeys: [.contentModificationDateKey]),
              let fetchedAt = resourceValues.contentModificationDate else {
            return nil
        }
        let age = now.timeIntervalSince(fetchedAt)
        guard age >= 0 && age < maxAge,
              let data = try? Data(contentsOf: url) else {
            return nil
        }
        return (payload: data, fetchedAt: fetchedAt)
    }

    private func saveDiskCache(_ payload: Data, named name: String, fetchedAt: Date) {
        guard let directory = cacheDirectory,
              let url = diskCacheFileURL(named: name) else {
            return
        }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        do {
            try payload.write(to: url, options: .atomic)
            try FileManager.default.setAttributes([.modificationDate: fetchedAt], ofItemAtPath: url.path)
        } catch {
            return
        }
    }

    private func fetchAndMapPicksFeed(
        from url: URL?,
        forceRefresh: Bool,
        isEditorsPick: Bool
    ) async throws -> (Data, SportsFeedResult) {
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

        return (data, Self.mapResponse(decoded, isEditorsPick: isEditorsPick, fetchedAt: .now))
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
            } else if let url = Self.premiumFeedURL(for: region, baseURL: dataBaseURL) {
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

    func fetchChannelSchedules(
        for regions: [BroadcastRegion],
        forceRefresh: Bool = false
    ) async -> [HeyWhatsOnChannelSchedule] {
        let now = Date.now
        var seenRegions = Set<BroadcastRegion>()
        let targets = regions.filter { region in
            BroadcastRegion.priorityRegions.contains(region) && seenRegions.insert(region).inserted
        }
        guard !targets.isEmpty else { return [] }

        var schedulesByRegion: [BroadcastRegion: [HeyWhatsOnChannelSchedule]] = [:]
        var fetchJobs: [(region: BroadcastRegion, url: URL)] = []

        for region in targets {
            if !forceRefresh,
               let cached = cachedChannelSchedulesByRegion[region],
               now.timeIntervalSince(cached.fetchedAt) < channelSchedulesCacheTTL {
                schedulesByRegion[region] = cached.schedules
            } else {
                if let freeURL = Self.countryFeedURL(for: region, baseURL: dataBaseURL) {
                    fetchJobs.append((region, freeURL))
                }
                if let premiumURL = Self.premiumFeedURL(for: region, baseURL: dataBaseURL) {
                    fetchJobs.append((region, premiumURL))
                }
            }
        }

        if !fetchJobs.isEmpty {
            let session = self.session
            let fetchedLists: [(BroadcastRegion, [HeyWhatsOnChannelSchedule]?)] = await withTaskGroup(
                of: (BroadcastRegion, [HeyWhatsOnChannelSchedule]?).self
            ) { group in
                for job in fetchJobs {
                    group.addTask {
                        let decoded = await Self.fetchSingleChannelScheduleFeed(
                            url: job.url,
                            session: session,
                            forceRefresh: forceRefresh
                        )
                        return (job.region, decoded)
                    }
                }

                var results: [(BroadcastRegion, [HeyWhatsOnChannelSchedule]?)] = []
                for await pair in group {
                    results.append(pair)
                }
                return results
            }

            var groupedByRegion: [BroadcastRegion: [[HeyWhatsOnChannelSchedule]]] = [:]
            var succeededRegions = Set<BroadcastRegion>()
            for (region, maybeSchedules) in fetchedLists {
                if let maybeSchedules {
                    succeededRegions.insert(region)
                    groupedByRegion[region, default: []].append(maybeSchedules)
                }
            }

            let fetchedAt = Date.now
            for region in succeededRegions {
                let merged = Self.mergeChannelSchedules(groupedByRegion[region] ?? [])
                cachedChannelSchedulesByRegion[region] = (fetchedAt: fetchedAt, schedules: merged)
                schedulesByRegion[region] = merged
            }
        }

        return Self.mergeChannelSchedules(targets.compactMap { schedulesByRegion[$0] })
    }

    private static func fetchSingleChannelScheduleFeed(
        url: URL,
        session: URLSession,
        forceRefresh: Bool
    ) async -> [HeyWhatsOnChannelSchedule]? {
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.cachePolicy = forceRefresh ? .reloadIgnoringLocalCacheData : .useProtocolCachePolicy

        guard let (data, response) = try? await session.data(for: request),
              let httpResponse = response as? HTTPURLResponse,
              (200 ... 299).contains(httpResponse.statusCode),
              let decoded = try? JSONDecoder().decode(HeyWhatsOnPremiumResponse.self, from: data) else {
            return nil
        }

        return mapChannelSchedules(decoded)
    }

    static func mapChannelSchedules(_ response: HeyWhatsOnPremiumResponse) -> [HeyWhatsOnChannelSchedule] {
        let region = BroadcastRegion(countryCode: response.country)
        var schedules: [HeyWhatsOnChannelSchedule] = []
        schedules.reserveCapacity(response.channels.count)

        for channel in response.channels {
            guard let rawPrograms = channel.programs, !rawPrograms.isEmpty else { continue }

            var programs: [ScheduleProgram] = []
            programs.reserveCapacity(rawPrograms.count)

            for program in rawPrograms {
                let title = program.title.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !title.isEmpty,
                      let startAt = ISO8601DateParser.parse(program.startAt),
                      let endAt = ISO8601DateParser.parse(program.endAt),
                      startAt < endAt else {
                    continue
                }

                let subtitle = program.subtitle?.trimmingCharacters(in: .whitespacesAndNewlines)
                let descriptionText = program.description?.trimmingCharacters(in: .whitespacesAndNewlines)

                programs.append(
                    ScheduleProgram(
                        title: title,
                        subtitle: subtitle?.isEmpty == true ? nil : subtitle,
                        descriptionText: descriptionText?.isEmpty == true ? nil : descriptionText,
                        startAt: startAt,
                        endAt: endAt
                    )
                )
            }

            guard !programs.isEmpty else { continue }

            let strippedID = stripProviderPrefix(from: channel.id)
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            guard !strippedID.isEmpty else { continue }

            let normalizedInfo = ChannelNormalizer.normalize(
                name: channel.name,
                categoryName: "",
                hintRegion: region
            )
            let resolvedNetworkID = normalizedInfo.canonicalNetworkID ?? channel.canonicalNetworkId

            schedules.append(
                HeyWhatsOnChannelSchedule(
                    id: "\(region.rawValue):\(strippedID)",
                    region: region,
                    channelID: channel.id,
                    strippedChannelID: strippedID,
                    channelName: channel.name,
                    normalizedName: normalizedInfo.cleanedName,
                    canonicalNetworkID: resolvedNetworkID,
                    programs: programs.sorted { $0.startAt < $1.startAt }
                )
            )
        }

        return schedules
    }

    static func mergeChannelSchedules(_ lists: [[HeyWhatsOnChannelSchedule]]) -> [HeyWhatsOnChannelSchedule] {
        var byID: [String: HeyWhatsOnChannelSchedule] = [:]
        var orderedIDs: [String] = []

        for list in lists {
            for schedule in list {
                guard let existing = byID[schedule.id] else {
                    byID[schedule.id] = schedule
                    orderedIDs.append(schedule.id)
                    continue
                }

                var programsByStart: [Int: ScheduleProgram] = [:]
                programsByStart.reserveCapacity(existing.programs.count + schedule.programs.count)
                for prog in existing.programs {
                    programsByStart[Int(prog.startAt.timeIntervalSince1970)] = prog
                }
                for prog in schedule.programs {
                    let key = Int(prog.startAt.timeIntervalSince1970)
                    if programsByStart[key] == nil {
                        programsByStart[key] = prog
                    }
                }
                let mergedPrograms = programsByStart.values.sorted { $0.startAt < $1.startAt }

                let preferredName: String = if existing.programs.count != schedule.programs.count {
                    existing.programs.count >= schedule.programs.count ? existing.channelName : schedule.channelName
                } else {
                    existing.channelName.count <= schedule.channelName.count ? existing.channelName : schedule.channelName
                }
                let preferredNormalized = preferredName == existing.channelName ? existing.normalizedName : schedule.normalizedName
                let preferredChannelID = preferredName == existing.channelName ? existing.channelID : schedule.channelID

                byID[schedule.id] = HeyWhatsOnChannelSchedule(
                    id: existing.id,
                    region: existing.region,
                    channelID: preferredChannelID,
                    strippedChannelID: existing.strippedChannelID,
                    channelName: preferredName,
                    normalizedName: preferredNormalized,
                    canonicalNetworkID: existing.canonicalNetworkID ?? schedule.canonicalNetworkID,
                    programs: mergedPrograms
                )
            }
        }

        return orderedIDs.compactMap { byID[$0] }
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

    static func mapResponse(
        _ response: HeyWhatsOnPicksResponse,
        isEditorsPick: Bool = false,
        fetchedAt: Date = .now
    ) -> SportsFeedResult {
        let generatedAt = ISO8601DateParser.parse(response.generatedAt)
        let events = response.picks.compactMap { mapPick($0, isEditorsPick: isEditorsPick) }
        return SportsFeedResult(generatedAt: generatedAt, events: events, fetchedAt: fetchedAt)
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
            let channelIsPPV = PPVChannelClassifier.isPPVOrEventChannel(name: channel.name, categoryName: "")
            let resolvedNetworkID = normalizedInfo.canonicalNetworkID ?? channel.canonicalNetworkId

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

                let isPPV = program.isPPV ?? channelIsPPV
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

    static func mapSoccerRadioResponse(
        _ response: HeyWhatsOnSoccerRadioResponse,
        fetchedAt: Date = .now
    ) -> SoccerRadioFeedResult {
        let generatedAt = ISO8601DateParser.parse(response.generatedAt)

        let stations: [RadioStation] = (response.stations ?? []).compactMap { dto in
            guard let language = BroadcastLanguage(languageCode: dto.language) else { return nil }
            let mediaKind = RadioMediaKind(rawValue: dto.mediaKind) ?? .radioOnly
            return RadioStation(
                id: dto.stationId,
                name: dto.name,
                shortName: dto.shortName,
                showName: dto.showName,
                language: language,
                country: dto.country,
                mediaKind: mediaKind,
                aliases: dto.aliases ?? [],
                tvgIDs: dto.tvgIds ?? [],
                competitions: dto.competitions ?? []
            )
        }

        let multiplexes: [RadioMultiplexShow] = (response.activeMultiplexes ?? []).compactMap { dto in
            guard let language = BroadcastLanguage(languageCode: dto.language),
                  let startAt = ISO8601DateParser.parse(dto.startAt),
                  let endAt = ISO8601DateParser.parse(dto.endAt) else {
                return nil
            }
            let mediaKind = RadioMediaKind(rawValue: dto.mediaKind) ?? .radioOnly
            return RadioMultiplexShow(
                id: dto.id,
                stationID: dto.stationId,
                stationName: dto.stationName,
                shortName: dto.shortName,
                showName: dto.showName,
                language: language,
                country: dto.country,
                mediaKind: mediaKind,
                competitions: dto.competitions ?? [],
                eventIDs: dto.eventIds ?? [],
                eventCount: dto.eventCount,
                summaryTitle: dto.summaryTitle,
                startAt: startAt,
                endAt: endAt
            )
        }

        let events: [SoccerRadioEvent] = (response.events ?? []).compactMap { dto in
            guard let startAt = ISO8601DateParser.parse(dto.startAt),
                  let endAt = ISO8601DateParser.parse(dto.endAt) else {
                return nil
            }
            return SoccerRadioEvent(
                id: dto.id,
                matchupKey: dto.matchupKey,
                title: dto.title,
                competition: dto.competition,
                startAt: startAt,
                endAt: endAt,
                radioStationIDs: dto.radioStationIds
            )
        }

        return SoccerRadioFeedResult(
            generatedAt: generatedAt,
            stations: stations,
            multiplexes: multiplexes,
            events: events,
            fetchedAt: fetchedAt
        )
    }
}
