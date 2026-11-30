import SwiftUI

struct ChannelLogoBadge: View {
    let iconURL: String
    let channelName: String
    var serverColorToken: ServerColorToken?
    var size: Double = 36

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

    private var monogram: String {
        Self.makeMonogram(from: channelName)
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8)
                .fill(Theme.surfaceSecondary)

            if let remoteURL {
                AsyncImage(url: remoteURL) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFit()
                            .padding(4)
                    default:
                        monogramLabel
                    }
                }
            } else {
                monogramLabel
            }
        }
        .frame(width: size, height: size)
        .clipShape(.rect(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(Theme.borderHairline, lineWidth: 0.5)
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
        if let prefixRange = trimmed.range(of: #"^[A-Za-z]{2,8}(?:[\-\s_][A-Za-z]{2,4})?\s*[:\|\-–—/]+\s*"#, options: .regularExpression) {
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
