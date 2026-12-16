#if os(iOS)
import CarPlay
import Foundation
import UIKit

@MainActor
final class CarPlayCoordinator {
    private let dependencies: AppDependencies
    private weak var interfaceController: CPInterfaceController?

    private var liveListTemplate: CPListTemplate?
    private var upcomingListTemplate: CPListTemplate?
    private var sportsRadioTemplate: CPListTemplate?
    private var stationsListTemplate: CPListTemplate?
    private var refreshTask: Task<Void, Never>?

    private static let kickoffFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        return formatter
    }()

    init(dependencies: AppDependencies = .shared) {
        self.dependencies = dependencies
    }

    func connect(interfaceController: CPInterfaceController) {
        self.interfaceController = interfaceController

        let nowPlaying = CPNowPlayingTemplate.shared
        nowPlaying.isUpNextButtonEnabled = false
        nowPlaying.isAlbumArtistButtonEnabled = false

        let liveTemplate = CPListTemplate(title: "Live", sections: [])
        liveTemplate.tabTitle = "Live"
        liveTemplate.tabImage = UIImage(systemName: "dot.radiowaves.left.and.right")

        let upcomingTemplate = CPListTemplate(title: "Upcoming", sections: [])
        upcomingTemplate.tabTitle = "Upcoming"
        upcomingTemplate.tabImage = UIImage(systemName: "clock")

        let radioTemplate = CPListTemplate(title: SportsRadio.title, sections: [])
        radioTemplate.tabTitle = SportsRadio.title
        radioTemplate.tabImage = UIImage(systemName: "radio")
        sportsRadioTemplate = radioTemplate

        let stationsTemplate = CPListTemplate(title: "Stations", sections: [])
        stationsTemplate.tabTitle = "Stations"
        stationsTemplate.tabImage = UIImage(systemName: "list.bullet")

        self.liveListTemplate = liveTemplate
        self.upcomingListTemplate = upcomingTemplate
        self.stationsListTemplate = stationsTemplate

        dependencies.radioPlaybackController.onStateChanged = { [weak self] in
            self?.reloadTemplates()
        }

        reloadTemplates()

        let tabs = Array([liveTemplate, radioTemplate, upcomingTemplate, stationsTemplate].prefix(CPTabBarTemplate.maximumTabCount))
        let tabBarTemplate = CPTabBarTemplate(templates: tabs)
        interfaceController.setRootTemplate(tabBarTemplate, animated: true, completion: nil)

        refreshTask?.cancel()
        refreshTask = Task { [weak self] in
            await self?.refreshFromStore()
        }
    }

    func disconnect(interfaceController: CPInterfaceController) {
        if self.interfaceController === interfaceController {
            self.interfaceController = nil
        }
        refreshTask?.cancel()
        refreshTask = nil
        dependencies.radioPlaybackController.onStateChanged = nil
        liveListTemplate = nil
        upcomingListTemplate = nil
        sportsRadioTemplate = nil
        stationsListTemplate = nil
    }

    func refreshFromStore() async {
        let inputs = dependencies.serverStore.radioMatchingInputs(
            modelContext: dependencies.modelContainer.mainContext
        )
        await dependencies.radioGridStore.refreshFeed(
            forceRefresh: false,
            channels: inputs.channels,
            serversByID: inputs.serversByID,
            preferredLanguages: dependencies.appStore.preferredRadioLanguages
        )
        reloadTemplates()
    }

    func reloadTemplates() {
        let now = Date.now
        let languages = dependencies.appStore.preferredRadioLanguages
        let maxItems = max(1, Int(CPListTemplate.maximumItemCount))
        let radioStore = dependencies.radioGridStore
        let hasPlayableStations = !radioStore.playableStations(for: languages).isEmpty

        if let liveListTemplate {
            var liveSections: [CPListSection] = []

            let multiplexes = radioStore.activeMultiplexes(at: now, languages: languages, playableOnly: true)
            if !multiplexes.isEmpty {
                let items = multiplexes.map { show -> CPListItem in
                    let matched = radioStore.matchedStations(for: show.stationID)
                    let item = CPListItem(
                        text: show.showName,
                        detailText: "\(show.shortName) · \(show.language.shortLabel) · \(show.summaryTitle)"
                    )
                    item.isPlaying = isStationActive(stationID: show.stationID)
                    item.handler = { [weak self] _, completion in
                        if let best = matched.first {
                            self?.startPlayback(
                                station: best,
                                contextTitle: "\(show.showName): \(show.summaryTitle)",
                                competition: show.competitions.first,
                                queue: matched
                            )
                        }
                        completion()
                    }
                    return item
                }
                liveSections.append(CPListSection(items: items, header: "Live Multiplexes", sectionIndexTitle: nil))
            }

            let liveEvents = radioStore.liveEvents(at: now, languages: languages, playableOnly: true)
            if !liveEvents.isEmpty {
                let items = liveEvents.map { event -> CPListItem in
                    let matched = radioStore.matchedStations(for: event, languages: languages)
                    let countLabel = matched.count == 1 ? "1 station" : "\(matched.count) stations"
                    let item = CPListItem(
                        text: event.title,
                        detailText: "\(event.competition) · \(countLabel)"
                    )
                    item.accessoryType = matched.count > 1 ? .disclosureIndicator : .none
                    item.isPlaying = matched.contains { isMatchedChannelActive($0) }
                    item.handler = { [weak self] _, completion in
                        self?.handleEventSelection(event, matchedStations: matched)
                        completion()
                    }
                    return item
                }
                liveSections.append(CPListSection(items: items, header: "Live Matches", sectionIndexTitle: nil))
            }

            if hasPlayableStations {
                liveListTemplate.emptyViewTitleVariants = ["No Live Soccer Radio"]
                liveListTemplate.emptyViewSubtitleVariants = ["Check Upcoming or Stations for live multiplex feeds."]
            } else {
                liveListTemplate.emptyViewTitleVariants = ["No Radio Playlists Matched"]
                liveListTemplate.emptyViewSubtitleVariants = ["Add a radio or public TV playlist in What's On Live on iPhone."]
            }
            liveListTemplate.updateSections(Self.cappedSections(liveSections, maxItems: maxItems))
        }

        if let upcomingListTemplate {
            let upcoming = radioStore.upcomingEvents(at: now, languages: languages, withinHours: 24, playableOnly: true)
            let upcomingSections: [CPListSection]
            if upcoming.isEmpty {
                upcomingSections = []
            } else {
                let items = upcoming.map { event -> CPListItem in
                    let matched = radioStore.matchedStations(for: event, languages: languages)
                    let timeLabel = Self.kickoffFormatter.string(from: event.startAt)
                    let countLabel = matched.count == 1 ? "1 station" : "\(matched.count) stations"
                    let item = CPListItem(
                        text: event.title,
                        detailText: "\(timeLabel) · \(event.competition) · \(countLabel)"
                    )
                    item.accessoryType = .disclosureIndicator
                    item.handler = { [weak self] _, completion in
                        self?.handleEventSelection(event, matchedStations: matched, forcePicker: matched.count > 1)
                        completion()
                    }
                    return item
                }
                upcomingSections = [CPListSection(items: items)]
            }

            if hasPlayableStations {
                upcomingListTemplate.emptyViewTitleVariants = ["No Upcoming Soccer Radio"]
                upcomingListTemplate.emptyViewSubtitleVariants = ["No scheduled soccer multiplex broadcasts in the next 24 hours."]
            } else {
                upcomingListTemplate.emptyViewTitleVariants = ["No Radio Playlists Matched"]
                upcomingListTemplate.emptyViewSubtitleVariants = ["Add a radio or public TV playlist in What's On Live on iPhone."]
            }
            upcomingListTemplate.updateSections(Self.cappedSections(upcomingSections, maxItems: maxItems))
        }

        if let sportsRadioTemplate {
            let queue = Array(SportsRadio.stations.prefix(maxItems))
            let items = queue.map { match in
                let item = CPListItem(
                    text: match.station.name,
                    detailText: "\(match.station.language.displayName) · \(match.station.country)"
                )
                item.isPlaying = isMatchedChannelActive(match)
                item.handler = { [weak self] _, completion in
                    self?.startPlayback(
                        station: match, contextTitle: SportsRadio.title, competition: nil, queue: queue
                    )
                    completion()
                }
                return item
            }
            sportsRadioTemplate.updateSections([CPListSection(items: items)])
        }

        if let stationsListTemplate {
            let playable = radioStore.playableStations(for: languages)
            var sections: [CPListSection] = []
            for language in languages {
                let langMatches = playable.filter { $0.station.language == language }
                guard !langMatches.isEmpty else { continue }
                let items = langMatches.map { match -> CPListItem in
                    let item = CPListItem(
                        text: match.station.name,
                        detailText: "\(match.station.showName) · \(match.station.mediaKind.badgeLabel) · \(match.channel.name)"
                    )
                    item.isPlaying = isMatchedChannelActive(match)
                    item.handler = { [weak self] _, completion in
                        self?.startPlayback(
                            station: match,
                            contextTitle: match.station.showName,
                            competition: "Live Soccer Radio",
                            queue: playable
                        )
                        completion()
                    }
                    return item
                }
                sections.append(CPListSection(items: items, header: language.displayName, sectionIndexTitle: nil))
            }

            stationsListTemplate.emptyViewTitleVariants = ["No Matched Radio Stations"]
            stationsListTemplate.emptyViewSubtitleVariants = ["Connect an M3U or Xtream playlist containing soccer radio multiplex stations."]
            stationsListTemplate.updateSections(Self.cappedSections(sections, maxItems: maxItems))
        }
    }

    private func handleEventSelection(
        _ event: SoccerRadioEvent,
        matchedStations: [MatchedRadioStation],
        forcePicker: Bool = false
    ) {
        guard !matchedStations.isEmpty else { return }
        if matchedStations.count == 1 && !forcePicker {
            startPlayback(
                station: matchedStations[0],
                contextTitle: event.title,
                competition: event.competition,
                queue: matchedStations
            )
            return
        }

        let maxItems = max(1, Int(CPListTemplate.maximumItemCount))
        let items = matchedStations.prefix(maxItems).map { match -> CPListItem in
            let item = CPListItem(
                text: "\(match.station.name) · \(match.station.language.shortLabel)",
                detailText: "\(match.station.showName) · \(match.channel.name)"
            )
            item.isPlaying = isMatchedChannelActive(match)
            item.handler = { [weak self] _, completion in
                self?.startPlayback(
                    station: match,
                    contextTitle: event.title,
                    competition: event.competition,
                    queue: matchedStations
                )
                completion()
            }
            return item
        }
        let pickerTemplate = CPListTemplate(
            title: event.title,
            sections: [CPListSection(items: Array(items))]
        )
        interfaceController?.pushTemplate(pickerTemplate, animated: true, completion: nil)
    }

    private func startPlayback(
        station: MatchedRadioStation,
        contextTitle: String?,
        competition: String?,
        queue: [MatchedRadioStation]
    ) {
        dependencies.radioPlaybackController.play(
            station: station,
            contextTitle: contextTitle,
            competition: competition,
            queue: queue
        )
        pushNowPlayingIfNeeded()
    }

    private func pushNowPlayingIfNeeded() {
        guard let interfaceController else { return }
        if interfaceController.topTemplate !== CPNowPlayingTemplate.shared {
            interfaceController.pushTemplate(CPNowPlayingTemplate.shared, animated: true, completion: nil)
        }
    }

    private func isStationActive(stationID: String) -> Bool {
        let controller = dependencies.radioPlaybackController
        return controller.activeStation?.station.id == stationID && controller.playbackState.isActiveSession
    }

    private func isMatchedChannelActive(_ match: MatchedRadioStation) -> Bool {
        let controller = dependencies.radioPlaybackController
        return controller.activeStation?.id == match.id && controller.playbackState.isActiveSession
    }

    private static func cappedSections(_ sections: [CPListSection], maxItems: Int) -> [CPListSection] {
        var remaining = maxItems
        var capped: [CPListSection] = []
        for section in sections {
            guard remaining > 0 else { break }
            let slice = Array(section.items.prefix(remaining))
            guard !slice.isEmpty else { continue }
            capped.append(CPListSection(items: slice, header: section.header, sectionIndexTitle: section.sectionIndexTitle))
            remaining -= slice.count
        }
        return capped
    }
}
#endif
