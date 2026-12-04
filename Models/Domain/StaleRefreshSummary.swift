import Foundation

/// Outcome of a stale-data auto-refresh pass across configured servers.
struct StaleRefreshSummary: Sendable, Equatable {
    var refreshedCatalogServerIDs: [UUID] = []
    var refreshedEPGServerIDs: [UUID] = []
    var failedCatalogServerIDs: [UUID] = []
    var failedEPGServerIDs: [UUID] = []
}
