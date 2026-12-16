import Foundation

struct HomeSports {
    typealias Count = (sport: String, count: Int)

    private static let core = ["Football", "Basketball", "Hockey", "American Football", "Cricket", "Rugby"]
    private static let seasonal = ["Tennis", "Formula 1", "Winter sports"]
    private static let recognized = Set(core + seasonal + [
        "Baseball", "Boxing", "Combat sports", "Curling", "Cycling", "Darts", "Golf",
        "Handball", "Horse Racing", "Motorsport", "Snooker", "Watersports"
    ])

    private var counts: [String: Int] = [:]
    private var featured: Set<String> = []

    mutating func include(_ event: SportsEvent) {
        guard let sport = event.sportType, Self.recognized.contains(sport) else { return }
        counts[sport, default: 0] += 1
        if event.isEditorsPick { featured.insert(sport) }
    }

    private var primary: [String] {
        Self.core + Self.seasonal.filter { featured.contains($0) }
    }

    var tabs: [Count] { entries(for: primary) }
    var more: [Count] { entries(for: Set(counts.keys).subtracting(primary).sorted()) }

    private func entries(for sports: [String]) -> [Count] {
        sports.compactMap { sport in counts[sport].map { (sport, $0) } }
    }
}
