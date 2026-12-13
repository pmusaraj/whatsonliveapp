import Foundation

/// Staleness thresholds and retry cooldowns governing automatic background/foreground refreshes.
struct AutoRefreshPolicy: Sendable, Equatable {
    static let defaultCatalogMaxAge: TimeInterval = 12 * 3600
    static let defaultEPGMaxAge: TimeInterval = 12 * 3600
    static let defaultSportsFeedMaxAge: TimeInterval = 12 * 3600
    static let defaultFailureRetryCooldown: TimeInterval = 15 * 60

    let catalogMaxAge: TimeInterval
    let epgMaxAge: TimeInterval
    let sportsFeedMaxAge: TimeInterval
    let failureRetryCooldown: TimeInterval

    init(
        catalogMaxAge: TimeInterval = AutoRefreshPolicy.defaultCatalogMaxAge,
        epgMaxAge: TimeInterval = AutoRefreshPolicy.defaultEPGMaxAge,
        sportsFeedMaxAge: TimeInterval = AutoRefreshPolicy.defaultSportsFeedMaxAge,
        failureRetryCooldown: TimeInterval = AutoRefreshPolicy.defaultFailureRetryCooldown
    ) {
        self.catalogMaxAge = catalogMaxAge
        self.epgMaxAge = epgMaxAge
        self.sportsFeedMaxAge = sportsFeedMaxAge
        self.failureRetryCooldown = failureRetryCooldown
    }

    func shouldRefreshCatalog(lastSyncedAt: Date?, lastAttemptAt: Date?, now: Date) -> Bool {
        guard !isWithinFailureCooldown(lastAttemptAt: lastAttemptAt, now: now) else {
            return false
        }
        guard let lastSyncedAt else {
            return true
        }
        return now.timeIntervalSince(lastSyncedAt) > catalogMaxAge
    }

    func shouldRefreshEPG(
        hasSyncedCatalog: Bool,
        hasEPGSource: Bool,
        lastEPGSyncedAt: Date?,
        lastAttemptAt: Date?,
        now: Date
    ) -> Bool {
        guard hasSyncedCatalog, hasEPGSource else {
            return false
        }
        guard !isWithinFailureCooldown(lastAttemptAt: lastAttemptAt, now: now) else {
            return false
        }
        guard let lastEPGSyncedAt else {
            return true
        }
        return now.timeIntervalSince(lastEPGSyncedAt) > epgMaxAge
    }

    func shouldRefreshSportsFeed(lastRefreshedAt: Date?, now: Date) -> Bool {
        guard let lastRefreshedAt else {
            return true
        }
        return now.timeIntervalSince(lastRefreshedAt) > sportsFeedMaxAge
    }

    private func isWithinFailureCooldown(lastAttemptAt: Date?, now: Date) -> Bool {
        guard let lastAttemptAt else {
            return false
        }
        let elapsed = now.timeIntervalSince(lastAttemptAt)
        return elapsed >= 0 && elapsed < failureRetryCooldown
    }
}
