import SwiftUI

struct SportsGridSection: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    let title: String
    let showsLiveIndicator: Bool
    let events: [SportsEvent]
    let matchedChannelsByEventID: [String: [MatchedChannel]]
    var isResolvingChannels: Bool = false
    let now: Date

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
            HStack(spacing: 8) {
                if showsLiveIndicator {
                    Circle()
                        .fill(Theme.liveRed)
                        .frame(width: 8, height: 8)
                }

                Text(title)
                    .font(.subheadline)
                    .bold()
                    .foregroundStyle(Theme.textSecondary)

                Text(events.count, format: .number)
                    .font(.caption)
                    .foregroundStyle(Theme.textTertiary)
            }
            .padding(.horizontal, Theme.screenPadding)

            LazyVGrid(columns: columns, spacing: gridRowSpacing) {
                ForEach(events) { event in
                    NavigationLink(value: event) {
                        SportsEventCard(
                            event: event,
                            matchedChannels: matchedChannelsByEventID[event.id] ?? [],
                            isResolvingChannels: isResolvingChannels,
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
