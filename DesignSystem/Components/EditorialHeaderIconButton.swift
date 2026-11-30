#if !os(tvOS)
import SwiftUI

struct EditorialHeaderIconButton: View {
    let title: String
    let systemImage: String
    var isActive: Bool = false
    var activeTint: Color = Theme.editorialInkWarm
    var isLoading: Bool = false
    var isDisabled: Bool = false
    var accessibilityValueText: String? = nil
    let action: () -> Void

    var body: some View {
        let button = Button(action: action) {
            Group {
                if isLoading {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Image(systemName: systemImage)
                        .font(.system(size: 13, weight: .semibold))
                }
            }
            .foregroundStyle(isActive ? activeTint : Theme.textSecondary)
            .frame(width: 30, height: 30)
            .background(
                isActive ? activeTint.opacity(0.16) : Theme.surfacePrimary,
                in: RoundedRectangle(cornerRadius: 8)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(
                        isActive ? activeTint.opacity(0.45) : Theme.borderHairline,
                        lineWidth: 0.75
                    )
            }
            .frame(minWidth: 32, minHeight: 32)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .accessibilityLabel(title)

        if let accessibilityValueText {
            button.accessibilityValue(accessibilityValueText)
        } else {
            button
        }
    }
}
#endif
