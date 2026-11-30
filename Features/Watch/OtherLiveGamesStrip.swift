import SwiftUI

struct OtherLiveGamesStrip: View {
    let events: [SportsEvent]
    let matchedChannelsByEventID: [String: [MatchedChannel]]
    let now: Date
    let onSelectEvent: (SportsEvent) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("OTHER LIVE GAMES NOW")
                .font(.caption)
                .bold()
                .foregroundStyle(Theme.textSecondary)

            ScrollView(.horizontal) {
                HStack(spacing: 10) {
                    ForEach(events) { event in
                        let channelCount = matchedChannelsByEventID[event.id]?.count ?? 0
                        Button {
                            onSelectEvent(event)
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 6) {
                                    Text(event.competitionLabel)
                                        .font(.caption)
                                        .foregroundStyle(Theme.textSecondary)
                                        .lineLimit(1)
                                    Spacer(minLength: 4)
                                    Circle()
                                        .fill(Theme.liveRed)
                                        .frame(width: 6, height: 6)
                                }

                                Text(event.displayTitle)
                                    .font(.subheadline)
                                    .bold()
                                    .foregroundStyle(Theme.textPrimary)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)

                                Text("^[\(channelCount) channel](inflect: true)")
                                    .font(.caption)
                                    .foregroundStyle(channelCount > 0 ? Theme.statusGreen : Theme.textTertiary)

                                LiveProgressBar(progress: progress(for: event), tint: Theme.liveRed)
                            }
                            .padding(12)
                            .frame(width: 210, alignment: .topLeading)
                            .background(Theme.surfacePrimary, in: .rect(cornerRadius: 10))
                            .overlay {
                                RoundedRectangle(cornerRadius: 10)
                                    .strokeBorder(Theme.borderHairline, lineWidth: 0.5)
                            }
                        }
                        .buttonStyle(CardPressButtonStyle())
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
    }

    private func progress(for event: SportsEvent) -> Double {
        let duration = event.endAt.timeIntervalSince(event.startAt)
        guard duration > 0 else { return 0 }
        return min(max(now.timeIntervalSince(event.startAt) / duration, 0), 1)
    }
}
