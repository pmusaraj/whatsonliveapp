import SwiftData
import SwiftUI

struct ScheduleView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(AppStore.self) private var appStore
    @Environment(ServerStore.self) private var serverStore
    @Environment(SportsGridStore.self) private var sportsGridStore

    @Query private var servers: [XtreamServer]

    @State private var searchText = ""
    @State private var selectedDay: Date?
    #if !os(tvOS)
    @State private var isSearchPresented = false
    #endif

    var body: some View {
        #if os(tvOS)
        NavigationStack {
            scheduleContent
                .navigationTitle("Schedule")
                .toolbar {
                    if !servers.isEmpty {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button {
                                appStore.watchableOnly.toggle()
                            } label: {
                                Label(
                                    "Watchable Only",
                                    systemImage: appStore.watchableOnly ? "checkmark.circle.fill" : "line.3.horizontal.decrease.circle"
                                )
                            }
                            .tint(appStore.watchableOnly ? Theme.statusGreen : Theme.textSecondary)
                            .accessibilityValue(appStore.watchableOnly ? "On" : "Off")
                        }
                    }

                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Refresh", systemImage: "arrow.clockwise") {
                            Task {
                                await reloadScheduleFeed()
                            }
                        }
                    }
                }
                .navigationDestination(for: SportsEvent.self) { event in
                    WatchEventView(initialEvent: event)
                }
        }
        #else
        scheduleContent
        #endif
    }

    private var scheduleContent: some View {
        TimelineView(.everyMinute) { context in
                let now = context.date
                let active = activeEvents(at: now)
                let days = availableDays(from: active)
                let effectiveSelectedDay = selectedDay.flatMap { candidate in
                    days.contains(candidate) ? candidate : nil
                }
                let grouped = groupedEvents(from: active, selectedDay: effectiveSelectedDay)

                VStack(spacing: 0) {
                    #if !os(tvOS)
                    EditorialScreenHeader(title: "Schedule") {
                        HStack(spacing: 8) {
                            EditorialHeaderIconButton(
                                title: "Search Schedule",
                                systemImage: "magnifyingglass",
                                isActive: isSearchPresented || !searchText.isEmpty,
                                action: toggleSearch
                            )

                            if !servers.isEmpty {
                                EditorialHeaderIconButton(
                                    title: "Watchable Only",
                                    systemImage: appStore.watchableOnly ? "checkmark.circle.fill" : "line.3.horizontal.decrease.circle",
                                    isActive: appStore.watchableOnly,
                                    activeTint: Theme.statusGreen,
                                    accessibilityValueText: appStore.watchableOnly ? "On" : "Off",
                                    action: { appStore.watchableOnly.toggle() }
                                )
                            }
                        }
                    } filterBar: {
                        if isSearchPresented || !searchText.isEmpty {
                            EditorialSearchBar(
                                text: $searchText,
                                prompt: "Filter schedule",
                                isPresented: $isSearchPresented
                            )
                        }

                        if !days.isEmpty {
                            ScrollView(.horizontal) {
                                HStack(spacing: 6) {
                                    SportFilterPill(
                                        title: "All Days",
                                        count: active.count,
                                        isSelected: effectiveSelectedDay == nil,
                                        action: { selectedDay = nil }
                                    )

                                    ForEach(days, id: \.self) { day in
                                        SportFilterPill(
                                            title: dayLabel(for: day, relativeTo: now),
                                            count: nil,
                                            isSelected: effectiveSelectedDay == day,
                                            action: {
                                                selectedDay = effectiveSelectedDay == day ? nil : day
                                            }
                                        )
                                    }
                                }
                                .padding(.horizontal, Theme.screenPadding)
                                .padding(.top, 2)
                                .padding(.bottom, 8)
                            }
                            .scrollIndicators(.hidden)
                        }
                    }
                    #else
                    if !days.isEmpty {
                        ScrollView(.horizontal) {
                            HStack(spacing: 8) {
                                SportFilterPill(
                                    title: "All Days",
                                    count: active.count,
                                    isSelected: effectiveSelectedDay == nil,
                                    action: { selectedDay = nil }
                                )

                                ForEach(days, id: \.self) { day in
                                    SportFilterPill(
                                        title: dayLabel(for: day, relativeTo: now),
                                        count: nil,
                                        isSelected: effectiveSelectedDay == day,
                                        action: {
                                            selectedDay = effectiveSelectedDay == day ? nil : day
                                        }
                                    )
                                }
                            }
                            .padding(.horizontal, Theme.screenPadding)
                            .padding(.vertical, 8)
                        }
                        .scrollIndicators(.hidden)
                    }
                    #endif

                    Group {
                        if grouped.isEmpty {
                            if !searchText.isEmpty {
                                ContentUnavailableView.search(text: searchText)
                            } else {
                                ContentUnavailableView {
                                    Label("No Upcoming Events", systemImage: "calendar")
                                } description: {
                                    Text("Pull to refresh the schedule from heywhatson.tv.")
                                }
                            }
                        } else {
                            List {
                                ForEach(grouped, id: \.day) { section in
                                    Section {
                                        ForEach(section.events) { event in
                                            NavigationLink(value: event) {
                                                ScheduleEventRow(
                                                    event: event,
                                                    matchedChannels: sportsGridStore.matchedChannels(for: event.id),
                                                    now: now
                                                )
                                            }
                                            .listRowBackground(Theme.surfacePrimary)
                                        }
                                    } header: {
                                        Text(section.day, format: .dateTime.weekday(.wide).month().day())
                                            .font(.subheadline)
                                            .bold()
                                            .foregroundStyle(Theme.textSecondary)
                                    }
                                }
                            }
                            .platformGroupedListStyle()
                            .platformHideScrollBackground()
                            .platformCompactListTopMargin()
                            .platformTabBarBottomClearance()
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .background(Theme.canvasBackground)
                .platformRefreshable {
                    await reloadScheduleFeed()
                }
                #if !os(tvOS)
                .animation(.snappy(duration: 0.2), value: isSearchPresented)
                #endif
            }
    }

    #if !os(tvOS)
    private func toggleSearch() {
        if isSearchPresented || !searchText.isEmpty {
            searchText = ""
            isSearchPresented = false
        } else {
            isSearchPresented = true
        }
    }
    #endif

    private func reloadScheduleFeed() async {
        let inputs = serverStore.matchingInputs(modelContext: modelContext)
        let epgByKey = serverStore.epgProgramsByKey(modelContext: modelContext)
        await sportsGridStore.refreshFeed(
            forceRefresh: true,
            channels: inputs.channels,
            serversByID: inputs.serversByID,
            preferredRegions: appStore.preferredRegions,
            epgProgramsByKey: epgByKey
        )
    }

    private func activeEvents(at now: Date) -> [SportsEvent] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return sportsGridStore.events.filter { event in
            guard event.endAt > now else { return false }
            if appStore.watchableOnly && sportsGridStore.matchedChannels(for: event.id).isEmpty {
                return false
            }
            if !query.isEmpty {
                return event.title.localizedStandardContains(query) ||
                    (event.competition?.localizedStandardContains(query) ?? false) ||
                    (event.sportType?.localizedStandardContains(query) ?? false)
            }
            return true
        }
    }

    private func availableDays(from events: [SportsEvent]) -> [Date] {
        let calendar = Calendar.current
        return Array(Set(events.map { calendar.startOfDay(for: $0.startAt) })).sorted()
    }

    private func groupedEvents(
        from events: [SportsEvent],
        selectedDay: Date?
    ) -> [(day: Date, events: [SportsEvent])] {
        let calendar = Calendar.current
        let scoped = if let selectedDay {
            events.filter { calendar.startOfDay(for: $0.startAt) == selectedDay }
        } else {
            events
        }

        let groupedDict = Dictionary(grouping: scoped) { event in
            calendar.startOfDay(for: event.startAt)
        }
        return groupedDict
            .map { (day: $0.key, events: $0.value.sorted { $0.startAt < $1.startAt }) }
            .sorted { $0.day < $1.day }
    }

    private func dayLabel(for day: Date, relativeTo now: Date) -> String {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        if day == today {
            return "Today"
        }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: today), day == tomorrow {
            return "Tomorrow"
        }
        return day.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }
}
