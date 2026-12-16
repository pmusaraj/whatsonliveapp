import SwiftUI

struct SportsRadioView: View {
    @Environment(RadioPlaybackController.self) private var player

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                ForEach(SportsRadio.stations) { match in
                    let active = player.activeStation?.id == match.id
                    Button {
                        if active && player.playbackState.isActiveSession {
                            player.togglePlayPause()
                        } else {
                            player.play(station: match, contextTitle: SportsRadio.title, queue: SportsRadio.stations)
                        }
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(match.station.name).font(.headline)
                                Text("\(match.station.language.displayName) · \(match.station.country)")
                                    .font(.subheadline)
                                    .foregroundStyle(Theme.textSecondary)
                                if active, let error = player.errorMessage {
                                    Text(error).font(.caption)
                                }
                            }
                            Spacer()
                            if active && player.playbackState.isBusy {
                                ProgressView()
                            } else if active && player.playbackState == .playing {
                                Image(systemName: "pause.fill").accessibilityLabel("Pause")
                            } else {
                                Image(systemName: "play.fill").accessibilityLabel("Play")
                            }
                        }
                        .padding()
                        .foregroundStyle(Theme.textPrimary)
                        .background(Theme.surfacePrimary, in: RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(Theme.screenPadding)
        }
        .platformTabBarBottomClearance()
    }
}
