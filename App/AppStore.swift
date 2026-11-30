import Foundation
import Observation

@Observable
@MainActor
final class AppStore {
    private static let preferredRegionsKey = "whatsonlive.preferredRegions"
    private static let watchableOnlyKey = "whatsonlive.watchableOnly"
    private static let preferredEngineKey = "whatsonlive.preferredEngine"
    private static let autoPlayTopChannelKey = "whatsonlive.autoPlayTopChannel"
    private static let hardwareDeinterlaceKey = "whatsonlive.hardwareDeinterlace"
    private static let backgroundPiPEnabledKey = "whatsonlive.backgroundPiPEnabled"

    var selectedTab: AppTab = .live
    var selectedHomeFilter: HomeFeedFilter = .editorsPicks

    @ObservationIgnored
    var onPreferencesChanged: (() -> Void)?

    /// Adult categories are always filtered in App Store builds.
    var showAdultContent: Bool { false }

    var preferredRegions: [BroadcastRegion] {
        didSet {
            UserDefaults.standard.set(preferredRegions.map(\.rawValue), forKey: Self.preferredRegionsKey)
            onPreferencesChanged?()
        }
    }

    var watchableOnly: Bool {
        didSet {
            UserDefaults.standard.set(watchableOnly, forKey: Self.watchableOnlyKey)
            onPreferencesChanged?()
        }
    }

    var preferredEngine: PlaybackEngineType {
        didSet {
            UserDefaults.standard.set(preferredEngine.rawValue, forKey: Self.preferredEngineKey)
        }
    }

    var autoPlayTopChannel: Bool {
        didSet {
            UserDefaults.standard.set(autoPlayTopChannel, forKey: Self.autoPlayTopChannelKey)
            onPreferencesChanged?()
        }
    }

    var hardwareDeinterlace: Bool {
        didSet {
            UserDefaults.standard.set(hardwareDeinterlace, forKey: Self.hardwareDeinterlaceKey)
            onPreferencesChanged?()
        }
    }

    var backgroundPiPEnabled: Bool {
        didSet {
            UserDefaults.standard.set(backgroundPiPEnabled, forKey: Self.backgroundPiPEnabledKey)
        }
    }

    init() {
        if let saved = UserDefaults.standard.stringArray(forKey: Self.preferredRegionsKey) {
            let decoded = saved.compactMap { BroadcastRegion(rawValue: $0) }
            self.preferredRegions = decoded.isEmpty ? BroadcastRegion.priorityRegions : decoded
        } else {
            self.preferredRegions = BroadcastRegion.priorityRegions
        }
        self.watchableOnly = UserDefaults.standard.bool(forKey: Self.watchableOnlyKey)

        if let engineRaw = UserDefaults.standard.string(forKey: Self.preferredEngineKey),
           let engine = PlaybackEngineType(rawValue: engineRaw) {
            self.preferredEngine = engine
        } else {
            #if os(tvOS)
            self.preferredEngine = .vlc
            #else
            self.preferredEngine = .avPlayer
            #endif
        }

        if UserDefaults.standard.object(forKey: Self.autoPlayTopChannelKey) != nil {
            self.autoPlayTopChannel = UserDefaults.standard.bool(forKey: Self.autoPlayTopChannelKey)
        } else {
            self.autoPlayTopChannel = true
        }

        if UserDefaults.standard.object(forKey: Self.hardwareDeinterlaceKey) != nil {
            self.hardwareDeinterlace = UserDefaults.standard.bool(forKey: Self.hardwareDeinterlaceKey)
        } else {
            self.hardwareDeinterlace = true
        }

        if UserDefaults.standard.object(forKey: Self.backgroundPiPEnabledKey) != nil {
            self.backgroundPiPEnabled = UserDefaults.standard.bool(forKey: Self.backgroundPiPEnabledKey)
        } else {
            self.backgroundPiPEnabled = true
        }
    }

    func toggleRegion(_ region: BroadcastRegion) {
        if let index = preferredRegions.firstIndex(of: region) {
            guard preferredRegions.count > 1 else { return }
            preferredRegions.remove(at: index)
        } else {
            preferredRegions.append(region)
        }
    }

    func moveRegions(from source: IndexSet, to destination: Int) {
        var updated = preferredRegions
        let items = source.map { updated[$0] }
        for index in source.sorted(by: >) {
            updated.remove(at: index)
        }
        let targetIndex = min(destination, updated.count)
        updated.insert(contentsOf: items, at: targetIndex)
        preferredRegions = updated
    }

    func resetRegionsToDefault() {
        preferredRegions = BroadcastRegion.priorityRegions
    }
}
