#if !os(tvOS)
import SwiftUI

struct LiveMastheadStats: View {
    let liveCount: Int
    let totalCount: Int
    let isWatchableOnly: Bool

    var body: some View {
        VStack(alignment: .trailing, spacing: 1) {
            HStack(spacing: 6) {
                if liveCount > 0 {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(Theme.liveRed)
                            .frame(width: 5, height: 5)

                        Text("\(liveCount) LIVE")
                            .font(.system(size: 10.5, weight: .bold).monospacedDigit())
                            .tracking(0.9)
                            .foregroundStyle(Theme.liveRed)
                    }

                    if totalCount > liveCount {
                        Text("·")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(Theme.textTertiary)

                        Text("\(totalCount) TODAY")
                            .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                            .tracking(0.9)
                            .foregroundStyle(Theme.textTertiary)
                    }
                } else if totalCount > 0 {
                    Text("\(totalCount) TODAY")
                        .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                        .tracking(0.9)
                        .foregroundStyle(Theme.textTertiary)
                }
            }

            if isWatchableOnly {
                HStack(spacing: 4) {
                    Circle()
                        .fill(Theme.statusGreen)
                        .frame(width: 4.5, height: 4.5)

                    Text("WATCHABLE")
                        .font(.system(size: 9, weight: .semibold))
                        .tracking(0.9)
                        .foregroundStyle(Theme.statusGreen)
                }
            }
        }
    }
}
#endif
