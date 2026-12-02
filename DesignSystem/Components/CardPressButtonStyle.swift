import SwiftUI

struct CardPressButtonStyle: ButtonStyle {
    var focusedScale: Double = 1.04
    var cornerRadius: Double = Theme.cardCornerRadius

    func makeBody(configuration: Configuration) -> some View {
        PressContainer(
            configuration: configuration,
            focusedScale: focusedScale,
            cornerRadius: cornerRadius
        )
    }

    private struct PressContainer: View {
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        #if os(tvOS)
        @Environment(\.isFocused) private var isFocused
        #endif
        let configuration: Configuration
        let focusedScale: Double
        let cornerRadius: Double

        var body: some View {
            #if os(tvOS)
            let scale: Double = if reduceMotion {
                1.0
            } else if configuration.isPressed {
                0.98
            } else if isFocused {
                focusedScale
            } else {
                1.0
            }

            configuration.label
                .overlay {
                    RoundedRectangle(cornerRadius: cornerRadius)
                        .strokeBorder(isFocused ? Color.white.opacity(0.92) : .clear, lineWidth: 3)
                }
                .scaleEffect(scale)
                .shadow(color: isFocused ? .black.opacity(0.55) : .clear, radius: 18, y: 10)
                .animation(reduceMotion ? nil : .snappy(duration: 0.18), value: isFocused)
                .animation(reduceMotion ? nil : .snappy(duration: 0.14), value: configuration.isPressed)
            #else
            configuration.label
                .scaleEffect(configuration.isPressed && !reduceMotion ? 0.985 : 1.0)
                .opacity(configuration.isPressed ? 0.9 : 1.0)
                .animation(reduceMotion ? nil : .snappy(duration: 0.18), value: configuration.isPressed)
            #endif
        }
    }
}
