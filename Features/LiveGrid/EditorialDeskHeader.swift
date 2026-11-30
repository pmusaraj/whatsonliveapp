import SwiftUI

struct EditorialDeskHeader: View {
    let liveCount: Int
    let totalCount: Int
    let isWatchableOnly: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 12) {
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    (
                        Text("What’s On ")
                            .font(.system(size: 32, weight: .bold))
                            .foregroundStyle(Theme.editorialInkWarm)
                        + Text("Live")
                            .font(.system(size: 32, weight: .light))
                            .foregroundStyle(Theme.editorialInkWarm.opacity(0.68))
                    )
                    .tracking(-0.6)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)

                    Circle()
                        .fill(liveCount > 0 ? Theme.liveRed : Theme.textTertiary)
                        .frame(width: 6, height: 6)
                        .padding(.leading, 4)
                        .offset(y: -1)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("What's On Live")
                .accessibilityAddTraits(.isHeader)

                Spacer(minLength: 8)

                VStack(alignment: .trailing, spacing: 2) {
                    if liveCount > 0 {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(Theme.liveRed)
                                .frame(width: 5.5, height: 5.5)

                            Text("\(liveCount) LIVE")
                                .font(.system(size: 11, weight: .bold).monospacedDigit())
                                .tracking(1.1)
                                .foregroundStyle(Theme.liveRed)
                        }

                        if totalCount > liveCount {
                            Text("\(totalCount) TODAY")
                                .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                                .tracking(1.1)
                                .foregroundStyle(Theme.textTertiary)
                        }
                    } else if totalCount > 0 {
                        Text("\(totalCount) TODAY")
                            .font(.system(size: 11, weight: .medium).monospacedDigit())
                            .tracking(1.1)
                            .foregroundStyle(Theme.textTertiary)
                    }

                    if isWatchableOnly {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(Theme.statusGreen)
                                .frame(width: 5, height: 5)

                            Text("WATCHABLE")
                                .font(.system(size: 9.5, weight: .semibold))
                                .tracking(1.0)
                                .foregroundStyle(Theme.statusGreen)
                        }
                    }
                }
            }
            .padding(.top, 4)
            .padding(.bottom, 12)

            VStack(spacing: 2.5) {
                Rectangle()
                    .fill(Theme.editorialRule)
                    .frame(height: 1)

                Rectangle()
                    .fill(Theme.editorialRuleSubtle)
                    .frame(height: 0.5)
            }
        }
        .padding(.horizontal, Theme.screenPadding)
    }
}
