import Foundation

struct SyncedServerPayload: Codable, Equatable, Sendable, Identifiable {
    let id: UUID
    let name: String
    let baseURL: String
    let username: String
    let password: String
    let sourceKindRaw: String
    let colorTokenRaw: String
    let userAgent: String
    let preferredFormatRaw: String
    let customEPGURL: String
    let epgOffsetMinutes: Int
    let createdAt: Date
    let updatedAt: Date
    let isDeleted: Bool

    init(
        id: UUID,
        name: String,
        baseURL: String,
        username: String,
        password: String,
        sourceKindRaw: String = ServerSourceKind.xtream.rawValue,
        colorTokenRaw: String,
        userAgent: String,
        preferredFormatRaw: String,
        customEPGURL: String,
        epgOffsetMinutes: Int,
        createdAt: Date,
        updatedAt: Date,
        isDeleted: Bool
    ) {
        self.id = id
        self.name = name
        self.baseURL = baseURL
        self.username = username
        self.password = password
        self.sourceKindRaw = sourceKindRaw
        self.colorTokenRaw = colorTokenRaw
        self.userAgent = userAgent
        self.preferredFormatRaw = preferredFormatRaw
        self.customEPGURL = customEPGURL
        self.epgOffsetMinutes = epgOffsetMinutes
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.isDeleted = isDeleted
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        baseURL = try container.decode(String.self, forKey: .baseURL)
        username = try container.decode(String.self, forKey: .username)
        password = try container.decode(String.self, forKey: .password)
        sourceKindRaw = try container.decodeIfPresent(String.self, forKey: .sourceKindRaw) ?? ServerSourceKind.xtream.rawValue
        colorTokenRaw = try container.decode(String.self, forKey: .colorTokenRaw)
        userAgent = try container.decode(String.self, forKey: .userAgent)
        preferredFormatRaw = try container.decode(String.self, forKey: .preferredFormatRaw)
        customEPGURL = try container.decode(String.self, forKey: .customEPGURL)
        epgOffsetMinutes = try container.decode(Int.self, forKey: .epgOffsetMinutes)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        updatedAt = try container.decode(Date.self, forKey: .updatedAt)
        isDeleted = try container.decode(Bool.self, forKey: .isDeleted)
    }
}

struct SyncedCategoriesPayload: Codable, Equatable, Sendable {
    let serverID: UUID
    let enabledCategoryIDs: [String]
    let updatedAt: Date
}

struct SyncedFavoritesPayload: Codable, Equatable, Sendable {
    let serverID: UUID
    let favoriteStreamIDs: [Int]
    let updatedAt: Date
}

struct SyncedRecentChannelItem: Codable, Equatable, Sendable {
    let streamID: Int
    let lastWatchedAt: Date
}

struct SyncedRemovedRecentItem: Codable, Equatable, Sendable {
    let streamID: Int
    let removedAt: Date
}

struct SyncedRecentChannelsPayload: Codable, Equatable, Sendable {
    let serverID: UUID
    let entries: [SyncedRecentChannelItem]
    let removals: [SyncedRemovedRecentItem]
    let updatedAt: Date
}

struct SyncedChannelOverridePayload: Codable, Equatable, Sendable, Identifiable {
    let id: String
    let serverID: UUID
    let streamID: Int
    let mappedNetworkID: String?
    let mappedRegionRaw: String?
    let isHidden: Bool
    let updatedAt: Date
}

struct SyncedPreferencesPayload: Codable, Equatable, Sendable {
    let preferredRegions: [String]
    let watchableOnly: Bool
    let autoPlayTopChannel: Bool
    let hardwareDeinterlace: Bool
    let updatedAt: Date
}

struct CloudSyncSnapshot: Equatable, Sendable {
    var servers: [SyncedServerPayload] = []
    var categoriesByServerID: [UUID: SyncedCategoriesPayload] = [:]
    var favoritesByServerID: [UUID: SyncedFavoritesPayload] = [:]
    var recentChannelsByServerID: [UUID: SyncedRecentChannelsPayload] = [:]
    var overridesByID: [String: SyncedChannelOverridePayload] = [:]
    var preferences: SyncedPreferencesPayload?
}

enum CloudSyncStatus: Equatable, Sendable {
    case idle
    case syncing
    case synced(Date)
    case unavailable(String)
    case error(String)

    var label: String {
        switch self {
        case .idle: "Ready"
        case .syncing: "Syncing…"
        case .synced: "Synced"
        case .unavailable(let reason): reason
        case .error(let message): message
        }
    }
}
