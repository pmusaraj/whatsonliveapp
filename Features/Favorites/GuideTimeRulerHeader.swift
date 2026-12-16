import SwiftUI

struct GuideTimeRulerHeader: View {
    let metrics: GuideTimelineMetrics
    let now: Date

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            HStack(spacing: 0) {
                ForEach(Array(metrics.timeSlots.enumerated()), id: \.offset) { index, slot in
                    HStack(spacing: 0) {
                        Rectangle()
                            .fill(Theme.subtleDivider)
                            .frame(width: 0.5)

                        Text(slot, format: .dateTime.hour().minute())
                            .font(.caption2)
                            .monospacedDigit()
                            .foregroundStyle(Theme.textSecondary)
                            .padding(.leading, 6)

                        Spacer(minLength: 0)
                    }
                    .frame(width: metrics.slotWidth, height: metrics.headerHeight, alignment: .leading)
                    .id(index == 0 ? "guide-now-anchor" : "slot-\(index)")
                }
            }

            Circle()
                .fill(Theme.liveRed)
                .frame(width: 6, height: 6)
                .offset(x: max(metrics.xOffset(for: now) - 3, 0), y: -1)
        }
        .frame(width: metrics.totalWidth, height: metrics.headerHeight, alignment: .leading)
        .background(Theme.surfacePrimary, ignoresSafeAreaEdges: [])
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Theme.borderHairline)
                .frame(height: 0.5)
        }
    }
}
