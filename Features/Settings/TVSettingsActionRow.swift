#if os(tvOS)
import SwiftUI

struct TVSettingsActionRow: View {
    let title: String
    var titleColor: Color = Theme.textPrimary
    var trailingText: String? = nil
    var trailingColor: Color = Theme.textSecondary
    var isLoading: Bool = false
    var isDisabled: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            TVSettingsRowSurface(
                title: title,
                titleColor: titleColor,
                trailingText: trailingText,
                trailingColor: trailingColor,
                isLoading: isLoading
            )
        }
        .buttonStyle(CardPressButtonStyle(focusedScale: 1.018, cornerRadius: 15))
        .disabled(isDisabled || isLoading)
    }
}
#endif
