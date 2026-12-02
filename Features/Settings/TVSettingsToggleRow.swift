#if os(tvOS)
import SwiftUI

struct TVSettingsToggleRow: View {
    let title: String
    @Binding var isOn: Bool
    var isDisabled: Bool = false

    var body: some View {
        Button {
            isOn.toggle()
        } label: {
            TVSettingsRowSurface(
                title: title,
                trailingText: isOn ? "On" : "Off",
                trailingColor: isOn ? Theme.statusGreen : Theme.textTertiary,
                trailingBold: isOn
            )
        }
        .buttonStyle(CardPressButtonStyle(focusedScale: 1.018, cornerRadius: 15))
        .disabled(isDisabled)
        .accessibilityValue(isOn ? "On" : "Off")
    }
}
#endif
