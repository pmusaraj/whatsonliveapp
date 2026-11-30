import SwiftUI

struct LiveProgressBar: View {
    let progress: Double
    var tint: Color = Theme.accentBlue

    private var clampedProgress: Double {
        min(max(progress, 0), 1)
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.white.opacity(0.10))

                Capsule()
                    .fill(tint)
                    .frame(width: proxy.size.width * clampedProgress)
            }
        }
        .frame(height: 2.5)
        .accessibilityHidden(true)
    }
}
