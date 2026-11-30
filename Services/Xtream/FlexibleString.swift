import Foundation

struct FlexibleString: Codable, Sendable, Equatable {
    let value: String

    init(_ value: String) {
        self.value = value
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let stringValue = try? container.decode(String.self) {
            value = stringValue
        } else if let intValue = try? container.decode(Int.self) {
            value = String(intValue)
        } else if let doubleValue = try? container.decode(Double.self) {
            if doubleValue.rounded() == doubleValue {
                value = String(Int(doubleValue))
            } else {
                value = String(doubleValue)
            }
        } else if let boolValue = try? container.decode(Bool.self) {
            value = boolValue ? "1" : "0"
        } else if container.decodeNil() {
            value = ""
        } else {
            throw DecodingError.typeMismatch(
                String.self,
                DecodingError.Context(
                    codingPath: decoder.codingPath,
                    debugDescription: "Expected String, Int, Double, Bool, or null"
                )
            )
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(value)
    }
}
