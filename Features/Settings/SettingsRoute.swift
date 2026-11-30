import Foundation

enum SettingsRoute: Hashable {
    case preferredRegions
    case serverDetail(UUID)
    case categories(UUID)
    case diagnostics
}
