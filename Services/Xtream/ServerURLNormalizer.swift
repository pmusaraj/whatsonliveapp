import Foundation

enum ServerURLNormalizer {
    static func normalize(_ rawInput: String) throws -> String {
        var candidate = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !candidate.isEmpty else {
            throw XtreamError.invalidURL
        }

        if !candidate.contains("://") {
            candidate = "http://\(candidate)"
        }

        guard var components = URLComponents(string: candidate),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = components.host,
              !host.isEmpty else {
            throw XtreamError.invalidURL
        }

        components.scheme = scheme
        components.query = nil
        components.fragment = nil

        var path = components.path
        for suffix in ["/player_api.php", "/get.php", "/xmltv.php"] {
            if path.lowercased().hasSuffix(suffix) {
                path = String(path.dropLast(suffix.count))
            }
        }
        while path.hasSuffix("/") {
            path.removeLast()
        }
        components.path = path

        guard let normalized = components.string else {
            throw XtreamError.invalidURL
        }
        return normalized
    }
}
