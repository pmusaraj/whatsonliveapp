import Foundation

enum ISO8601DateParser {
    private static let standardStrategy = Date.ISO8601FormatStyle.iso8601
    private static let fractionalStrategy = Date.ISO8601FormatStyle.iso8601
        .year().month().day()
        .time(includingFractionalSeconds: true)
        .timeZone(separator: .omitted)

    static func parse(_ raw: String) -> Date? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if trimmed.contains(".") {
            if let date = try? fractionalStrategy.parse(trimmed) {
                return date
            }
            return try? standardStrategy.parse(trimmed)
        }
        if let date = try? standardStrategy.parse(trimmed) {
            return date
        }
        return try? fractionalStrategy.parse(trimmed)
    }
}
