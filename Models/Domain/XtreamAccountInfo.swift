import Foundation

struct XtreamAccountInfo: Sendable, Equatable {
    let status: String
    let expirationDate: Date?
    let activeConnections: Int
    let maxConnections: Int
    let allowedFormats: [String]
    let serverTimezone: String
    let serverTimeNow: String

    var isActive: Bool {
        status.caseInsensitiveCompare("Active") == .orderedSame
    }
}
