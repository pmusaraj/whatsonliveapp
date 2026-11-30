import SwiftUI

struct ChannelPillShimmerView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shimmerActive = false

    private var barWidth: Double {
        #if os(tvOS)
        120
        #else
        88
        #endif
    }

    private var barHeight: Double {
        #if os(tvOS)
        12
        #else
        10
        #endif
    }

    var body: some View {
        ZStack(alignment: .leading) {
            Text("0 channels")
                .font(.caption)
                .hidden()

            HStack(spacing: 6) {
                Circle()
                    .fill(.white.opacity(0.14))
                    .frame(width: 6, height: 6)

                Capsule()
                    .fill(.white.opacity(0.14))
                    .frame(width: barWidth, height: barHeight)
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            Theme.surfaceSecondary.opacity(0.6),
            in: .rect(cornerRadius: Theme.pillCornerRadius)
        )
        .overlay {
            if !reduceMotion {
                GeometryReader { proxy in
                    let width = max(proxy.size.width, 1)
                    LinearGradient(
                        colors: [.clear, .white.opacity(0.16), .clear],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(width: width * 0.55)
                    .offset(x: shimmerActive ? width * 1.1 : -width * 0.7)
                }
                .allowsHitTesting(false)
            }
        }
        .clipShape(.rect(cornerRadius: Theme.pillCornerRadius))
        .accessibilityLabel("Checking channels")
        .onAppear {
            guard !reduceMotion, !shimmerActive else { return }
            withAnimation(.linear(duration: 1.35).repeatForever(autoreverses: false)) {
                shimmerActive = true
            }
        }
    }
}
