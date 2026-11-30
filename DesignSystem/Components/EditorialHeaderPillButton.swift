#if !os(tvOS)
import SwiftUI

struct EditorialHeaderPillButton: View {
    let title: String
    var systemImage: String? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 11, weight: .semibold))
                }

                Text(title)
                    .font(.system(size: 12, weight: .semibold))
            }
            .foregroundStyle(Theme.editorialInkWarm)
            .padding(.horizontal, 10)
            .frame(minHeight: 30)
            .background(Theme.surfacePrimary, in: RoundedRectangle(cornerRadius: 8))
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(Theme.borderHairline, lineWidth: 0.75)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}
#endif
