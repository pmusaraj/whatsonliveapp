#if os(tvOS)
import SwiftUI

struct TVSettingsRowSurface: View {
    let title: String
    var titleColor: Color = Theme.textPrimary
    var leadingDotToken: ServerColorToken? = nil
    var leadingDotServerName: String = ""
    var trailingText: String? = nil
    var trailingColor: Color = Theme.textSecondary
    var trailingBold: Bool = false
    var showsChevron: Bool = false
    var isLoading: Bool = false

    var body: some View {
        HStack(spacing: 12) {
            if let leadingDotToken {
                ServerColorDot(token: leadingDotToken, serverName: leadingDotServerName)
            }

            Text(title)
                .font(.callout)
                .fontWeight(.semibold)
                .foregroundStyle(titleColor)
                .lineLimit(1)

            Spacer(minLength: 16)

            if isLoading {
                ProgressView()
                    .tint(.white)
            } else {
                if let trailingText {
                    Text(trailingText)
                        .font(.callout)
                        .fontWeight(trailingBold ? .semibold : .regular)
                        .foregroundStyle(trailingColor)
                        .lineLimit(1)
                }

                if showsChevron {
                    Image(systemName: "chevron.right")
                        .font(.caption.bold())
                        .foregroundStyle(Theme.textTertiary)
                }
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 18)
        .frame(maxWidth: .infinity, minHeight: 68, alignment: .leading)
        .background(Theme.surfacePrimary, in: .rect(cornerRadius: 15))
        .overlay {
            RoundedRectangle(cornerRadius: 15)
                .strokeBorder(Color.white.opacity(0.07), lineWidth: 0.75)
        }
    }
}
#endif
