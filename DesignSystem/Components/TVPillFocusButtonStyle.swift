#if os(tvOS)
import SwiftUI

struct TVPillFocusButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        PillFocusContainer(configuration: configuration)
    }

    private struct PillFocusContainer: View {
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.isFocused) private var isFocused
        let configuration: Configuration

        var body: some View {
            let scale: Double = if reduceMotion {
                1.0
            } else if configuration.isPressed {
                0.96
            } else if isFocused {
                1.06
            } else {
                1.0
            }

            configuration.label
                .scaleEffect(scale)
                .overlay {
                    Capsule()
                        .strokeBorder(isFocused ? Color.white : .clear, lineWidth: 3)
                }
                .shadow(color: isFocused ? .black.opacity(0.55) : .clear, radius: 14, y: 8)
                .animation(reduceMotion ? nil : .snappy(duration: 0.16), value: isFocused)
                .animation(reduceMotion ? nil : .snappy(duration: 0.12), value: configuration.isPressed)
        }
    }
}
#endif
