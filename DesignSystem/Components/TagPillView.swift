import SwiftUI

struct TagPillView: View {
    let title: String
    var tint: Color = Theme.textSecondary
    var background: Color = Theme.surfaceSecondary

    var body: some View {
        Text(title)
            .font(.caption)
            .foregroundStyle(tint)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(background, in: .rect(cornerRadius: 6))
            .overlay {
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(Theme.borderHairline, lineWidth: 0.5)
            }
    }
}
