import Foundation

struct FlexibleInt: Codable, Sendable, Equatable {
    let value: Int

    init(_ value: Int) {
        self.value = value
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let intValue = try? container.decode(Int.self) {
            value = intValue
        } else if let stringValue = try? container.decode(String.self) {
            let trimmed = stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                value = 0
            } else if let parsed = Int(trimmed) {
                value = parsed
            } else if let parsedDouble = Double(trimmed) {
                value = Int(parsedDouble)
            } else {
                throw DecodingError.dataCorruptedError(
                    in: container,
                    debugDescription: "Could not convert string '\(stringValue)' to Int"
                )
            }
        } else if let doubleValue = try? container.decode(Double.self) {
            value = Int(doubleValue)
        } else if let boolValue = try? container.decode(Bool.self) {
            value = boolValue ? 1 : 0
        } else if container.decodeNil() {
            value = 0
        } else {
            throw DecodingError.typeMismatch(
                Int.self,
                DecodingError.Context(
                    codingPath: decoder.codingPath,
                    debugDescription: "Expected Int, String, Double, Bool, or null"
                )
            )
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(value)
    }
}
