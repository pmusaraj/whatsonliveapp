import SwiftUI

struct SportsRadioView: View {
    @Environment(RadioPlaybackController.self) private var player

    let stations: [MatchedRadioStation]

    private struct LanguageSection: Identifiable {
        let language: BroadcastLanguage
        let stations: [MatchedRadioStation]

        var id: BroadcastLanguage { language }
    }

    private var sections: [LanguageSection] {
        var order: [BroadcastLanguage] = []
        var grouped: [BroadcastLanguage: [MatchedRadioStation]] = [:]
        for match in stations {
            let lang = match.station.language
            if grouped[lang] == nil {
                order.append(lang)
            }
            grouped[lang, default: []].append(match)
        }
        return order.compactMap { lang in
            grouped[lang].map { LanguageSection(language: lang, stations: $0) }
        }
    }

    var body: some View {
        let groupedSections = sections
        let showsSectionHeaders = groupedSections.count > 1

        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                ForEach(groupedSections) { section in
                    VStack(alignment: .leading, spacing: 10) {
                        if showsSectionHeaders {
                            Text(section.language.displayName.uppercased())
                                .font(.caption.weight(.semibold))
                                .tracking(1.0)
                                .foregroundStyle(Theme.textSecondary)
                                .padding(.horizontal, 4)
                                .accessibilityAddTraits(.isHeader)
                        }

                        ForEach(section.stations) { match in
                            stationRow(for: match)
                        }
                    }
                }
            }
            .padding(Theme.screenPadding)
        }
        .platformVisibleScrollBackground()
        .platformTabBarBottomClearance()
    }

    private func stationRow(for match: MatchedRadioStation) -> some View {
        let active = player.activeStation?.id == match.id
        let subtitle: String = if !match.station.showName.isEmpty && match.station.showName != match.station.name {
            "\(match.station.showName) · \(match.station.country)"
        } else {
            "\(match.station.language.displayName) · \(match.station.country)"
        }
        let accessibilityState: String = if active && player.playbackState == .playing {
            "Playing"
        } else if active && player.playbackState.isBusy {
            "Connecting"
        } else if active && player.playbackState == .paused {
            "Paused"
        } else {
            "Stopped"
        }

        return Button {
            toggleOrPlay(match, isActive: active)
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(match.station.name)
                        .font(.headline)
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                    if active, let error = player.errorMessage {
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(Theme.warningAmber)
                    }
                }

                Spacer(minLength: 8)

                if active && player.playbackState.isBusy {
                    ProgressView()
                        .accessibilityHidden(true)
                } else if active && player.playbackState == .playing {
                    Image(systemName: "pause.fill")
                        .foregroundStyle(Theme.accentBlue)
                        .accessibilityHidden(true)
                } else {
                    Image(systemName: "play.fill")
                        .foregroundStyle(Theme.textSecondary)
                        .accessibilityHidden(true)
                }
            }
            .padding()
            .foregroundStyle(Theme.textPrimary)
            .background(Theme.surfacePrimary, in: .rect(cornerRadius: 12))
            .overlay {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(
                        active && player.playbackState.isActiveSession
                            ? Theme.accentBlue.opacity(0.6)
                            : Theme.borderHairline,
                        lineWidth: 0.75
                    )
            }
        }
        .buttonStyle(.plain)
        .accessibilityValue(accessibilityState)
    }

    private func toggleOrPlay(_ match: MatchedRadioStation, isActive: Bool) {
        if isActive && player.playbackState.isActiveSession {
            player.togglePlayPause()
        } else {
            player.play(
                station: match,
                contextTitle: nil,
                competition: "Sports Radio",
                queue: stations
            )
        }
    }
}
