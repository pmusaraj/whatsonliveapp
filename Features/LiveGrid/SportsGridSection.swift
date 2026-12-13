import SwiftUI

struct SportsGridSection: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    let title: String
    let showsLiveIndicator: Bool
    let events: [SportsEvent]
    let matchedChannelsByEventID: [String: [MatchedChannel]]
    var isResolvingChannels: Bool = false
    var resolvedEventIDs: Set<String> = []
    let now: Date
    var eventCountOverride: Int? = nil
    var isCollapsible: Bool = false
    var isCollapsed: Bool = false
    var onToggleCollapse: (() -> Void)? = nil

    private var displayedCount: Int {
        eventCountOverride ?? events.count
    }

    private var columns: [GridItem] {
        #if os(tvOS)
        [GridItem(.adaptive(minimum: 340, maximum: 460), spacing: Theme.gridSpacing)]
        #else
        if horizontalSizeClass == .regular {
            [GridItem(.adaptive(minimum: 220, maximum: 300), spacing: 14)]
        } else {
            [
                GridItem(.flexible(), spacing: Theme.gridSpacing),
                GridItem(.flexible(), spacing: Theme.gridSpacing)
            ]
        }
        #endif
    }

    private var gridRowSpacing: Double {
        #if os(tvOS)
        Theme.gridSpacing
        #else
        horizontalSizeClass == .regular ? 14 : Theme.gridSpacing
        #endif
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Group {
                if isCollapsible, let onToggleCollapse {
                    Button(action: onToggleCollapse) {
                        sectionHeader
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(title), \(displayedCount) events")
                    .accessibilityValue(isCollapsed ? "Collapsed" : "Expanded")
                    .accessibilityHint(isCollapsed ? "Double tap to expand" : "Double tap to collapse")
                } else {
                    sectionHeader
                }
            }
            .padding(.horizontal, Theme.screenPadding)

            if !isCollapsible || !isCollapsed {
                LazyVGrid(columns: columns, spacing: gridRowSpacing) {
                    ForEach(events) { event in
                        NavigationLink(value: event) {
                            SportsEventCard(
                                event: event,
                                matchedChannels: matchedChannelsByEventID[event.id] ?? [],
                                isResolvingChannels: isResolvingChannels && !resolvedEventIDs.contains(event.id),
                                now: now
                            )
                        }
                        .buttonStyle(CardPressButtonStyle())
                    }
                }
                .padding(.horizontal, Theme.screenPadding)
            }
        }
    }

    private var sectionHeader: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                if showsLiveIndicator {
                    #if os(tvOS)
                    Circle()
                        .fill(Theme.liveRed)
                        .frame(width: 10, height: 10)
                    #else
                    Circle()
                        .fill(Theme.liveRed)
                        .frame(width: 7, height: 7)
                    #endif
                }

                Text(title)
                    #if os(tvOS)
                    .font(.system(size: 19, weight: .bold))
                    .tracking(1.8)
                    #else
                    .font(.system(size: 12, weight: .bold))
                    .tracking(1.5)
                    #endif
                    .foregroundStyle(showsLiveIndicator ? Theme.liveRed : Theme.editorialInkWarm.opacity(0.84))
            }
            .fixedSize()

            Rectangle()
                .fill(showsLiveIndicator ? Theme.liveRed.opacity(0.28) : Theme.editorialRuleSubtle)
                .frame(height: 0.5)
                .frame(maxWidth: .infinity)

            Text(displayedCount, format: .number)
                #if os(tvOS)
                .font(.system(size: 16, weight: .semibold).monospacedDigit())
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                #else
                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                #endif
                .foregroundStyle(showsLiveIndicator ? Theme.liveRed : Theme.textSecondary)
                .background(
                    showsLiveIndicator ? Theme.liveRed.opacity(0.14) : Theme.surfacePrimary,
                    in: RoundedRectangle(cornerRadius: 4, style: .continuous)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .strokeBorder(
                            showsLiveIndicator ? Theme.liveRed.opacity(0.32) : Theme.borderHairline,
                            lineWidth: 0.5
                        )
                }
                .fixedSize()

            if isCollapsible {
                Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                    #if os(tvOS)
                    .font(.system(size: 15, weight: .semibold))
                    #else
                    .font(.system(size: 11, weight: .semibold))
                    #endif
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize()
            }
        }
    }
}
