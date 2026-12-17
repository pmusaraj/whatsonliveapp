import MediaPlayer
import SwiftUI
import UIKit

@MainActor
enum NowPlayingArtworkBuilder {
    private static let canvasSize = CGSize(width: 600, height: 600)
    private static var cachedDefaultRadioArtwork: MPMediaItemArtwork?

    static func defaultRadioArtwork() -> MPMediaItemArtwork {
        if let cachedDefaultRadioArtwork {
            return cachedDefaultRadioArtwork
        }

        let view = ZStack(alignment: .topTrailing) {
            ZStack {
                LinearGradient(
                    colors: [
                        Color(red: 0.055, green: 0.075, blue: 0.19),
                        Color(red: 0.13, green: 0.18, blue: 0.42)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )

                RadialGradient(
                    colors: [Theme.accentBlue.opacity(0.35), .clear],
                    center: .center,
                    startRadius: 20,
                    endRadius: 300
                )

                Image(systemName: "antenna.radiowaves.left.and.right")
                    .font(.system(size: 240, weight: .semibold))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.45), radius: 20, y: 10)
            }

            Circle()
                .fill(Theme.liveRed)
                .frame(width: 64, height: 64)
                .shadow(color: Theme.liveRed.opacity(0.7), radius: 18)
                .padding(58)
        }
        .frame(width: canvasSize.width, height: canvasSize.height)

        let renderer = ImageRenderer(content: view)
        renderer.scale = 1.0
        if let image = renderer.uiImage {
            let artwork = makeArtwork(image: image)
            cachedDefaultRadioArtwork = artwork
            return artwork
        }

        return makeArtwork(image: UIImage(), boundsSize: canvasSize)
    }

    static func artwork(fromLogo logo: UIImage) -> MPMediaItemArtwork {
        let view = ZStack {
            LinearGradient(
                colors: [Theme.surfacePrimary, Theme.canvasBackground],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            Image(uiImage: logo)
                .resizable()
                .scaledToFit()
                .padding(72)
        }
        .frame(width: canvasSize.width, height: canvasSize.height)

        let renderer = ImageRenderer(content: view)
        renderer.scale = 1.0
        let image = renderer.uiImage ?? logo
        return makeArtwork(image: image)
    }

    /// Defined `nonisolated` so MediaPlayer's `requestHandler` closure does not inherit
    /// `@MainActor` isolation and crash when `MPNowPlayingInfoCenter` invokes it on `accessQueue`.
    private nonisolated static func makeArtwork(
        image: UIImage,
        boundsSize: CGSize? = nil
    ) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: boundsSize ?? image.size) { _ in image }
    }
}
