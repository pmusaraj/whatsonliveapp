import Foundation

enum SettingsRoute: Hashable {
    case preferredRegions
    case radioLanguages
    case serverDetail(UUID)
    case categories(UUID)
    case diagnostics
}
