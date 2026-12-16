import Foundation
import Observation
import SwiftData

@Observable
@MainActor
final class ServerStore {
    static let maxRecentChannels = 30

    private let xtreamClient: XtreamClient
    private let m3uClient: M3UClient
    private let xmltvParser: XMLTVParser

    var syncingServerIDs: Set<UUID> = []
    var epgSyncingServerIDs: Set<UUID> = []
    var lastErrorMessage: String?
    private(set) var catalogRevision = 0
    private(set) var matchingRevision = 0
    private(set) var epgRevision = 0
    private(set) var favoritesRevision = 0
    private(set) var recentRevision = 0
    private(set) var lastFavoriteChange: FavoriteChange?

    @ObservationIgnored var pendingSyncedEnabledCategoryIDs: [UUID: Set<String>] = [:]
    @ObservationIgnored var pendingSyncedFavoriteStreamIDs: [UUID: Set<Int>] = [:]
    @ObservationIgnored var pendingSyncedRecentChannelsByServerID: [UUID: [Int: Date]] = [:]
    @ObservationIgnored private var isAutoRefreshing = false
    @ObservationIgnored private var lastAutoCatalogFailureByServerID: [UUID: Date] = [:]
    @ObservationIgnored private var lastAutoEPGFailureByServerID: [UUID: Date] = [:]

    @ObservationIgnored var onServerSaved: ((UUID) -> Void)?
    @ObservationIgnored var onServerDeleted: ((XtreamServer) -> Void)?
    @ObservationIgnored var onCategoriesChanged: ((UUID) -> Void)?
    @ObservationIgnored var onFavoritesChanged: ((UUID) -> Void)?
    @ObservationIgnored var onChannelWatched: ((UUID, Int, Date) -> Void)?
    @ObservationIgnored var onRecentChannelRemoved: ((UUID, Int, Date) -> Void)?

    init(
        xtreamClient: XtreamClient = XtreamClient(),
        m3uClient: M3UClient = M3UClient(),
        xmltvParser: XMLTVParser = XMLTVParser()
    ) {
        self.xtreamClient = xtreamClient
        self.m3uClient = m3uClient
        self.xmltvParser = xmltvParser
    }

    func isSyncing(_ serverID: UUID) -> Bool {
        syncingServerIDs.contains(serverID)
    }

    func isSyncingEPG(_ serverID: UUID) -> Bool {
        epgSyncingServerIDs.contains(serverID)
    }

    func testConnection(
        baseURL: String,
        username: String,
        password: String,
        userAgent: String
    ) async throws -> (normalizedURL: String, accountInfo: XtreamAccountInfo) {
        let normalizedURL = try ServerURLNormalizer.normalize(baseURL)
        let info = try await xtreamClient.authenticate(
            baseURL: normalizedURL,
            username: username.trimmingCharacters(in: .whitespacesAndNewlines),
            password: password,
            userAgent: userAgent
        )
        return (normalizedURL, info)
    }

    private struct RawCatalogCategory: Sendable {
        let id: String
        let name: String
    }

    private struct RawCatalogChannel: Sendable {
        let streamID: Int
        let name: String
        let categoryID: String
        let epgChannelID: String
        let iconURL: String
        let directStreamURL: String
        let streamUserAgent: String
        let isRadio: Bool
        let languageHint: String
    }

    private struct PreparedCatalogCategory: Sendable {
        let id: String
        let name: String
        let isSportsDetected: Bool
        let isRadioDetected: Bool
    }

    private struct PreparedCatalogChannel: Sendable {
        let streamID: Int
        let name: String
        let categoryID: String
        let categoryName: String
        let epgChannelID: String
        let iconURL: String
        let directStreamURL: String
        let streamUserAgent: String
        let languageHint: String
        let isRadio: Bool
        let normalized: NormalizedChannelInfo
    }

    private struct PreparedCatalog: Sendable {
        let enableAllOnInitialM3U: Bool
        let categories: [PreparedCatalogCategory]
        let channels: [PreparedCatalogChannel]
    }

    func testAndSaveNewServer(
        modelContext: ModelContext,
        sourceKind: ServerSourceKind = .xtream,
        name: String,
        baseURL: String,
        username: String,
        password: String,
        colorToken: ServerColorToken,
        userAgent: String,
        preferredFormat: StreamOutputFormat,
        customEPGURL: String
    ) async throws -> XtreamServer {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanUA = userAgent.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanEPG = customEPGURL.trimmingCharacters(in: .whitespacesAndNewlines)

        switch sourceKind {
        case .xtream:
            let cleanUser = username.trimmingCharacters(in: .whitespacesAndNewlines)
            let (normalizedURL, accountInfo) = try await testConnection(
                baseURL: baseURL,
                username: cleanUser,
                password: password,
                userAgent: cleanUA
            )

            let server = XtreamServer(
                name: cleanName.isEmpty ? "Xtream Server" : cleanName,
                baseURL: normalizedURL,
                username: cleanUser,
                password: password,
                sourceKind: .xtream,
                colorToken: colorToken,
                userAgent: cleanUA,
                preferredFormat: preferredFormat,
                customEPGURL: cleanEPG,
                accountStatus: accountInfo.status,
                expirationDate: accountInfo.expirationDate,
                activeConnections: accountInfo.activeConnections,
                maxConnections: accountInfo.maxConnections,
                allowedFormatsCSV: accountInfo.allowedFormats.joined(separator: ","),
                serverTimezone: accountInfo.serverTimezone
            )

            modelContext.insert(server)
            try modelContext.save()
            onServerSaved?(server.id)
            try await syncServer(server, modelContext: modelContext)
            return server

        case .m3u:
            let normalizedURL = try M3UClient.normalizePlaylistURL(baseURL)
            let playlist = try await m3uClient.fetchPlaylist(from: normalizedURL, userAgent: cleanUA)
            let resolvedEPG = cleanEPG.isEmpty ? (playlist.epgURL ?? "") : cleanEPG

            let server = XtreamServer(
                name: cleanName.isEmpty ? "M3U Playlist" : cleanName,
                baseURL: normalizedURL,
                username: "",
                password: "",
                sourceKind: .m3u,
                colorToken: colorToken,
                userAgent: cleanUA,
                preferredFormat: preferredFormat,
                customEPGURL: resolvedEPG,
                accountStatus: "Active"
            )

            modelContext.insert(server)
            try modelContext.save()
            onServerSaved?(server.id)
            try await applyM3UPlaylist(playlist, to: server, modelContext: modelContext)
            return server
        }
    }

    func updateServer(
        _ server: XtreamServer,
        modelContext: ModelContext,
        sourceKind: ServerSourceKind? = nil,
        name: String,
        baseURL: String,
        username: String,
        password: String,
        colorToken: ServerColorToken,
        userAgent: String,
        preferredFormat: StreamOutputFormat,
        customEPGURL: String
    ) async throws {
        let effectiveKind = sourceKind ?? server.sourceKind
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanUA = userAgent.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanEPG = customEPGURL.trimmingCharacters(in: .whitespacesAndNewlines)

        switch effectiveKind {
        case .xtream:
            let cleanUser = username.trimmingCharacters(in: .whitespacesAndNewlines)
            let (normalizedURL, accountInfo) = try await testConnection(
                baseURL: baseURL,
                username: cleanUser,
                password: password,
                userAgent: cleanUA
            )

            server.sourceKind = .xtream
            server.name = cleanName.isEmpty ? server.name : cleanName
            server.baseURL = normalizedURL
            server.username = cleanUser
            server.password = password
            server.colorToken = colorToken
            server.userAgent = cleanUA
            server.preferredFormat = preferredFormat
            server.customEPGURL = cleanEPG
            server.accountStatus = accountInfo.status
            server.expirationDate = accountInfo.expirationDate
            server.activeConnections = accountInfo.activeConnections
            server.maxConnections = accountInfo.maxConnections
            server.allowedFormatsCSV = accountInfo.allowedFormats.joined(separator: ",")
            server.serverTimezone = accountInfo.serverTimezone

            try modelContext.save()
            lastAutoCatalogFailureByServerID.removeValue(forKey: server.id)
            lastAutoEPGFailureByServerID.removeValue(forKey: server.id)
            onServerSaved?(server.id)
            try await syncServer(server, modelContext: modelContext)

        case .m3u:
            let normalizedURL = try M3UClient.normalizePlaylistURL(baseURL)
            let playlist = try await m3uClient.fetchPlaylist(from: normalizedURL, userAgent: cleanUA)
            let resolvedEPG = cleanEPG.isEmpty ? (playlist.epgURL ?? "") : cleanEPG

            server.sourceKind = .m3u
            server.name = cleanName.isEmpty ? server.name : cleanName
            server.baseURL = normalizedURL
            server.username = ""
            server.password = ""
            server.colorToken = colorToken
            server.userAgent = cleanUA
            server.preferredFormat = preferredFormat
            server.customEPGURL = resolvedEPG
            server.accountStatus = "Active"
            server.expirationDate = nil
            server.activeConnections = 0
            server.maxConnections = 1
            server.allowedFormatsCSV = ""
            server.serverTimezone = ""

            try modelContext.save()
            lastAutoCatalogFailureByServerID.removeValue(forKey: server.id)
            lastAutoEPGFailureByServerID.removeValue(forKey: server.id)
            onServerSaved?(server.id)
            try await applyM3UPlaylist(playlist, to: server, modelContext: modelContext)
        }
    }

    func syncServer(_ server: XtreamServer, modelContext: ModelContext) async throws {
        let serverID = server.id
        guard !syncingServerIDs.contains(serverID) else { return }
        let baseURL = server.baseURL
        let username = server.username
        let password = server.password
        let userAgent = server.userAgent
        let sourceKind = server.sourceKind
        syncingServerIDs.insert(serverID)
        defer { syncingServerIDs.remove(serverID) }

        do {
            switch sourceKind {
            case .xtream:
                async let accountTask = xtreamClient.authenticate(
                    baseURL: baseURL,
                    username: username,
                    password: password,
                    userAgent: userAgent
                )
                async let categoriesTask = xtreamClient.fetchLiveCategories(
                    baseURL: baseURL,
                    username: username,
                    password: password,
                    userAgent: userAgent
                )
                async let streamsTask = xtreamClient.fetchLiveStreams(
                    baseURL: baseURL,
                    username: username,
                    password: password,
                    userAgent: userAgent
                )

                let (accountInfo, remoteCategories, remoteStreams) = try await (accountTask, categoriesTask, streamsTask)
                guard let liveServer = fetchServer(id: serverID, modelContext: modelContext) else { return }

                liveServer.accountStatus = accountInfo.status
                liveServer.expirationDate = accountInfo.expirationDate
                liveServer.activeConnections = accountInfo.activeConnections
                liveServer.maxConnections = accountInfo.maxConnections
                liveServer.allowedFormatsCSV = accountInfo.allowedFormats.joined(separator: ",")
                liveServer.serverTimezone = accountInfo.serverTimezone

                let rawCategories = remoteCategories.map {
                    RawCatalogCategory(id: $0.categoryID.value, name: $0.categoryName)
                }
                let rawChannels = remoteStreams.map {
                    RawCatalogChannel(
                        streamID: $0.streamID.value,
                        name: $0.name,
                        categoryID: $0.categoryID?.value ?? "",
                        epgChannelID: $0.epgChannelID?.value ?? "",
                        iconURL: $0.streamIcon?.value ?? "",
                        directStreamURL: "",
                        streamUserAgent: "",
                        isRadio: $0.isRadioStream,
                        languageHint: ""
                    )
                }
                try await replaceCatalog(
                    for: liveServer,
                    categories: rawCategories,
                    channels: rawChannels,
                    autoEnableAllIfNoSports: false,
                    modelContext: modelContext
                )

            case .m3u:
                let playlist = try await m3uClient.fetchPlaylist(from: baseURL, userAgent: userAgent)
                guard let liveServer = fetchServer(id: serverID, modelContext: modelContext) else { return }
                if liveServer.customEPGURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                   let detectedEPG = playlist.epgURL {
                    liveServer.customEPGURL = detectedEPG
                }
                liveServer.accountStatus = "Active"
                try await applyM3UPlaylist(playlist, to: liveServer, modelContext: modelContext)
            }
            lastAutoCatalogFailureByServerID.removeValue(forKey: serverID)
        } catch {
            lastErrorMessage = error.localizedDescription
            throw error
        }
    }

    private func applyM3UPlaylist(
        _ playlist: M3UPlaylist,
        to server: XtreamServer,
        modelContext: ModelContext
    ) async throws {
        var seenGroups = Set<String>()
        var categories: [RawCatalogCategory] = []
        var channels: [RawCatalogChannel] = []
        channels.reserveCapacity(playlist.entries.count)

        for entry in playlist.entries {
            let groupName = entry.groupTitle.isEmpty ? "General" : entry.groupTitle
            if seenGroups.insert(groupName).inserted {
                categories.append(RawCatalogCategory(id: groupName, name: groupName))
            }
            channels.append(
                RawCatalogChannel(
                    streamID: entry.streamID,
                    name: entry.name,
                    categoryID: groupName,
                    epgChannelID: entry.tvgID,
                    iconURL: entry.tvgLogo,
                    directStreamURL: entry.streamURL,
                    streamUserAgent: entry.userAgent,
                    isRadio: entry.isRadio,
                    languageHint: entry.language
                )
            )
        }

        try await replaceCatalog(
            for: server,
            categories: categories,
            channels: channels,
            autoEnableAllIfNoSports: true,
            modelContext: modelContext
        )
    }

    private func replaceCatalog(
        for server: XtreamServer,
        categories rawCategories: [RawCatalogCategory],
        channels rawChannels: [RawCatalogChannel],
        autoEnableAllIfNoSports: Bool,
        modelContext: ModelContext
    ) async throws {
        let serverID = server.id
        let existingCategoriesDescriptor = FetchDescriptor<LiveCategory>(
            predicate: #Predicate { $0.serverID == serverID }
        )
        let existingCategories = try modelContext.fetch(existingCategoriesDescriptor)
        var existingCategoriesByID: [String: LiveCategory] = [:]
        for category in existingCategories {
            if existingCategoriesByID[category.categoryID] == nil {
                existingCategoriesByID[category.categoryID] = category
            } else {
                modelContext.delete(category)
            }
        }
        let existingEnabledByCategoryID = existingCategoriesByID.mapValues(\.isEnabled)
        let syncedEnabledCategories = pendingSyncedEnabledCategoryIDs.removeValue(forKey: serverID)
        let isInitialSync = existingEnabledByCategoryID.isEmpty && syncedEnabledCategories == nil

        let prepared = await Task.detached(priority: .utility) {
            let anySportsDetected = rawCategories.contains {
                SportsCategoryDetector.isSportsOrTargetBroadcastCategory($0.name)
            }
            let enableAllOnInitialM3U = autoEnableAllIfNoSports && isInitialSync && !anySportsDetected

            var seenCategoryIDs = Set<String>()
            var categoryNameByID: [String: String] = [:]
            var radioCategoryIDs = Set<String>()
            var preparedCategories: [PreparedCatalogCategory] = []
            preparedCategories.reserveCapacity(rawCategories.count)

            for item in rawCategories {
                guard seenCategoryIDs.insert(item.id).inserted else { continue }
                categoryNameByID[item.id] = item.name
                let detectedSports = SportsCategoryDetector.isSportsOrTargetBroadcastCategory(item.name)
                let detectedRadio = SportsCategoryDetector.isRadioCategory(item.name)
                if detectedRadio {
                    radioCategoryIDs.insert(item.id)
                }
                preparedCategories.append(
                    PreparedCatalogCategory(
                        id: item.id,
                        name: item.name,
                        isSportsDetected: detectedSports,
                        isRadioDetected: detectedRadio
                    )
                )
            }

            var insertedStreamIDs = Set<Int>()
            var preparedChannels: [PreparedCatalogChannel] = []
            preparedChannels.reserveCapacity(rawChannels.count)

            for item in rawChannels {
                guard insertedStreamIDs.insert(item.streamID).inserted else { continue }
                let catName = categoryNameByID[item.categoryID] ?? ""
                let normalized = ChannelNormalizer.normalize(
                    name: item.name,
                    categoryName: catName
                )
                let effectiveIsRadio = item.isRadio
                    || radioCategoryIDs.contains(item.categoryID)
                    || SportsCategoryDetector.isAudioStreamURL(item.directStreamURL)

                preparedChannels.append(
                    PreparedCatalogChannel(
                        streamID: item.streamID,
                        name: item.name,
                        categoryID: item.categoryID,
                        categoryName: catName,
                        epgChannelID: item.epgChannelID,
                        iconURL: item.iconURL,
                        directStreamURL: item.directStreamURL,
                        streamUserAgent: item.streamUserAgent,
                        languageHint: item.languageHint,
                        isRadio: effectiveIsRadio,
                        normalized: normalized
                    )
                )
            }

            return PreparedCatalog(
                enableAllOnInitialM3U: enableAllOnInitialM3U,
                categories: preparedCategories,
                channels: preparedChannels
            )
        }.value

        for item in prepared.categories {
            let wasEnabled = existingEnabledByCategoryID[item.id]
            let isEnabled = prepared.enableAllOnInitialM3U
                ? true
                : (syncedEnabledCategories.map { $0.contains(item.id) } ?? (wasEnabled ?? item.isSportsDetected))
            if let existingCategory = existingCategoriesByID.removeValue(forKey: item.id) {
                if existingCategory.name != item.name { existingCategory.name = item.name }
                if existingCategory.isSportsDetected != item.isSportsDetected { existingCategory.isSportsDetected = item.isSportsDetected }
                if existingCategory.isRadioDetected != item.isRadioDetected { existingCategory.isRadioDetected = item.isRadioDetected }
                if existingCategory.isEnabled != isEnabled { existingCategory.isEnabled = isEnabled }
            } else {
                let category = LiveCategory(
                    serverID: serverID,
                    categoryID: item.id,
                    name: item.name,
                    isSportsDetected: item.isSportsDetected,
                    isEnabled: isEnabled,
                    isRadioDetected: item.isRadioDetected
                )
                modelContext.insert(category)
            }
        }
        for staleCategory in existingCategoriesByID.values {
            modelContext.delete(staleCategory)
        }

        let existingChannelsDescriptor = FetchDescriptor<LiveChannel>(
            predicate: #Predicate { $0.serverID == serverID }
        )
        let existingChannels = try modelContext.fetch(existingChannelsDescriptor)
        var existingChannelsByStreamID: [Int: LiveChannel] = [:]
        var lastWatchedAtByStreamID: [Int: Date] = [:]
        for channel in existingChannels {
            if let watchedAt = channel.lastWatchedAt {
                if let current = lastWatchedAtByStreamID[channel.streamID] {
                    lastWatchedAtByStreamID[channel.streamID] = max(current, watchedAt)
                } else {
                    lastWatchedAtByStreamID[channel.streamID] = watchedAt
                }
            }
            if existingChannelsByStreamID[channel.streamID] == nil {
                existingChannelsByStreamID[channel.streamID] = channel
            } else {
                modelContext.delete(channel)
            }
        }
        let syncedFavorites = pendingSyncedFavoriteStreamIDs.removeValue(forKey: serverID) ?? []
        let syncedRecentByStreamID = pendingSyncedRecentChannelsByServerID.removeValue(forKey: serverID) ?? [:]
        for (streamID, watchedAt) in syncedRecentByStreamID {
            if let current = lastWatchedAtByStreamID[streamID] {
                lastWatchedAtByStreamID[streamID] = max(current, watchedAt)
            } else {
                lastWatchedAtByStreamID[streamID] = watchedAt
            }
        }
        let favoriteStreamIDs = Set(existingChannelsByStreamID.values.filter(\.isFavorite).map(\.streamID)).union(syncedFavorites)
        let resolvedEPGIDByStreamID: [Int: String] = Dictionary(
            existingChannelsByStreamID.values.compactMap { channel in
                channel.resolvedEPGChannelID.isEmpty ? nil : (channel.streamID, channel.resolvedEPGChannelID)
            },
            uniquingKeysWith: { first, _ in first }
        )

        for (index, item) in prepared.channels.enumerated() {
            if index > 0 && index.isMultiple(of: 1000) {
                await Task.yield()
            }

            let isFavorite = favoriteStreamIDs.contains(item.streamID)
            let resolvedEPGID = resolvedEPGIDByStreamID[item.streamID] ?? ""
            let lastWatchedAt = lastWatchedAtByStreamID[item.streamID]
            let normalized = item.normalized
            let regionRaw = normalized.region.rawValue
            let resolutionTierRaw = normalized.resolutionTier.rawValue

            if let existingChannel = existingChannelsByStreamID.removeValue(forKey: item.streamID) {
                if existingChannel.name != item.name { existingChannel.name = item.name }
                if existingChannel.normalizedName != normalized.cleanedName { existingChannel.normalizedName = normalized.cleanedName }
                if existingChannel.canonicalNetworkID != normalized.canonicalNetworkID { existingChannel.canonicalNetworkID = normalized.canonicalNetworkID }
                if existingChannel.regionRaw != regionRaw { existingChannel.regionRaw = regionRaw }
                if existingChannel.resolutionTierRaw != resolutionTierRaw { existingChannel.resolutionTierRaw = resolutionTierRaw }
                if existingChannel.fpsHint != normalized.fpsHint { existingChannel.fpsHint = normalized.fpsHint }
                if existingChannel.isRaw != normalized.isRaw { existingChannel.isRaw = normalized.isRaw }
                if existingChannel.isBackup != normalized.isBackup { existingChannel.isBackup = normalized.isBackup }
                if existingChannel.isEventChannel != normalized.isEventChannel { existingChannel.isEventChannel = normalized.isEventChannel }
                if existingChannel.categoryID != item.categoryID { existingChannel.categoryID = item.categoryID }
                if existingChannel.categoryName != item.categoryName { existingChannel.categoryName = item.categoryName }
                if existingChannel.epgChannelID != item.epgChannelID { existingChannel.epgChannelID = item.epgChannelID }
                if existingChannel.iconURL != item.iconURL { existingChannel.iconURL = item.iconURL }
                if existingChannel.isFavorite != isFavorite { existingChannel.isFavorite = isFavorite }
                if existingChannel.directStreamURL != item.directStreamURL { existingChannel.directStreamURL = item.directStreamURL }
                if existingChannel.streamUserAgent != item.streamUserAgent { existingChannel.streamUserAgent = item.streamUserAgent }
                if existingChannel.resolvedEPGChannelID != resolvedEPGID { existingChannel.resolvedEPGChannelID = resolvedEPGID }
                if existingChannel.lastWatchedAt != lastWatchedAt { existingChannel.lastWatchedAt = lastWatchedAt }
                if existingChannel.isRadio != item.isRadio { existingChannel.isRadio = item.isRadio }
                if existingChannel.languageHint != item.languageHint { existingChannel.languageHint = item.languageHint }
            } else {
                let channel = LiveChannel(
                    serverID: serverID,
                    streamID: item.streamID,
                    name: item.name,
                    normalizedName: normalized.cleanedName,
                    canonicalNetworkID: normalized.canonicalNetworkID,
                    region: normalized.region,
                    resolutionTier: normalized.resolutionTier,
                    fpsHint: normalized.fpsHint,
                    isRaw: normalized.isRaw,
                    isBackup: normalized.isBackup,
                    isEventChannel: normalized.isEventChannel,
                    categoryID: item.categoryID,
                    categoryName: item.categoryName,
                    epgChannelID: item.epgChannelID,
                    iconURL: item.iconURL,
                    isFavorite: isFavorite,
                    directStreamURL: item.directStreamURL,
                    streamUserAgent: item.streamUserAgent,
                    resolvedEPGChannelID: resolvedEPGID,
                    lastWatchedAt: lastWatchedAt,
                    isRadio: item.isRadio,
                    languageHint: item.languageHint
                )
                modelContext.insert(channel)
            }
        }
        for staleChannel in existingChannelsByStreamID.values {
            modelContext.delete(staleChannel)
        }

        guard let liveServer = fetchServer(id: serverID, modelContext: modelContext) else { return }
        liveServer.lastSyncedAt = .now
        try modelContext.save()
        catalogRevision += 1
        matchingRevision += 1
        if !syncedRecentByStreamID.isEmpty {
            recentRevision += 1
        }
    }

    func setCategoryEnabled(_ category: LiveCategory, isEnabled: Bool, modelContext: ModelContext) {
        guard category.isEnabled != isEnabled else { return }
        category.isEnabled = isEnabled
        try? modelContext.save()
        matchingRevision += 1
        onCategoriesChanged?(category.serverID)
    }

    func toggleCategory(_ category: LiveCategory, modelContext: ModelContext) {
        setCategoryEnabled(category, isEnabled: !category.isEnabled, modelContext: modelContext)
    }

    func autoSelectSportsCategories(for serverID: UUID, modelContext: ModelContext) {
        let descriptor = FetchDescriptor<LiveCategory>(
            predicate: #Predicate { $0.serverID == serverID }
        )
        guard let categories = try? modelContext.fetch(descriptor) else { return }
        for category in categories {
            category.isEnabled = category.isSportsDetected
        }
        try? modelContext.save()
        matchingRevision += 1
        onCategoriesChanged?(serverID)
    }

    func setAllCategoriesEnabled(_ enabled: Bool, for serverID: UUID, modelContext: ModelContext) {
        let descriptor = FetchDescriptor<LiveCategory>(
            predicate: #Predicate { $0.serverID == serverID }
        )
        guard let categories = try? modelContext.fetch(descriptor) else { return }
        for category in categories {
            category.isEnabled = enabled
        }
        try? modelContext.save()
        matchingRevision += 1
        onCategoriesChanged?(serverID)
    }

    func toggleFavorite(channelID: String, modelContext: ModelContext) {
        var descriptor = FetchDescriptor<LiveChannel>(
            predicate: #Predicate { $0.id == channelID }
        )
        descriptor.fetchLimit = 1
        guard let channel = try? modelContext.fetch(descriptor).first else { return }
        channel.isFavorite.toggle()
        try? modelContext.save()
        favoritesRevision += 1
        lastFavoriteChange = FavoriteChange(
            channelID: channelID,
            isFavorite: channel.isFavorite,
            revision: favoritesRevision
        )
        matchingRevision += 1
        onFavoritesChanged?(channel.serverID)
    }

    func recordChannelWatched(channelID: String, at watchedAt: Date = .now, modelContext: ModelContext) {
        var descriptor = FetchDescriptor<LiveChannel>(
            predicate: #Predicate { $0.id == channelID }
        )
        descriptor.fetchLimit = 1
        guard let channel = try? modelContext.fetch(descriptor).first else { return }

        channel.lastWatchedAt = watchedAt

        let recentDescriptor = FetchDescriptor<LiveChannel>(
            predicate: #Predicate { $0.lastWatchedAt != nil }
        )
        let recentChannels = ((try? modelContext.fetch(recentDescriptor)) ?? []).sorted { lhs, rhs in
            let lhsDate = lhs.lastWatchedAt ?? .distantPast
            let rhsDate = rhs.lastWatchedAt ?? .distantPast
            if lhsDate != rhsDate {
                return lhsDate > rhsDate
            }
            return lhs.id < rhs.id
        }
        if recentChannels.count > Self.maxRecentChannels {
            for overflowChannel in recentChannels.dropFirst(Self.maxRecentChannels) {
                overflowChannel.lastWatchedAt = nil
            }
        }

        try? modelContext.save()
        recentRevision += 1
        onChannelWatched?(channel.serverID, channel.streamID, watchedAt)
    }

    func removeFromRecent(channelID: String, at removedAt: Date = .now, modelContext: ModelContext) {
        var descriptor = FetchDescriptor<LiveChannel>(
            predicate: #Predicate { $0.id == channelID }
        )
        descriptor.fetchLimit = 1
        guard let channel = try? modelContext.fetch(descriptor).first,
              channel.lastWatchedAt != nil else {
            return
        }
        channel.lastWatchedAt = nil
        try? modelContext.save()
        recentRevision += 1
        onRecentChannelRemoved?(channel.serverID, channel.streamID, removedAt)
    }

    func backfillRadioMetadata(modelContext: ModelContext, notifyChanges: Bool = true) async {
        struct RadioCategoryInput: Sendable {
            let id: String
            let name: String
            let isRadioDetected: Bool
        }
        struct RadioChannelInput: Sendable {
            let id: String
            let categoryName: String
            let directStreamURL: String
        }

        let categories = (try? modelContext.fetch(FetchDescriptor<LiveCategory>())) ?? []
        let channels = (try? modelContext.fetch(
            FetchDescriptor<LiveChannel>(predicate: #Predicate { $0.isRadio == false })
        )) ?? []

        let categoryInputs = categories.map {
            RadioCategoryInput(id: $0.id, name: $0.name, isRadioDetected: $0.isRadioDetected)
        }
        let channelInputs = channels.map {
            RadioChannelInput(id: $0.id, categoryName: $0.categoryName, directStreamURL: $0.directStreamURL)
        }

        let (changedCategories, newlyRadioChannelIDs) = await Task.detached(priority: .utility) {
            var categoryDiffs: [String: Bool] = [:]
            for item in categoryInputs {
                let detectedRadio = SportsCategoryDetector.isRadioCategory(item.name)
                if item.isRadioDetected != detectedRadio {
                    categoryDiffs[item.id] = detectedRadio
                }
            }

            var radioChannelIDs = Set<String>()
            for item in channelInputs {
                if SportsCategoryDetector.isRadioCategory(item.categoryName)
                    || SportsCategoryDetector.isAudioStreamURL(item.directStreamURL) {
                    radioChannelIDs.insert(item.id)
                }
            }
            return (categoryDiffs, radioChannelIDs)
        }.value

        guard !changedCategories.isEmpty || !newlyRadioChannelIDs.isEmpty else { return }

        for category in categories {
            if let detectedRadio = changedCategories[category.id], category.isRadioDetected != detectedRadio {
                category.isRadioDetected = detectedRadio
            }
        }
        for channel in channels where newlyRadioChannelIDs.contains(channel.id) {
            if !channel.isRadio {
                channel.isRadio = true
            }
        }

        try? modelContext.save()
        if notifyChanges {
            catalogRevision += 1
            matchingRevision += 1
        }
    }

    func reNormalizeStoredData(
        modelContext: ModelContext,
        enableNewlyDetectedCategories: Bool,
        notifyChanges: Bool = true
    ) async {
        struct StoredCategoryInput: Sendable {
            let id: String
            let name: String
            let isSportsDetected: Bool
            let isRadioDetected: Bool
            let isEnabled: Bool
        }
        struct StoredChannelInput: Sendable {
            let id: String
            let name: String
            let categoryName: String
            let directStreamURL: String
            let normalizedName: String
            let canonicalNetworkID: String?
            let regionRaw: String
            let resolutionTierRaw: Int
            let fpsHint: Int?
            let isRaw: Bool
            let isBackup: Bool
            let isEventChannel: Bool
            let isRadio: Bool
        }
        struct CategoryDiff: Sendable {
            let id: String
            let isSportsDetected: Bool
            let isRadioDetected: Bool
            let isEnabled: Bool
        }
        struct ChannelDiff: Sendable {
            let id: String
            let normalized: NormalizedChannelInfo
            let shouldMarkRadio: Bool
        }

        let categories = (try? modelContext.fetch(FetchDescriptor<LiveCategory>())) ?? []
        let channels = (try? modelContext.fetch(FetchDescriptor<LiveChannel>())) ?? []

        let categoryInputs = categories.map {
            StoredCategoryInput(
                id: $0.id,
                name: $0.name,
                isSportsDetected: $0.isSportsDetected,
                isRadioDetected: $0.isRadioDetected,
                isEnabled: $0.isEnabled
            )
        }
        let channelInputs = channels.map {
            StoredChannelInput(
                id: $0.id,
                name: $0.name,
                categoryName: $0.categoryName,
                directStreamURL: $0.directStreamURL,
                normalizedName: $0.normalizedName,
                canonicalNetworkID: $0.canonicalNetworkID,
                regionRaw: $0.regionRaw,
                resolutionTierRaw: $0.resolutionTierRaw,
                fpsHint: $0.fpsHint,
                isRaw: $0.isRaw,
                isBackup: $0.isBackup,
                isEventChannel: $0.isEventChannel,
                isRadio: $0.isRadio
            )
        }

        let (catDiffs, chanDiffs) = await Task.detached(priority: .utility) {
            var categoryDiffs: [String: CategoryDiff] = [:]
            for item in categoryInputs {
                let detected = SportsCategoryDetector.isSportsOrTargetBroadcastCategory(item.name)
                let detectedRadio = SportsCategoryDetector.isRadioCategory(item.name)
                let nextEnabled = (enableNewlyDetectedCategories && detected) ? true : item.isEnabled
                if item.isSportsDetected != detected || item.isRadioDetected != detectedRadio || item.isEnabled != nextEnabled {
                    categoryDiffs[item.id] = CategoryDiff(
                        id: item.id,
                        isSportsDetected: detected,
                        isRadioDetected: detectedRadio,
                        isEnabled: nextEnabled
                    )
                }
            }

            var channelDiffs: [String: ChannelDiff] = [:]
            for item in channelInputs {
                let normalized = ChannelNormalizer.normalize(
                    name: item.name,
                    categoryName: item.categoryName
                )
                let shouldMarkRadio = !item.isRadio && (
                    SportsCategoryDetector.isRadioCategory(item.categoryName)
                        || SportsCategoryDetector.isAudioStreamURL(item.directStreamURL)
                )
                let changed = item.normalizedName != normalized.cleanedName
                    || item.canonicalNetworkID != normalized.canonicalNetworkID
                    || item.regionRaw != normalized.region.rawValue
                    || item.resolutionTierRaw != normalized.resolutionTier.rawValue
                    || item.fpsHint != normalized.fpsHint
                    || item.isRaw != normalized.isRaw
                    || item.isBackup != normalized.isBackup
                    || item.isEventChannel != normalized.isEventChannel
                    || shouldMarkRadio
                if changed {
                    channelDiffs[item.id] = ChannelDiff(
                        id: item.id,
                        normalized: normalized,
                        shouldMarkRadio: shouldMarkRadio
                    )
                }
            }
            return (categoryDiffs, channelDiffs)
        }.value

        let didChange = !catDiffs.isEmpty || !chanDiffs.isEmpty
        if didChange {
            for category in categories {
                guard let diff = catDiffs[category.id] else { continue }
                if category.isSportsDetected != diff.isSportsDetected { category.isSportsDetected = diff.isSportsDetected }
                if category.isRadioDetected != diff.isRadioDetected { category.isRadioDetected = diff.isRadioDetected }
                if category.isEnabled != diff.isEnabled { category.isEnabled = diff.isEnabled }
            }

            for channel in channels {
                guard let diff = chanDiffs[channel.id] else { continue }
                let normalized = diff.normalized
                if channel.normalizedName != normalized.cleanedName { channel.normalizedName = normalized.cleanedName }
                if channel.canonicalNetworkID != normalized.canonicalNetworkID { channel.canonicalNetworkID = normalized.canonicalNetworkID }
                if channel.regionRaw != normalized.region.rawValue { channel.regionRaw = normalized.region.rawValue }
                if channel.resolutionTierRaw != normalized.resolutionTier.rawValue { channel.resolutionTierRaw = normalized.resolutionTier.rawValue }
                if channel.fpsHint != normalized.fpsHint { channel.fpsHint = normalized.fpsHint }
                if channel.isRaw != normalized.isRaw { channel.isRaw = normalized.isRaw }
                if channel.isBackup != normalized.isBackup { channel.isBackup = normalized.isBackup }
                if channel.isEventChannel != normalized.isEventChannel { channel.isEventChannel = normalized.isEventChannel }
                if diff.shouldMarkRadio && !channel.isRadio { channel.isRadio = true }
            }

            try? modelContext.save()
        }
        if notifyChanges {
            catalogRevision += 1
            matchingRevision += 1
        }
    }

    @discardableResult
    func syncEPG(for server: XtreamServer, modelContext: ModelContext) async throws -> Int {
        struct EPGTargetChannelInput: Sendable {
            let id: String
            let epgChannelID: String
            let normalizedName: String
            let canonicalNetworkID: String?
            let region: BroadcastRegion
        }

        let serverID = server.id
        guard !epgSyncingServerIDs.contains(serverID) else { return 0 }

        let customURL = server.customEPGURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let epgURL: URL? = if !customURL.isEmpty {
            URL(string: customURL)
        } else if server.sourceKind == .xtream {
            XtreamClient.buildXMLTVURL(
                baseURL: server.baseURL,
                username: server.username,
                password: server.password
            )
        } else {
            nil
        }

        guard let epgURL else {
            throw server.sourceKind == .m3u ? XtreamError.missingEPGURL : XtreamError.invalidURL
        }

        let userAgent = server.userAgent
        let offsetMinutes = server.epgOffsetMinutes

        let categories = (try? modelContext.fetch(
            FetchDescriptor<LiveCategory>(predicate: #Predicate { $0.serverID == serverID })
        )) ?? []
        let enabledCategoryIDs = Set(categories.filter(\.isEnabled).map(\.categoryID))

        let channelDescriptor = FetchDescriptor<LiveChannel>(
            predicate: #Predicate { $0.serverID == serverID }
        )
        let serverChannels = (try? modelContext.fetch(channelDescriptor)) ?? []

        var eligibleInputs: [EPGTargetChannelInput] = []
        eligibleInputs.reserveCapacity(serverChannels.count)
        for channel in serverChannels {
            let isEligible = categories.isEmpty || channel.isFavorite || channel.lastWatchedAt != nil || enabledCategoryIDs.contains(channel.categoryID)
            guard isEligible else { continue }
            eligibleInputs.append(
                EPGTargetChannelInput(
                    id: channel.id,
                    epgChannelID: channel.epgChannelID,
                    normalizedName: channel.normalizedName,
                    canonicalNetworkID: channel.canonicalNetworkID,
                    region: channel.region
                )
            )
        }

        let (allowedChannelIDs, channelTargets) = await Task.detached(priority: .utility) {
            var allowed = Set<String>()
            var targets: [XMLTVChannelTarget] = []
            targets.reserveCapacity(eligibleInputs.count)

            for channel in eligibleInputs {
                let stripped = HeyWhatsOnClient.stripProviderPrefix(from: channel.epgChannelID)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .lowercased()
                if !stripped.isEmpty {
                    allowed.insert(stripped)
                }

                let aliasID = NetworkAliasRegistry.resolveXMLTVChannelID(
                    cleanedName: channel.normalizedName,
                    region: channel.region
                )
                if let aliasID, !aliasID.isEmpty {
                    allowed.insert(aliasID)
                }

                targets.append(
                    XMLTVChannelTarget(
                        channelID: channel.id,
                        normalizedName: channel.normalizedName,
                        canonicalNetworkID: channel.canonicalNetworkID ?? NetworkAliasRegistry.resolve(
                            cleanedName: channel.normalizedName,
                            region: channel.region
                        ),
                        region: channel.region,
                        strippedEPGID: stripped,
                        aliasXMLTVID: aliasID
                    )
                )
            }
            return (allowed, targets)
        }.value

        epgSyncingServerIDs.insert(serverID)
        defer { epgSyncingServerIDs.remove(serverID) }

        do {
            let tempFileURL = try await xtreamClient.downloadEPGFile(from: epgURL, userAgent: userAgent)
            defer { try? FileManager.default.removeItem(at: tempFileURL) }

            let now = Date.now
            let windowStart = now.addingTimeInterval(-3600)
            let windowEnd = now.addingTimeInterval(36 * 3600)
            let parseResult = try await xmltvParser.parseWithMatching(
                fileURL: tempFileURL,
                serverID: serverID,
                allowedChannelIDs: allowedChannelIDs,
                channelTargets: channelTargets,
                windowStart: windowStart,
                windowEnd: windowEnd,
                offsetMinutes: offsetMinutes
            )

            guard fetchServer(id: serverID, modelContext: modelContext) != nil else { return 0 }

            try modelContext.delete(
                model: EPGProgram.self,
                where: #Predicate { $0.serverID == serverID }
            )
            try modelContext.save()

            for (index, snapshot) in parseResult.programs.enumerated() {
                if index > 0 && index.isMultiple(of: 1000) {
                    await Task.yield()
                }
                let record = EPGProgram(
                    id: snapshot.id,
                    serverID: snapshot.serverID,
                    channelEPGID: snapshot.channelEPGID,
                    title: snapshot.title,
                    subtitle: snapshot.subtitle,
                    descriptionText: snapshot.descriptionText,
                    startAt: snapshot.startAt,
                    endAt: snapshot.endAt
                )
                modelContext.insert(record)
            }

            let liveChannels = (try? modelContext.fetch(
                FetchDescriptor<LiveChannel>(predicate: #Predicate { $0.serverID == serverID })
            )) ?? []
            for channel in liveChannels {
                let nextResolvedID = parseResult.matchedEPGIDByChannelID[channel.id] ?? ""
                if channel.resolvedEPGChannelID != nextResolvedID {
                    channel.resolvedEPGChannelID = nextResolvedID
                }
            }

            guard let liveServer = fetchServer(id: serverID, modelContext: modelContext) else { return 0 }
            liveServer.lastEPGSyncedAt = .now
            try modelContext.save()
            lastAutoEPGFailureByServerID.removeValue(forKey: serverID)
            epgRevision += 1
            matchingRevision += 1
            return parseResult.programs.count
        } catch {
            lastErrorMessage = error.localizedDescription
            throw error
        }
    }

    /// Refreshes stale channel catalogs and EPG guides (> 12h old by default), syncing catalogs before EPGs per server.
    @discardableResult
    func refreshStaleDataIfNeeded(
        modelContext: ModelContext,
        policy: AutoRefreshPolicy = AutoRefreshPolicy(),
        now: Date = .now
    ) async -> StaleRefreshSummary {
        var summary = StaleRefreshSummary()
        guard !isAutoRefreshing else { return summary }
        isAutoRefreshing = true
        defer { isAutoRefreshing = false }

        let serverDescriptor = FetchDescriptor<XtreamServer>(
            sortBy: [SortDescriptor(\.createdAt)]
        )
        let serverIDs = ((try? modelContext.fetch(serverDescriptor)) ?? []).map(\.id)

        for serverID in serverIDs {
            guard !Task.isCancelled else { break }
            guard let server = fetchServer(id: serverID, modelContext: modelContext) else { continue }

            if !isSyncing(serverID),
               policy.shouldRefreshCatalog(
                   lastSyncedAt: server.lastSyncedAt,
                   lastAttemptAt: lastAutoCatalogFailureByServerID[serverID],
                   now: now
               ) {
                do {
                    try await syncServer(server, modelContext: modelContext)
                    lastAutoCatalogFailureByServerID.removeValue(forKey: serverID)
                    summary.refreshedCatalogServerIDs.append(serverID)
                } catch is CancellationError {
                    break
                } catch let urlError as URLError where urlError.code == .cancelled {
                    break
                } catch {
                    lastAutoCatalogFailureByServerID[serverID] = now
                    summary.failedCatalogServerIDs.append(serverID)
                }
            }

            guard !Task.isCancelled else { break }
            guard let refreshedServer = fetchServer(id: serverID, modelContext: modelContext) else { continue }

            if !isSyncingEPG(serverID),
               policy.shouldRefreshEPG(
                   hasSyncedCatalog: refreshedServer.lastSyncedAt != nil,
                   hasEPGSource: refreshedServer.hasEPGSource,
                   lastEPGSyncedAt: refreshedServer.lastEPGSyncedAt,
                   lastAttemptAt: lastAutoEPGFailureByServerID[serverID],
                   now: now
               ) {
                do {
                    _ = try await syncEPG(for: refreshedServer, modelContext: modelContext)
                    lastAutoEPGFailureByServerID.removeValue(forKey: serverID)
                    summary.refreshedEPGServerIDs.append(serverID)
                } catch is CancellationError {
                    break
                } catch let urlError as URLError where urlError.code == .cancelled {
                    break
                } catch {
                    lastAutoEPGFailureByServerID[serverID] = now
                    summary.failedEPGServerIDs.append(serverID)
                }
            }
        }

        return summary
    }

    func epgProgramsByKey(
        modelContext: ModelContext,
        windowStart: Date = Date.now.addingTimeInterval(-3600),
        windowEnd: Date = Date.now.addingTimeInterval(12 * 3600)
    ) -> [String: [EPGProgramSnapshot]] {
        let descriptor = FetchDescriptor<EPGProgram>(
            predicate: #Predicate { $0.endAt > windowStart && $0.startAt < windowEnd },
            sortBy: [SortDescriptor(\.startAt)]
        )
        let programs = (try? modelContext.fetch(descriptor)) ?? []
        var grouped: [String: [EPGProgramSnapshot]] = [:]
        for program in programs {
            let key = "\(program.serverID.uuidString):\(program.channelEPGID)"
            grouped[key, default: []].append(program.toSnapshot())
        }
        return grouped
    }

    func deleteServer(_ server: XtreamServer, modelContext: ModelContext, recordCloudDeletion: Bool = true) {
        if recordCloudDeletion {
            onServerDeleted?(server)
        }
        let serverID = server.id
        lastAutoCatalogFailureByServerID.removeValue(forKey: serverID)
        lastAutoEPGFailureByServerID.removeValue(forKey: serverID)
        pendingSyncedEnabledCategoryIDs.removeValue(forKey: serverID)
        pendingSyncedFavoriteStreamIDs.removeValue(forKey: serverID)
        pendingSyncedRecentChannelsByServerID.removeValue(forKey: serverID)
        try? modelContext.delete(model: LiveCategory.self, where: #Predicate { $0.serverID == serverID })
        try? modelContext.delete(model: LiveChannel.self, where: #Predicate { $0.serverID == serverID })
        try? modelContext.delete(model: EPGProgram.self, where: #Predicate { $0.serverID == serverID })
        try? modelContext.delete(model: ChannelOverride.self, where: #Predicate { $0.serverID == serverID })
        modelContext.delete(server)
        try? modelContext.save()
        catalogRevision += 1
        epgRevision += 1
        matchingRevision += 1
    }

    func applySyncedEnabledCategories(_ enabledIDs: Set<String>, for serverID: UUID, modelContext: ModelContext) {
        let descriptor = FetchDescriptor<LiveCategory>(
            predicate: #Predicate { $0.serverID == serverID }
        )
        guard let categories = try? modelContext.fetch(descriptor) else { return }
        var changed = false
        for category in categories {
            let expected = enabledIDs.contains(category.categoryID)
            if category.isEnabled != expected {
                category.isEnabled = expected
                changed = true
            }
        }
        if changed {
            matchingRevision += 1
        }
    }

    func applySyncedFavorites(_ favoriteStreamIDs: Set<Int>, for serverID: UUID, modelContext: ModelContext) {
        let descriptor = FetchDescriptor<LiveChannel>(
            predicate: #Predicate { $0.serverID == serverID }
        )
        guard let channels = try? modelContext.fetch(descriptor) else { return }
        var changed = false
        for channel in channels {
            let expected = favoriteStreamIDs.contains(channel.streamID)
            if channel.isFavorite != expected {
                channel.isFavorite = expected
                changed = true
            }
        }
        if changed {
            favoritesRevision += 1
            matchingRevision += 1
        }
    }

    func applySyncedRecentChannels(_ watchedAtByStreamID: [Int: Date], for serverID: UUID, modelContext: ModelContext) {
        let descriptor = FetchDescriptor<LiveChannel>(
            predicate: #Predicate { $0.serverID == serverID }
        )
        guard let channels = try? modelContext.fetch(descriptor) else { return }
        var changed = false
        for channel in channels {
            let expected = watchedAtByStreamID[channel.streamID]
            let matches = switch (channel.lastWatchedAt, expected) {
            case (.some(let localDate), .some(let syncedDate)):
                abs(localDate.timeIntervalSince(syncedDate)) <= 0.001
            case (nil, nil):
                true
            default:
                false
            }
            if !matches {
                channel.lastWatchedAt = expected
                changed = true
            }
        }
        if changed {
            recentRevision += 1
        }
    }

    func notifySyncedServerListChanged() {
        catalogRevision += 1
        matchingRevision += 1
    }

    func matchingInputsBundle(
        modelContext: ModelContext
    ) -> (tvChannels: [LiveChannelSnapshot], radioChannels: [LiveChannelSnapshot], serversByID: [UUID: ServerSummary]) {
        let servers = (try? modelContext.fetch(FetchDescriptor<XtreamServer>())) ?? []
        let categories = (try? modelContext.fetch(FetchDescriptor<LiveCategory>())) ?? []
        let channels = (try? modelContext.fetch(FetchDescriptor<LiveChannel>())) ?? []
        let overrides = (try? modelContext.fetch(FetchDescriptor<ChannelOverride>())) ?? []

        let serversByID = Dictionary(uniqueKeysWithValues: servers.map { ($0.id, $0.toSummary()) })
        let enabledCategoryKeys = Set(
            categories.filter(\.isEnabled).map { "\($0.serverID.uuidString):\($0.categoryID)" }
        )
        let radioCategoryKeys = Set(
            categories.filter(\.isRadioDetected).map { "\($0.serverID.uuidString):\($0.categoryID)" }
        )
        let serversWithCategoryList = Set(categories.map(\.serverID))
        let overridesByID = Dictionary(uniqueKeysWithValues: overrides.map { ($0.id, $0) })

        var tvChannels: [LiveChannelSnapshot] = []
        var radioChannels: [LiveChannelSnapshot] = []
        tvChannels.reserveCapacity(channels.count)
        radioChannels.reserveCapacity(channels.count)

        for channel in channels {
            let override = overridesByID[channel.id]
            if override?.isHidden == true {
                continue
            }

            let isTVEligible: Bool
            let isRadioEligible: Bool
            if serversWithCategoryList.contains(channel.serverID) {
                let categoryKey = "\(channel.serverID.uuidString):\(channel.categoryID)"
                isTVEligible = enabledCategoryKeys.contains(categoryKey)
                isRadioEligible = isTVEligible || channel.isRadio || radioCategoryKeys.contains(categoryKey)
            } else {
                isTVEligible = true
                isRadioEligible = true
            }

            guard isTVEligible || isRadioEligible else { continue }
            let snapshot = channel.toSnapshot(override: override)
            if isTVEligible {
                tvChannels.append(snapshot)
            }
            if isRadioEligible {
                radioChannels.append(snapshot)
            }
        }

        return (tvChannels, radioChannels, serversByID)
    }

    func matchingInputs(modelContext: ModelContext) -> (channels: [LiveChannelSnapshot], serversByID: [UUID: ServerSummary]) {
        buildMatchingInputs(modelContext: modelContext, includeRadioCategories: false)
    }

    func radioMatchingInputs(modelContext: ModelContext) -> (channels: [LiveChannelSnapshot], serversByID: [UUID: ServerSummary]) {
        buildMatchingInputs(modelContext: modelContext, includeRadioCategories: true)
    }

    private func buildMatchingInputs(
        modelContext: ModelContext,
        includeRadioCategories: Bool
    ) -> (channels: [LiveChannelSnapshot], serversByID: [UUID: ServerSummary]) {
        let servers = (try? modelContext.fetch(FetchDescriptor<XtreamServer>())) ?? []
        let categories = (try? modelContext.fetch(FetchDescriptor<LiveCategory>())) ?? []
        let channels = (try? modelContext.fetch(FetchDescriptor<LiveChannel>())) ?? []
        let overrides = (try? modelContext.fetch(FetchDescriptor<ChannelOverride>())) ?? []

        let serversByID = Dictionary(uniqueKeysWithValues: servers.map { ($0.id, $0.toSummary()) })
        let enabledCategoryKeys = Set(
            categories.filter(\.isEnabled).map { "\($0.serverID.uuidString):\($0.categoryID)" }
        )
        let radioCategoryKeys = Set(
            categories.filter(\.isRadioDetected).map { "\($0.serverID.uuidString):\($0.categoryID)" }
        )
        let serversWithCategoryList = Set(categories.map(\.serverID))
        let overridesByID = Dictionary(uniqueKeysWithValues: overrides.map { ($0.id, $0) })

        let snapshots: [LiveChannelSnapshot] = channels.compactMap { channel in
            if let override = overridesByID[channel.id], override.isHidden {
                return nil
            }
            if serversWithCategoryList.contains(channel.serverID) {
                let categoryKey = "\(channel.serverID.uuidString):\(channel.categoryID)"
                let categoryEnabled = enabledCategoryKeys.contains(categoryKey)
                let radioEligible = includeRadioCategories && (channel.isRadio || radioCategoryKeys.contains(categoryKey))
                guard categoryEnabled || radioEligible else {
                    return nil
                }
            }
            return channel.toSnapshot(override: overridesByID[channel.id])
        }

        return (snapshots, serversByID)
    }

    private func fetchServer(id: UUID, modelContext: ModelContext) -> XtreamServer? {
        var descriptor = FetchDescriptor<XtreamServer>(
            predicate: #Predicate { $0.id == id }
        )
        descriptor.fetchLimit = 1
        return try? modelContext.fetch(descriptor).first
    }
}
