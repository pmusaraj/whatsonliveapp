import SwiftUI

struct ConnectServerBannerView: View {
    let action: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "server.rack")
                .font(.title3)
                .foregroundStyle(Theme.accentBlue)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text("No Server Connected")
                    .font(.subheadline)
                    .bold()
                    .foregroundStyle(Theme.textPrimary)

                Text("Add an Xtream server to match channels.")
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
            }

            Spacer()

            Button("Add Server", action: action)
                .buttonStyle(.borderedProminent)
                .platformSmallControlSize()
        }
        .padding(14)
        .background(Theme.surfacePrimary, in: .rect(cornerRadius: Theme.cardCornerRadius))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.cardCornerRadius)
                .strokeBorder(Theme.borderHairline, lineWidth: 0.5)
        }
    }
}
