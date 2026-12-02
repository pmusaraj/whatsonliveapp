#if os(tvOS)
import SwiftUI

struct TVMatchDiagnosticsView: View {
    let enabledChannelsCount: Int
    let totalChannelsCount: Int
    let recognizedNetworksCount: Int
    let matchedEventsCount: Int
    let totalEventsCount: Int
    let rows: [DiagnosticBroadcastRowData]
    let isRecomputing: Bool
    let onReNormalize: () -> Void

    private let gridColumns = [
        GridItem(.flexible(), spacing: 14),
        GridItem(.flexible(), spacing: 14)
    ]

    private var summarySubtitle: String {
        "\(enabledChannelsCount) / \(totalChannelsCount) channels  ·  \(recognizedNetworksCount) networks  ·  \(matchedEventsCount) / \(totalEventsCount) events matched"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            headerBar
                .focusSection()

            if rows.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "waveform.path.ecg")
                        .font(.title2)
                        .foregroundStyle(Theme.accentBlue)

                    Text("No Scheduled Broadcasts Yet")
                        .font(.headline)
                        .foregroundStyle(Theme.textPrimary)

                    Text("Load the live sports schedule to inspect broadcast matching.")
                        .font(.callout)
                        .foregroundStyle(Theme.textSecondary)
                }
                .padding(36)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.surfacePrimary.opacity(0.78), in: .rect(cornerRadius: 15))
                .overlay {
                    RoundedRectangle(cornerRadius: 15)
                        .strokeBorder(Color.white.opacity(0.07), lineWidth: 0.75)
                }
                .padding(.horizontal, 16)
            } else {
                ScrollView {
                    LazyVGrid(columns: gridColumns, spacing: 12) {
                        ForEach(rows) { item in
                            Button {} label: {
                                MatchDiagnosticsRow(item: item)
                                    .padding(18)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                                    .background(Theme.surfacePrimary, in: .rect(cornerRadius: 15))
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 15)
                                            .strokeBorder(Color.white.opacity(0.07), lineWidth: 0.75)
                                    }
                            }
                            .buttonStyle(CardPressButtonStyle(focusedScale: 1.015, cornerRadius: 15))
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                }
                .scrollIndicators(.hidden)
            }
        }
        .frame(maxWidth: 1280, alignment: .leading)
        .padding(.horizontal, 24)
        .padding(.top, 20)
        .padding(.bottom, 28)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Theme.canvasBackground)
    }

    private var headerBar: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Match Diagnostics")
                    .font(.title2)
                    .bold()
                    .foregroundStyle(Theme.textPrimary)

                Text(summarySubtitle)
                    .font(.callout)
                    .foregroundStyle(Theme.textSecondary)
            }

            Spacer(minLength: 16)

            Button(action: onReNormalize) {
                HStack(spacing: 10) {
                    if isRecomputing {
                        ProgressView()
                            .tint(Theme.accentBlue)
                    } else {
                        Image(systemName: "arrow.triangle.2.circlepath")
                    }

                    Text(isRecomputing ? "Re-Matching…" : "Re-Normalize & Re-Match")
                        .bold()
                }
                .font(.subheadline)
                .foregroundStyle(Theme.accentBlue)
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
                .frame(minHeight: 46)
                .background(Theme.accentBlue.opacity(0.14), in: Capsule())
                .overlay {
                    Capsule()
                        .strokeBorder(Theme.accentBlue.opacity(0.32), lineWidth: 0.75)
                }
            }
            .buttonStyle(TVPillFocusButtonStyle())
            .disabled(isRecomputing)
        }
        .padding(.horizontal, 16)
    }
}
#endif
