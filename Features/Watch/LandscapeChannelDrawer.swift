import SwiftUI

struct LandscapeChannelDrawer: View {
    let channels: [MatchedChannel]
    let selectedChannelID: String?
    let onSelect: (MatchedChannel) -> Void
    let onToggleFavorite: (MatchedChannel) -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text("Switch Feed")
                    .font(.subheadline)
                    .bold()
                    .foregroundStyle(Theme.textSecondary)

                Spacer()

                Button("Close Drawer", systemImage: "xmark.circle.fill", action: onClose)
                    .labelStyle(.iconOnly)
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 36, height: 36)
                    #if !os(tvOS)
                    .buttonStyle(.plain)
                    #endif
            }
            .padding(.horizontal, Theme.screenPadding)
            .padding(.top, 12)

            ChannelPickerList(
                channels: channels,
                selectedChannelID: selectedChannelID,
                onSelect: onSelect,
                onToggleFavorite: onToggleFavorite
            )
        }
        .frame(maxHeight: .infinity)
        .containerRelativeFrame(.horizontal) { width, _ in
            #if os(tvOS)
            min(max(width * 0.34, 460), 560)
            #else
            min(max(width * 0.38, 300), 390)
            #endif
        }
        .background(.ultraThinMaterial, in: .rect(cornerRadius: 18))
        .overlay {
            RoundedRectangle(cornerRadius: 18)
                .strokeBorder(Theme.borderHairline, lineWidth: 0.5)
        }
        .padding(.vertical, 12)
        .padding(.trailing, 12)
    }
}
