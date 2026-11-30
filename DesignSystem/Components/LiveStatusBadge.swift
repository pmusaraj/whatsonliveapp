import SwiftUI

struct LiveStatusBadge: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isDimmed = false

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(Theme.liveRed)
                .frame(width: 7, height: 7)
                .opacity(reduceMotion ? 1 : (isDimmed ? 0.45 : 1))

            Text("LIVE")
                .font(.caption)
                .bold()
                .foregroundStyle(Theme.liveRed)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(Theme.liveRed.opacity(0.14), in: Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Live now")
        .task {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) {
                isDimmed = true
            }
        }
    }
}
