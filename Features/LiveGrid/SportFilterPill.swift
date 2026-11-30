import SwiftUI

struct SportFilterPill: View {
    let title: String
    var systemImage: String? = nil
    let count: Int?
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.caption)
                }

                Text(title)
                    .font(.subheadline)
                    .bold(isSelected)

                if let count {
                    Text(count, format: .number)
                        .font(.caption)
                        .foregroundStyle(isSelected ? Theme.canvasBackground.opacity(0.75) : Theme.textTertiary)
                }
            }
            .foregroundStyle(isSelected ? Theme.canvasBackground : Theme.textPrimary)
            #if os(tvOS)
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            .frame(minHeight: 48)
            #else
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .frame(minHeight: 36)
            #endif
            .background(isSelected ? Color.white : Theme.surfacePrimary, in: Capsule())
            .overlay {
                Capsule()
                    .strokeBorder(isSelected ? Color.clear : Theme.borderHairline, lineWidth: 0.5)
            }
        }
        #if os(tvOS)
        .buttonStyle(TVPillFocusButtonStyle())
        #else
        .buttonStyle(.plain)
        #endif
    }
}
