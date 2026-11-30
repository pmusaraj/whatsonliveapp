import Foundation

struct SportsEvent: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let subtitle: String?
    let description: String?
    let sportType: String?
    let competition: String?
    let startAt: Date
    let endAt: Date
    let broadcasts: [EventBroadcast]
    let isPPV: Bool
    let isEditorsPick: Bool

    init(
        id: String,
        title: String,
        subtitle: String?,
        description: String?,
        sportType: String?,
        competition: String?,
        startAt: Date,
        endAt: Date,
        broadcasts: [EventBroadcast],
        isPPV: Bool = false,
        isEditorsPick: Bool = false
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.description = description
        self.sportType = sportType
        self.competition = competition
        self.startAt = startAt
        self.endAt = endAt
        self.broadcasts = broadcasts
        self.isPPV = isPPV
        self.isEditorsPick = isEditorsPick
    }

    var sportCategoryLabel: String {
        if let sportType, !sportType.isEmpty {
            return sportType
        }
        if let competition, !competition.isEmpty {
            return competition
        }
        return "Sports"
    }

    var competitionLabel: String {
        if let competition, !competition.isEmpty {
            return competition
        }
        if let sportType, !sportType.isEmpty {
            return sportType
        }
        return "Live Sport"
    }

    var displayTitle: String {
        guard let competition, !competition.isEmpty else {
            return title
        }

        let loweredTitle = title.lowercased()
        let loweredCompetition = competition.lowercased()

        let prefix = "\(loweredCompetition):"
        if loweredTitle.hasPrefix(prefix) {
            let trimmed = String(title.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                return trimmed
            }
        }

        for separator in [" — ", " - "] {
            let suffix = "\(separator)\(loweredCompetition)"
            if loweredTitle.hasSuffix(suffix) {
                let trimmed = String(title.dropLast(suffix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    return trimmed
                }
            }
        }

        return title
    }

    func isLive(at now: Date) -> Bool {
        startAt <= now && endAt > now
    }

    func isStartingSoon(at now: Date, withinHours hours: Double = 3) -> Bool {
        startAt > now && startAt <= now.addingTimeInterval(hours * 3600)
    }

    func isUpcoming(at now: Date) -> Bool {
        startAt > now
    }

    var targetRegionBroadcasts: [EventBroadcast] {
        broadcasts.filter { BroadcastRegion.priorityRegions.contains($0.region) }
    }
}
