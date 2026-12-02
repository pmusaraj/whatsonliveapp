#if os(tvOS)
import SwiftUI

struct TVPreferredRegionsView: View {
    @Environment(AppStore.self) private var appStore

    private var inactiveRegions: [BroadcastRegion] {
        BroadcastRegion.priorityRegions.filter { !appStore.preferredRegions.contains($0) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Preferred Regions")
                    .font(.title2)
                    .bold()
                    .foregroundStyle(Theme.textPrimary)

                Text("Channels in higher-ranked regions appear first when multiple broadcasts match an event.")
                    .font(.callout)
                    .foregroundStyle(Theme.textSecondary)
            }
            .padding(.horizontal, 16)

            HStack(alignment: .top, spacing: 36) {
                priorityColumn
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .focusSection()

                otherRegionsColumn
                    .frame(width: 420)
                    .frame(maxHeight: .infinity, alignment: .topLeading)
                    .focusSection()
            }
        }
        .frame(maxWidth: 1120, alignment: .leading)
        .padding(.horizontal, 24)
        .padding(.top, 20)
        .padding(.bottom, 28)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Theme.canvasBackground)
    }

    private var priorityColumn: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("PRIORITY ORDER")
                .font(.caption)
                .bold()
                .tracking(1.4)
                .foregroundStyle(Theme.textTertiary)
                .padding(.horizontal, 18)

            ScrollView {
                VStack(spacing: 10) {
                    ForEach(Array(appStore.preferredRegions.enumerated()), id: \.element.id) { index, region in
                        priorityRow(index: index, region: region)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }
            .scrollIndicators(.hidden)
        }
    }

    private func priorityRow(index: Int, region: BroadcastRegion) -> some View {
        HStack(spacing: 14) {
            Text("#\(index + 1)")
                .font(.caption)
                .bold()
                .monospacedDigit()
                .foregroundStyle(Theme.accentBlue)
                .frame(width: 28, alignment: .leading)

            TagPillView(title: region.shortLabel)

            Text(region.displayName)
                .font(.callout)
                .fontWeight(.semibold)
                .foregroundStyle(Theme.textPrimary)

            Spacer(minLength: 12)

            if index > 0 {
                circleControlButton(
                    title: "Move \(region.displayName) Up",
                    systemImage: "arrow.up",
                    tint: Theme.textPrimary
                ) {
                    appStore.moveRegions(from: IndexSet(integer: index), to: index - 1)
                }
            }

            if index < appStore.preferredRegions.count - 1 {
                circleControlButton(
                    title: "Move \(region.displayName) Down",
                    systemImage: "arrow.down",
                    tint: Theme.textPrimary
                ) {
                    appStore.moveRegions(from: IndexSet(integer: index), to: index + 1)
                }
            }

            if appStore.preferredRegions.count > 1 {
                circleControlButton(
                    title: "Remove \(region.displayName)",
                    systemImage: "minus.circle.fill",
                    tint: Theme.liveRed
                ) {
                    appStore.toggleRegion(region)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .background(Theme.surfacePrimary, in: .rect(cornerRadius: 15))
        .overlay {
            RoundedRectangle(cornerRadius: 15)
                .strokeBorder(Color.white.opacity(0.07), lineWidth: 0.75)
        }
    }

    private func circleControlButton(
        title: String,
        systemImage: String,
        tint: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.callout.weight(.semibold))
                .foregroundStyle(tint)
                .frame(width: 42, height: 42)
                .background(Theme.surfaceElevated, in: Circle())
                .overlay {
                    Circle()
                        .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.5)
                }
        }
        .buttonStyle(TVPillFocusButtonStyle())
        .accessibilityLabel(title)
    }

    private var otherRegionsColumn: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("OTHER REGIONS")
                .font(.caption)
                .bold()
                .tracking(1.4)
                .foregroundStyle(Theme.textTertiary)
                .padding(.horizontal, 18)

            if inactiveRegions.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.title3)
                        .foregroundStyle(Theme.statusGreen)

                    Text("All Priority Regions Active")
                        .font(.callout)
                        .fontWeight(.semibold)
                        .foregroundStyle(Theme.textPrimary)

                    Text("Every priority broadcast region is included in your ranking.")
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                        .multilineTextAlignment(.center)
                }
                .padding(24)
                .frame(maxWidth: .infinity)
                .background(Theme.surfacePrimary.opacity(0.78), in: .rect(cornerRadius: 15))
                .overlay {
                    RoundedRectangle(cornerRadius: 15)
                        .strokeBorder(Color.white.opacity(0.07), lineWidth: 0.75)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            } else {
                ScrollView {
                    VStack(spacing: 10) {
                        ForEach(inactiveRegions) { region in
                            Button {
                                appStore.toggleRegion(region)
                            } label: {
                                HStack(spacing: 12) {
                                    TagPillView(title: region.shortLabel)

                                    Text(region.displayName)
                                        .font(.callout)
                                        .fontWeight(.semibold)
                                        .foregroundStyle(Theme.textPrimary)

                                    Spacer(minLength: 8)

                                    Image(systemName: "plus.circle.fill")
                                        .font(.title3)
                                        .foregroundStyle(Theme.statusGreen)
                                }
                                .padding(.horizontal, 20)
                                .padding(.vertical, 16)
                                .frame(maxWidth: .infinity, minHeight: 68, alignment: .leading)
                                .background(Theme.surfacePrimary, in: .rect(cornerRadius: 15))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 15)
                                        .strokeBorder(Color.white.opacity(0.07), lineWidth: 0.75)
                                }
                            }
                            .buttonStyle(CardPressButtonStyle(focusedScale: 1.018, cornerRadius: 15))
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                }
                .scrollIndicators(.hidden)
            }
        }
    }
}
#endif
