import Foundation
import SwiftData

@Model
final class XtreamServer {
    @Attribute(.unique) var id: UUID
    var name: String
    var baseURL: String
    var username: String
    var password: String
    var sourceKindRaw: String = ServerSourceKind.xtream.rawValue
    var colorTokenRaw: String
    var userAgent: String
    var preferredFormatRaw: String
    var customEPGURL: String
    var epgOffsetMinutes: Int
    var accountStatus: String
    var expirationDate: Date?
    var activeConnections: Int
    var maxConnections: Int
    var allowedFormatsCSV: String
    var serverTimezone: String
    var lastSyncedAt: Date?
    var lastEPGSyncedAt: Date?
    var createdAt: Date

    init(
        id: UUID = UUID(),
        name: String,
        baseURL: String,
        username: String,
        password: String,
        sourceKind: ServerSourceKind = .xtream,
        colorToken: ServerColorToken = .blue,
        userAgent: String = "",
        preferredFormat: StreamOutputFormat = .auto,
        customEPGURL: String = "",
        epgOffsetMinutes: Int = 0,
        accountStatus: String = "Unknown",
        expirationDate: Date? = nil,
        activeConnections: Int = 0,
        maxConnections: Int = 1,
        allowedFormatsCSV: String = "",
        serverTimezone: String = "",
        lastSyncedAt: Date? = nil,
        lastEPGSyncedAt: Date? = nil,
        createdAt: Date = .now
    ) {
        self.id = id
        self.name = name
        self.baseURL = baseURL
        self.username = username
        self.password = password
        self.sourceKindRaw = sourceKind.rawValue
        self.colorTokenRaw = colorToken.rawValue
        self.userAgent = userAgent
        self.preferredFormatRaw = preferredFormat.rawValue
        self.customEPGURL = customEPGURL
        self.epgOffsetMinutes = epgOffsetMinutes
        self.accountStatus = accountStatus
        self.expirationDate = expirationDate
        self.activeConnections = activeConnections
        self.maxConnections = maxConnections
        self.allowedFormatsCSV = allowedFormatsCSV
        self.serverTimezone = serverTimezone
        self.lastSyncedAt = lastSyncedAt
        self.lastEPGSyncedAt = lastEPGSyncedAt
        self.createdAt = createdAt
    }

    var sourceKind: ServerSourceKind {
        get { ServerSourceKind(rawValue: sourceKindRaw) ?? .xtream }
        set { sourceKindRaw = newValue.rawValue }
    }

    var colorToken: ServerColorToken {
        get { ServerColorToken(rawValue: colorTokenRaw) ?? .blue }
        set { colorTokenRaw = newValue.rawValue }
    }

    var preferredFormat: StreamOutputFormat {
        get { StreamOutputFormat(rawValue: preferredFormatRaw) ?? .auto }
        set { preferredFormatRaw = newValue.rawValue }
    }

    var hasEPGSource: Bool {
        sourceKind == .xtream || !customEPGURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func toSummary() -> ServerSummary {
        ServerSummary(
            id: id,
            name: name,
            colorToken: colorToken,
            preferredFormat: preferredFormat,
            baseURL: baseURL,
            username: username,
            password: password,
            userAgent: userAgent,
            sourceKind: sourceKind,
            customEPGURL: customEPGURL,
            epgOffsetMinutes: epgOffsetMinutes
        )
    }
}
