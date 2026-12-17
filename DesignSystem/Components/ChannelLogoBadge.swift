import SwiftUI

struct ChannelLogoBadge: View {
    private static let prefixRegex = try! NSRegularExpression(
        pattern: #"^[A-Za-z]{2,8}(?:[\-\s_][A-Za-z]{2,4})?\s*[:\|\-–—/]+\s*"#
    )

    @Environment(\.displayScale) private var displayScale

    let iconURL: String
    let channelName: String
    var serverColorToken: ServerColorToken?
    var size: Double = 36
    var isGlassStyle: Bool = false

    @State private var loadedImage: UIImage?
    @State private var loadedURL: URL?
    @State private var loadedPixelSize = 0

    private var remoteURL: URL? {
        let trimmed = iconURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            return nil
        }
        return url
    }

    private var targetPixelSize: Int {
        ChannelLogoCache.bucketedPixelSize(forPoints: size, scale: displayScale)
    }

    private var displayedImage: UIImage? {
        guard let remoteURL else { return nil }
        if loadedURL == remoteURL, loadedPixelSize == targetPixelSize, let loadedImage {
            return loadedImage
        }
        return ChannelLogoCache.shared.cachedImage(for: remoteURL, maxPixelSize: targetPixelSize)
    }

    private var loadTaskID: String {
        "\(remoteURL?.absoluteString ?? "")|\(targetPixelSize)"
    }

    private var monogram: String {
        Self.makeMonogram(from: channelName)
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8)
                .fill(isGlassStyle ? Color.white.opacity(0.10) : Theme.surfaceSecondary)

            if let displayedImage {
                Image(uiImage: displayedImage)
                    .resizable()
                    .scaledToFit()
                    .padding(4)
            } else {
                monogramLabel
            }
        }
        .frame(width: size, height: size)
        .clipShape(.rect(cornerRadius: 8))
        .overlay {
            if !isGlassStyle {
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(Theme.borderHairline, lineWidth: 0.5)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if let serverColorToken {
                Circle()
                    .fill(serverColorToken.color)
                    .frame(width: 7, height: 7)
                    .overlay {
                        Circle()
                            .strokeBorder(Theme.canvasBackground, lineWidth: 1.5)
                    }
                    .offset(x: 2, y: 2)
            }
        }
        .accessibilityHidden(true)
        .task(id: loadTaskID) {
            guard let url = remoteURL else {
                loadedImage = nil
                loadedURL = nil
                loadedPixelSize = 0
                return
            }
            let pixelSize = targetPixelSize
            if let cached = ChannelLogoCache.shared.cachedImage(for: url, maxPixelSize: pixelSize) {
                loadedImage = cached
                loadedURL = url
                loadedPixelSize = pixelSize
                return
            }
            if loadedURL != url || loadedPixelSize != pixelSize {
                loadedImage = nil
            }
            let image = await ChannelLogoCache.shared.loadImage(for: url, maxPixelSize: pixelSize)
            guard !Task.isCancelled else { return }
            loadedImage = image
            loadedURL = url
            loadedPixelSize = pixelSize
        }
    }

    private var monogramLabel: some View {
        Text(monogram)
            .font(.system(size: max(size * 0.3, 10), weight: .bold, design: .rounded))
            .foregroundStyle(Theme.textSecondary)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 2)
    }

    private static func makeMonogram(from rawName: String) -> String {
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        let stripped: String
        if let prefixMatch = prefixRegex.firstMatch(
            in: trimmed,
            range: NSRange(trimmed.startIndex..., in: trimmed)
        ), let prefixRange = Range(prefixMatch.range, in: trimmed) {
            stripped = String(trimmed[prefixRange.upperBound...])
        } else {
            stripped = trimmed
        }

        let tokens = stripped
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map(String.init)
            .filter { token in
                let lower = token.lowercased()
                return lower != "hd" && lower != "fhd" && lower != "uhd" && lower != "4k" && lower != "sd" && lower != "raw"
            }

        guard let first = tokens.first, !first.isEmpty else {
            return "TV"
        }

        if tokens.count == 1 {
            return String(first.prefix(3)).uppercased()
        }

        if let last = tokens.last, last.allSatisfy(\.isNumber), tokens.count >= 2 {
            let lead = tokens.dropLast().map { String($0.prefix(1)) }.joined()
            let combined = String(lead.prefix(2)) + String(last.prefix(2))
            return String(combined.prefix(3)).uppercased()
        }

        let initials = tokens.prefix(3).map { String($0.prefix(1)) }.joined()
        return initials.isEmpty ? "TV" : initials.uppercased()
    }
}
