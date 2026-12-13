import Foundation
import os
import SwiftData
import Testing
@testable import WhatsOnLive

private final class AutoRefreshMockURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var handler: (@Sendable (URLRequest) throws -> (HTTPURLResponse, Data))?

    override class func canInit(with request: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }

        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

@Suite("AutoRefresh", .serialized)
@MainActor
struct AutoRefreshTests {
    private func makeSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [AutoRefreshMockURLProtocol.self]
        return URLSession(configuration: config)
    }

    private func makeInMemoryContainer() throws -> ModelContainer {
        let schema = Schema([
            XtreamServer.self,
            LiveCategory.self,
            LiveChannel.self,
            EPGProgram.self,
            ChannelOverride.self
        ])
        let configuration = ModelConfiguration(
            schema: schema,
            isStoredInMemoryOnly: true,
            cloudKitDatabase: .none
        )
        return try ModelContainer(for: schema, configurations: [configuration])
    }

    private func makeServerStore() -> ServerStore {
        let session = makeSession()
        return ServerStore(
            xtreamClient: XtreamClient(session: session),
            m3uClient: M3UClient(session: session),
            xmltvParser: XMLTVParser()
        )
    }

    private func xmltvPayload(channelID: String, title: String, referenceDate: Date) -> Data {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .gmt
        formatter.dateFormat = "yyyyMMddHHmmss Z"

        let start = formatter.string(from: referenceDate.addingTimeInterval(300))
        let stop = formatter.string(from: referenceDate.addingTimeInterval(3900))
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <tv>
          <programme start="\(start)" stop="\(stop)" channel="\(channelID)">
            <title>\(title)</title>
          </programme>
        </tv>
        """
        return Data(xml.utf8)
    }

    private func xtreamAuthData() -> Data {
        let json = """
        {
          "user_info": {
            "username": "user1",
            "status": "Active",
            "auth": 1,
            "active_cons": 0,
            "max_connections": 2,
            "allowed_output_formats": ["ts", "m3u8"]
          },
          "server_info": {
            "timezone": "UTC"
          }
        }
        """
        return Data(json.utf8)
    }

    private func xtreamCategoriesData() -> Data {
        let json = """
        [
          { "category_id": "42", "category_name": "UK Sports" }
        ]
        """
        return Data(json.utf8)
    }

    private func xtreamStreamsData(channelName: String) -> Data {
        let json = """
        [
          {
            "stream_id": 1001,
            "name": "\(channelName)",
            "epg_channel_id": "SkySportsPL.uk",
            "category_id": "42"
          }
        ]
        """
        return Data(json.utf8)
    }

    // MARK: - AutoRefreshPolicy

    @Test("Enforces 12-hour boundary for catalog refreshes")
    func catalogPolicyTwelveHourBoundary() {
        let policy = AutoRefreshPolicy()
        let now = Date(timeIntervalSince1970: 1_800_000_000)

        #expect(policy.shouldRefreshCatalog(lastSyncedAt: nil, lastAttemptAt: nil, now: now))
        #expect(!policy.shouldRefreshCatalog(
            lastSyncedAt: now.addingTimeInterval(-(12 * 3600 - 1)),
            lastAttemptAt: nil,
            now: now
        ))
        #expect(!policy.shouldRefreshCatalog(
            lastSyncedAt: now.addingTimeInterval(-12 * 3600),
            lastAttemptAt: nil,
            now: now
        ))
        #expect(policy.shouldRefreshCatalog(
            lastSyncedAt: now.addingTimeInterval(-(12 * 3600 + 1)),
            lastAttemptAt: nil,
            now: now
        ))
    }

    @Test("Enforces eligibility and 12-hour boundary for EPG refreshes")
    func epgPolicyEligibilityAndBoundary() {
        let policy = AutoRefreshPolicy()
        let now = Date(timeIntervalSince1970: 1_800_000_000)

        #expect(!policy.shouldRefreshEPG(
            hasSyncedCatalog: false,
            hasEPGSource: true,
            lastEPGSyncedAt: nil,
            lastAttemptAt: nil,
            now: now
        ))
        #expect(!policy.shouldRefreshEPG(
            hasSyncedCatalog: true,
            hasEPGSource: false,
            lastEPGSyncedAt: nil,
            lastAttemptAt: nil,
            now: now
        ))
        #expect(policy.shouldRefreshEPG(
            hasSyncedCatalog: true,
            hasEPGSource: true,
            lastEPGSyncedAt: nil,
            lastAttemptAt: nil,
            now: now
        ))
        #expect(!policy.shouldRefreshEPG(
            hasSyncedCatalog: true,
            hasEPGSource: true,
            lastEPGSyncedAt: now.addingTimeInterval(-(12 * 3600 - 1)),
            lastAttemptAt: nil,
            now: now
        ))
        #expect(!policy.shouldRefreshEPG(
            hasSyncedCatalog: true,
            hasEPGSource: true,
            lastEPGSyncedAt: now.addingTimeInterval(-12 * 3600),
            lastAttemptAt: nil,
            now: now
        ))
        #expect(policy.shouldRefreshEPG(
            hasSyncedCatalog: true,
            hasEPGSource: true,
            lastEPGSyncedAt: now.addingTimeInterval(-(12 * 3600 + 1)),
            lastAttemptAt: nil,
            now: now
        ))
    }

    @Test("Enforces 15-minute failure cooldown and ignores future failure timestamps")
    func failureCooldownAndClockBackwards() {
        let policy = AutoRefreshPolicy()
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let staleSync = now.addingTimeInterval(-13 * 3600)

        #expect(!policy.shouldRefreshCatalog(
            lastSyncedAt: staleSync,
            lastAttemptAt: now.addingTimeInterval(-(15 * 60 - 1)),
            now: now
        ))
        #expect(policy.shouldRefreshCatalog(
            lastSyncedAt: staleSync,
            lastAttemptAt: now.addingTimeInterval(-15 * 60),
            now: now
        ))
        #expect(policy.shouldRefreshCatalog(
            lastSyncedAt: staleSync,
            lastAttemptAt: now.addingTimeInterval(600),
            now: now
        ))

        #expect(!policy.shouldRefreshEPG(
            hasSyncedCatalog: true,
            hasEPGSource: true,
            lastEPGSyncedAt: staleSync,
            lastAttemptAt: now.addingTimeInterval(-(15 * 60 - 1)),
            now: now
        ))
        #expect(policy.shouldRefreshEPG(
            hasSyncedCatalog: true,
            hasEPGSource: true,
            lastEPGSyncedAt: staleSync,
            lastAttemptAt: now.addingTimeInterval(-15 * 60),
            now: now
        ))
        #expect(policy.shouldRefreshEPG(
            hasSyncedCatalog: true,
            hasEPGSource: true,
            lastEPGSyncedAt: staleSync,
            lastAttemptAt: now.addingTimeInterval(600),
            now: now
        ))
    }

    @Test("Enforces 12-hour threshold for sports feed refreshes")
    func sportsFeedPolicyThreshold() {
        let policy = AutoRefreshPolicy()
        let now = Date(timeIntervalSince1970: 1_800_000_000)

        #expect(policy.shouldRefreshSportsFeed(lastRefreshedAt: nil, now: now))
        #expect(!policy.shouldRefreshSportsFeed(lastRefreshedAt: now.addingTimeInterval(-(12 * 3600 - 1)), now: now))
        #expect(!policy.shouldRefreshSportsFeed(lastRefreshedAt: now.addingTimeInterval(-12 * 3600), now: now))
        #expect(policy.shouldRefreshSportsFeed(lastRefreshedAt: now.addingTimeInterval(-(12 * 3600 + 1)), now: now))
    }

    // MARK: - ServerStore Auto-Refresh

    @Test("Skips fresh server without issuing HTTP requests")
    func skipsFreshServerWithZeroRequests() async throws {
        let container = try makeInMemoryContainer()
        let context = ModelContext(container)
        let now = Date.now

        let server = XtreamServer(
            name: "Fresh Xtream",
            baseURL: "http://panel.example.com:8080",
            username: "u",
            password: "p",
            lastSyncedAt: now.addingTimeInterval(-2 * 3600),
            lastEPGSyncedAt: now.addingTimeInterval(-2 * 3600)
        )
        context.insert(server)
        try context.save()

        let requestedURLs = OSAllocatedUnfairLock<[String]>(initialState: [])
        AutoRefreshMockURLProtocol.handler = { request in
            let url = try #require(request.url)
            requestedURLs.withLock { $0.append(url.absoluteString) }
            let response = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            return (response, Data())
        }
        defer { AutoRefreshMockURLProtocol.handler = nil }

        let store = makeServerStore()
        let summary = await store.refreshStaleDataIfNeeded(modelContext: context, now: now)

        #expect(summary == StaleRefreshSummary())
        #expect(requestedURLs.withLock { $0.isEmpty })
    }

    @Test("Refreshes stale Xtream server catalog before EPG and upserts existing channels in place")
    func refreshesStaleXtreamServerInOrderAndUpsertsInPlace() async throws {
        let container = try makeInMemoryContainer()
        let context = ModelContext(container)
        let now = Date.now
        let staleTime = now.addingTimeInterval(-13 * 3600)

        let server = XtreamServer(
            name: "Main Xtream",
            baseURL: "http://panel.example.com:8080",
            username: "user1",
            password: "secret",
            lastSyncedAt: staleTime,
            lastEPGSyncedAt: staleTime
        )
        context.insert(server)

        let existingCategory = LiveCategory(
            serverID: server.id,
            categoryID: "42",
            name: "UK Sports",
            isSportsDetected: true,
            isEnabled: true
        )
        context.insert(existingCategory)

        let existingChannel = LiveChannel(
            serverID: server.id,
            streamID: 1001,
            name: "UK| Sky Sports PL Old",
            normalizedName: "Sky Sports PL Old",
            canonicalNetworkID: nil,
            region: .uk,
            resolutionTier: .hd,
            fpsHint: nil,
            isRaw: false,
            isBackup: false,
            isEventChannel: false,
            categoryID: "42",
            categoryName: "UK Sports",
            epgChannelID: "SkySportsPL.uk",
            iconURL: "",
            isFavorite: true
        )
        context.insert(existingChannel)
        try context.save()

        let originalChannelInstanceID = ObjectIdentifier(existingChannel)
        let originalCategoryInstanceID = ObjectIdentifier(existingCategory)

        let requestedURLs = OSAllocatedUnfairLock<[String]>(initialState: [])
        let authData = xtreamAuthData()
        let categoriesData = xtreamCategoriesData()
        let streamsData = xtreamStreamsData(channelName: "UK| Sky Sports Premier League 4K")
        let epgData = xmltvPayload(channelID: "SkySportsPL.uk", title: "Live Premier League", referenceDate: now)

        AutoRefreshMockURLProtocol.handler = { request in
            let url = try #require(request.url)
            requestedURLs.withLock { $0.append(url.absoluteString) }
            let response = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))

            if url.path.hasSuffix("/xmltv.php") {
                return (response, epgData)
            }
            let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
            let action = components?.queryItems?.first(where: { $0.name == "action" })?.value
            switch action {
            case "get_live_categories":
                return (response, categoriesData)
            case "get_live_streams":
                return (response, streamsData)
            default:
                return (response, authData)
            }
        }
        defer { AutoRefreshMockURLProtocol.handler = nil }

        let store = makeServerStore()
        let summary = await store.refreshStaleDataIfNeeded(modelContext: context, now: now)

        #expect(summary.refreshedCatalogServerIDs == [server.id])
        #expect(summary.refreshedEPGServerIDs == [server.id])
        #expect(summary.failedCatalogServerIDs.isEmpty)
        #expect(summary.failedEPGServerIDs.isEmpty)

        let urls = requestedURLs.withLock { $0 }
        let xmltvIndex = try #require(urls.firstIndex(where: { $0.contains("xmltv.php") }))
        let catalogIndices = urls.indices.filter { urls[$0].contains("player_api.php") }
        #expect(catalogIndices.count == 3)
        #expect(catalogIndices.allSatisfy { $0 < xmltvIndex })

        #expect((server.lastSyncedAt ?? .distantPast) > staleTime)
        #expect((server.lastEPGSyncedAt ?? .distantPast) > staleTime)
        #expect(store.catalogRevision == 1)
        #expect(store.epgRevision == 1)
        #expect(store.matchingRevision == 2)

        let fetchedChannels = try context.fetch(FetchDescriptor<LiveChannel>())
        #expect(fetchedChannels.count == 1)
        let updatedChannel = try #require(fetchedChannels.first)
        #expect(ObjectIdentifier(updatedChannel) == originalChannelInstanceID)
        #expect(updatedChannel.isFavorite)
        #expect(updatedChannel.name == "UK| Sky Sports Premier League 4K")

        let fetchedCategories = try context.fetch(FetchDescriptor<LiveCategory>())
        #expect(fetchedCategories.count == 1)
        #expect(ObjectIdentifier(try #require(fetchedCategories.first)) == originalCategoryInstanceID)

        let storedPrograms = try context.fetch(FetchDescriptor<EPGProgram>())
        #expect(storedPrograms.count == 1)
        #expect(storedPrograms.first?.title == "Live Premier League")
    }

    @Test("Refreshes stale M3U playlist without custom EPG and skips EPG cleanly")
    func refreshesStaleM3UWithoutCustomEPGAndSkipsEPG() async throws {
        let container = try makeInMemoryContainer()
        let context = ModelContext(container)
        let now = Date.now
        let staleTime = now.addingTimeInterval(-13 * 3600)

        let server = XtreamServer(
            name: "M3U No EPG",
            baseURL: "http://playlist.example.com/list.m3u",
            username: "",
            password: "",
            sourceKind: .m3u,
            customEPGURL: "",
            lastSyncedAt: staleTime,
            lastEPGSyncedAt: nil
        )
        context.insert(server)
        try context.save()

        let m3uText = """
        #EXTM3U
        #EXTINF:-1 tvg-id="ESPN.us" group-title="US Sports",ESPN USA
        http://cdn.example.com/espn/live.m3u8
        """
        let m3uData = Data(m3uText.utf8)

        let requestedURLs = OSAllocatedUnfairLock<[String]>(initialState: [])
        AutoRefreshMockURLProtocol.handler = { request in
            let url = try #require(request.url)
            requestedURLs.withLock { $0.append(url.absoluteString) }
            let response = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            return (response, m3uData)
        }
        defer { AutoRefreshMockURLProtocol.handler = nil }

        let store = makeServerStore()
        let summary = await store.refreshStaleDataIfNeeded(modelContext: context, now: now)

        #expect(summary.refreshedCatalogServerIDs == [server.id])
        #expect(summary.refreshedEPGServerIDs.isEmpty)
        #expect(summary.failedCatalogServerIDs.isEmpty)
        #expect(summary.failedEPGServerIDs.isEmpty)
        #expect(requestedURLs.withLock { $0 } == ["http://playlist.example.com/list.m3u"])
        #expect(server.lastEPGSyncedAt == nil)
    }

    @Test("Refreshes stale M3U playlist and custom EPG when configured")
    func refreshesStaleM3UWithCustomEPG() async throws {
        let container = try makeInMemoryContainer()
        let context = ModelContext(container)
        let now = Date.now
        let staleTime = now.addingTimeInterval(-13 * 3600)

        let server = XtreamServer(
            name: "M3U With EPG",
            baseURL: "http://playlist.example.com/list.m3u",
            username: "",
            password: "",
            sourceKind: .m3u,
            customEPGURL: "http://epg.example.com/guide.xml",
            lastSyncedAt: staleTime,
            lastEPGSyncedAt: staleTime
        )
        context.insert(server)
        try context.save()

        let m3uData = Data("""
        #EXTM3U
        #EXTINF:-1 tvg-id="SkySportsPL.uk" group-title="UK Sports",UK: Sky Sports Premier League
        http://cdn.example.com/sky/live.m3u8
        """.utf8)
        let epgData = xmltvPayload(channelID: "SkySportsPL.uk", title: "Super Sunday", referenceDate: now)

        let requestedURLs = OSAllocatedUnfairLock<[String]>(initialState: [])
        AutoRefreshMockURLProtocol.handler = { request in
            let url = try #require(request.url)
            requestedURLs.withLock { $0.append(url.absoluteString) }
            let response = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            if url.host == "epg.example.com" {
                return (response, epgData)
            }
            return (response, m3uData)
        }
        defer { AutoRefreshMockURLProtocol.handler = nil }

        let store = makeServerStore()
        let summary = await store.refreshStaleDataIfNeeded(modelContext: context, now: now)

        #expect(summary.refreshedCatalogServerIDs == [server.id])
        #expect(summary.refreshedEPGServerIDs == [server.id])
        #expect(requestedURLs.withLock { $0 } == [
            "http://playlist.example.com/list.m3u",
            "http://epg.example.com/guide.xml"
        ])
        let programs = try context.fetch(FetchDescriptor<EPGProgram>())
        #expect(programs.count == 1)
        #expect(programs.first?.title == "Super Sunday")
    }

    @Test("Still refreshes stale EPG when catalog refresh fails and applies 15-minute cooldown")
    func catalogFailureStillRefreshesStaleEPGAndHonorsCooldown() async throws {
        let container = try makeInMemoryContainer()
        let context = ModelContext(container)
        let baseNow = Date.now
        let staleTime = baseNow.addingTimeInterval(-13 * 3600)

        let server = XtreamServer(
            name: "Flaky Catalog",
            baseURL: "http://panel.example.com:8080",
            username: "user1",
            password: "secret",
            lastSyncedAt: staleTime,
            lastEPGSyncedAt: staleTime
        )
        context.insert(server)
        context.insert(
            LiveCategory(
                serverID: server.id,
                categoryID: "42",
                name: "UK Sports",
                isSportsDetected: true,
                isEnabled: true
            )
        )
        context.insert(
            LiveChannel(
                serverID: server.id,
                streamID: 1001,
                name: "UK| Sky Sports PL",
                normalizedName: "Sky Sports PL",
                canonicalNetworkID: nil,
                region: .uk,
                resolutionTier: .hd,
                fpsHint: nil,
                isRaw: false,
                isBackup: false,
                isEventChannel: false,
                categoryID: "42",
                categoryName: "UK Sports",
                epgChannelID: "SkySportsPL.uk",
                iconURL: ""
            )
        )
        try context.save()

        let shouldFailCatalog = OSAllocatedUnfairLock<Bool>(initialState: true)
        let requestedURLs = OSAllocatedUnfairLock<[String]>(initialState: [])
        let authData = xtreamAuthData()
        let categoriesData = xtreamCategoriesData()
        let streamsData = xtreamStreamsData(channelName: "UK| Sky Sports PL")
        let epgData = xmltvPayload(channelID: "SkySportsPL.uk", title: "Evening Match", referenceDate: baseNow)

        AutoRefreshMockURLProtocol.handler = { request in
            let url = try #require(request.url)
            requestedURLs.withLock { $0.append(url.absoluteString) }
            if url.path.hasSuffix("/xmltv.php") {
                let response = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
                return (response, epgData)
            }
            if shouldFailCatalog.withLock({ $0 }) {
                let response = try #require(HTTPURLResponse(url: url, statusCode: 500, httpVersion: nil, headerFields: nil))
                return (response, Data())
            }
            let response = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
            let action = components?.queryItems?.first(where: { $0.name == "action" })?.value
            switch action {
            case "get_live_categories":
                return (response, categoriesData)
            case "get_live_streams":
                return (response, streamsData)
            default:
                return (response, authData)
            }
        }
        defer { AutoRefreshMockURLProtocol.handler = nil }

        let store = makeServerStore()
        let firstSummary = await store.refreshStaleDataIfNeeded(modelContext: context, now: baseNow)
        #expect(firstSummary.failedCatalogServerIDs == [server.id])
        #expect(firstSummary.refreshedEPGServerIDs == [server.id])

        // Catalog failure cooldown should suppress immediate retry even after endpoint recovers.
        shouldFailCatalog.withLock { $0 = false }
        requestedURLs.withLock { $0.removeAll() }

        let cooldownSummary = await store.refreshStaleDataIfNeeded(
            modelContext: context,
            now: baseNow.addingTimeInterval(5 * 60)
        )
        #expect(cooldownSummary == StaleRefreshSummary())
        #expect(requestedURLs.withLock { $0.isEmpty })

        // Once 15-minute cooldown passes, catalog refresh runs and succeeds (EPG stays fresh).
        let retrySummary = await store.refreshStaleDataIfNeeded(
            modelContext: context,
            now: baseNow.addingTimeInterval(16 * 60)
        )
        #expect(retrySummary.refreshedCatalogServerIDs == [server.id])
        #expect(retrySummary.refreshedEPGServerIDs.isEmpty)
        #expect(retrySummary.failedCatalogServerIDs.isEmpty)
        #expect(requestedURLs.withLock { $0.allSatisfy { $0.contains("player_api.php") } })
    }

    // MARK: - SportsGridStore Auto-Refresh

    @Test("Refreshes sports feed when stale and skips within 12-hour window")
    func refreshesSportsFeedOnStaleAndRespectsThreshold() async throws {
        let now = Date.now
        let iso = ISO8601DateFormatter()
        let startISO = iso.string(from: now.addingTimeInterval(-600))
        let endISO = iso.string(from: now.addingTimeInterval(3600))
        let generatedISO = iso.string(from: now)

        let aliasesData = Data(#"{"aliases":[]}"#.utf8)
        let picksData = Data("""
        {
          "generatedAt": "\(generatedISO)",
          "picks": [
            {
              "id": "match-1",
              "title": "Arsenal vs Liverpool",
              "sportType": "Football",
              "competition": "Premier League",
              "startAt": "\(startISO)",
              "endAt": "\(endISO)",
              "channels": []
            }
          ]
        }
        """.utf8)

        let requestCount = OSAllocatedUnfairLock<Int>(initialState: 0)
        AutoRefreshMockURLProtocol.handler = { request in
            let url = try #require(request.url)
            requestCount.withLock { $0 += 1 }
            let response = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            if url.lastPathComponent == "channel-aliases.json" {
                return (response, aliasesData)
            }
            return (response, picksData)
        }
        defer { AutoRefreshMockURLProtocol.handler = nil }

        let client = HeyWhatsOnClient(session: makeSession())
        let store = SportsGridStore(feedClient: client)

        let firstRefreshed = await store.refreshFeedIfStale(
            now: now,
            channels: [],
            serversByID: [:],
            preferredRegions: [.uk]
        )
        #expect(firstRefreshed)
        #expect(store.lastRefreshedAt != nil)
        #expect(store.events.count == 1)
        let countAfterFirst = requestCount.withLock { $0 }
        #expect(countAfterFirst > 0)

        let refreshedWithinWindow = await store.refreshFeedIfStale(
            now: now.addingTimeInterval(6 * 3600),
            channels: [],
            serversByID: [:],
            preferredRegions: [.uk]
        )
        #expect(!refreshedWithinWindow)
        #expect(requestCount.withLock { $0 } == countAfterFirst)

        let refreshedAfterStale = await store.refreshFeedIfStale(
            now: now.addingTimeInterval(12 * 3600 + 60),
            channels: [],
            serversByID: [:],
            preferredRegions: [.uk]
        )
        #expect(refreshedAfterStale)
        #expect(requestCount.withLock { $0 } > countAfterFirst)
    }

    @Test("Disk cache persists across HeyWhatsOnClient instances until expired or forced")
    func diskCachePersistsAcrossClientInstancesUntilExpiredOrForced() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("heywhatson-cache-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let now = Date.now
        let iso = ISO8601DateFormatter()
        let startISO = iso.string(from: now.addingTimeInterval(-300))
        let endISO = iso.string(from: now.addingTimeInterval(3600))
        let generatedISO = iso.string(from: now)

        let picksData = Data("""
        {
          "generatedAt": "\(generatedISO)",
          "picks": [
            {
              "id": "match-cache-1",
              "title": "Liverpool vs Arsenal",
              "sportType": "Football",
              "competition": "Premier League",
              "startAt": "\(startISO)",
              "endAt": "\(endISO)",
              "channels": []
            }
          ]
        }
        """.utf8)
        let radioData = Data("""
        {
          "generatedAt": "\(generatedISO)",
          "stations": [],
          "activeMultiplexes": [],
          "events": []
        }
        """.utf8)

        let feedURL = try #require(URL(string: "https://heywhatson.test/editors-picks.json"))
        let radioURL = try #require(URL(string: "https://heywhatson.test/live-soccer-radio.json"))
        let requestCount = OSAllocatedUnfairLock<Int>(initialState: 0)
        AutoRefreshMockURLProtocol.handler = { request in
            let url = try #require(request.url)
            requestCount.withLock { $0 += 1 }
            let response = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            return (response, url.lastPathComponent == "live-soccer-radio.json" ? radioData : picksData)
        }
        defer { AutoRefreshMockURLProtocol.handler = nil }

        let client1 = HeyWhatsOnClient(
            session: makeSession(),
            feedURL: feedURL,
            liveSoccerRadioURL: radioURL,
            cacheTTL: 12 * 3600,
            cacheDirectory: tempDir
        )
        let picks1 = try await client1.fetchSportsFeed()
        let radio1 = try #require(await client1.fetchLiveSoccerRadioFeed())
        #expect(picks1.events.count == 1)
        #expect(radio1.generatedAt != nil)
        #expect(requestCount.withLock { $0 } == 2)

        // Fresh client simulates relaunching the app within 12 hours: zero HTTP calls.
        let client2 = HeyWhatsOnClient(
            session: makeSession(),
            feedURL: feedURL,
            liveSoccerRadioURL: radioURL,
            cacheTTL: 12 * 3600,
            cacheDirectory: tempDir
        )
        let picks2 = try await client2.fetchSportsFeed()
        let radio2 = try #require(await client2.fetchLiveSoccerRadioFeed())
        #expect(picks2.events.count == 1)
        #expect(abs(picks2.fetchedAt.timeIntervalSince(picks1.fetchedAt)) < 0.01)
        #expect(abs(radio2.fetchedAt.timeIntervalSince(radio1.fetchedAt)) < 0.01)
        #expect(requestCount.withLock { $0 } == 2)

        // forceRefresh bypasses both memory and disk caches.
        _ = try await client2.fetchSportsFeed(forceRefresh: true)
        _ = await client2.fetchLiveSoccerRadioFeed(forceRefresh: true)
        #expect(requestCount.withLock { $0 } == 4)

        // Expired disk cache (cacheTTL == 0) triggers fresh HTTP calls.
        let expiredClient = HeyWhatsOnClient(
            session: makeSession(),
            feedURL: feedURL,
            liveSoccerRadioURL: radioURL,
            cacheTTL: 0,
            cacheDirectory: tempDir
        )
        _ = try await expiredClient.fetchSportsFeed()
        _ = await expiredClient.fetchLiveSoccerRadioFeed()
        #expect(requestCount.withLock { $0 } == 6)
    }

    @Test("BackgroundRefreshManager builds once-daily BGAppRefreshTaskRequest")
    func backgroundRefreshManagerDailyScheduleContract() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let request = BackgroundRefreshManager.makeDailyRefreshRequest(now: now)

        #expect(request.identifier == BackgroundRefreshManager.homeRefreshTaskIdentifier)
        #expect(request.identifier == "com.musaraj.WhatsOnLive.home-refresh")
        #expect(BackgroundRefreshManager.dailyRefreshInterval == 24 * 3600)
        #expect(request.earliestBeginDate == now.addingTimeInterval(24 * 3600))
    }
}
