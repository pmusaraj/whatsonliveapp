#if os(tvOS)
import SwiftUI

struct TVSettingsInfoRow: View {
    let label: String
    let value: String
    var valueColor: Color = Theme.textPrimary
    var lineLimit: Int = 2

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            Text(label)
                .font(.callout)
                .foregroundStyle(Theme.textSecondary)

            Spacer(minLength: 16)

            Text(value)
                .font(.callout)
                .foregroundStyle(valueColor)
                .multilineTextAlignment(.trailing)
                .lineLimit(lineLimit)
        }
    }
}
#endif
