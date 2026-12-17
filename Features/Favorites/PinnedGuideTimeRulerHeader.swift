import SwiftUI

struct PinnedGuideTimeRulerHeader: View {
    let metrics: GuideTimelineMetrics
    let now: Date
    let scrollState: GuideHorizontalScrollState

    var body: some View {
        GuideTimeRulerHeader(metrics: metrics, now: now)
            .offset(x: -scrollState.offset)
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            .clipped()
    }
}
