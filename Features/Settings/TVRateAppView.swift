#if os(tvOS)
import CoreGraphics
import SwiftUI

struct TVRateAppView: View {
    @Environment(\.dismiss) private var dismiss

    @State private var qrImage: CGImage?

    var body: some View {
        VStack(spacing: 26) {
            VStack(spacing: 10) {
                Text("Rate What's On Live")
                    .font(.title2)
                    .bold()
                    .foregroundStyle(Theme.textPrimary)

                Text("Scan with your iPhone or iPad camera to leave a rating or review on the App Store.")
                    .font(.callout)
                    .foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center)
            }

            VStack(spacing: 14) {
                Group {
                    if let qrImage {
                        Image(qrImage, scale: 1, label: Text("QR code to rate What's On Live on the App Store"))
                            .interpolation(.none)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 280, height: 280)
                    } else {
                        Text("apps.apple.com/app/id\(AppStoreLinks.appID)")
                            .font(.callout)
                            .foregroundStyle(.black)
                            .multilineTextAlignment(.center)
                            .frame(width: 280, height: 280)
                    }
                }
                .padding(22)
                .background(.white, in: .rect(cornerRadius: 22))

                Text("apps.apple.com/app/id\(AppStoreLinks.appID)")
                    .font(.caption)
                    .foregroundStyle(Theme.textTertiary)
            }

            Button {
                dismiss()
            } label: {
                Text("Done")
                    .font(.subheadline)
                    .bold()
                    .foregroundStyle(Theme.textPrimary)
                    .padding(.horizontal, 28)
                    .padding(.vertical, 10)
                    .frame(minHeight: 46)
                    .background(Theme.surfaceElevated, in: Capsule())
                    .overlay {
                        Capsule()
                            .strokeBorder(Color.white.opacity(0.09), lineWidth: 0.75)
                    }
            }
            .buttonStyle(TVPillFocusButtonStyle())
        }
        .padding(44)
        .frame(maxWidth: 780)
        .background(Theme.surfacePrimary, in: .rect(cornerRadius: 20))
        .overlay {
            RoundedRectangle(cornerRadius: 20)
                .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.75)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.canvasBackground)
        .onAppear {
            if qrImage == nil {
                qrImage = QRCodeImageGenerator.makeCGImage(from: AppStoreLinks.writeReviewURLString)
            }
        }
    }
}
#endif
