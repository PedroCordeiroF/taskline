import Foundation

public typealias JSONObject = [String: JSONValue]

/// JSON genérico: usado em alterações parciais (PATCH) e em propostas.
public enum JSONValue: Codable, Hashable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object(JSONObject)

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() {
            self = .null
        } else if let v = try? c.decode(Bool.self) {
            self = .bool(v)
        } else if let v = try? c.decode(Double.self) {
            self = .number(v)
        } else if let v = try? c.decode(String.self) {
            self = .string(v)
        } else if let v = try? c.decode([JSONValue].self) {
            self = .array(v)
        } else {
            self = .object(try c.decode(JSONObject.self))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let v): try c.encode(v)
        case .number(let v):
            if v == v.rounded(), abs(v) < 1e15 { try c.encode(Int(v)) } else { try c.encode(v) }
        case .string(let v): try c.encode(v)
        case .array(let v): try c.encode(v)
        case .object(let v): try c.encode(v)
        }
    }

    public var stringValue: String? {
        if case .string(let v) = self { return v }
        return nil
    }
    public var intValue: Int? {
        if case .number(let v) = self { return Int(v) }
        return nil
    }

    public static func text(_ value: String?) -> JSONValue { value.map { .string($0) } ?? .null }
    public static func int(_ value: Int?) -> JSONValue { value.map { .number(Double($0)) } ?? .null }
    public static func date(_ value: Date?) -> JSONValue { value.map { .string(TLJSON.string(from: $0)) } ?? .null }
    public static func day(_ value: Day?) -> JSONValue { text(value?.value) }
    public static func uuid(_ value: UUID?) -> JSONValue { text(value?.uuidString.lowercased()) }
}

/// Um só codificador para banco, arquivo local e testes.
public enum TLJSON {
    public static func string(from date: Date) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.string(from: date)
    }

    /// Aceita o que o Postgres devolve, com qualquer número de casas nos segundos.
    public static func date(from text: String) -> Date? {
        var value = text.replacingOccurrences(of: " ", with: "T")
        var fraction = 0.0
        if let dot = value.firstIndex(of: ".") {
            var end = value.index(after: dot)
            while end < value.endIndex, value[end].isNumber { end = value.index(after: end) }
            fraction = Double("0" + value[dot..<end]) ?? 0
            value.removeSubrange(dot..<end)
        }
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: value)?.addingTimeInterval(fraction)
    }

    public static var encoder: JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .custom { date, encoder in
            var c = encoder.singleValueContainer()
            try c.encode(TLJSON.string(from: date))
        }
        e.outputFormatting = [.sortedKeys]
        return e
    }

    public static var decoder: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { decoder in
            let c = try decoder.singleValueContainer()
            let text = try c.decode(String.self)
            guard let date = TLJSON.date(from: text) else {
                throw DecodingError.dataCorruptedError(in: c, debugDescription: "data inválida: \(text)")
            }
            return date
        }
        return d
    }

    public static func object<T: Encodable>(_ value: T) throws -> JSONObject {
        try decoder.decode(JSONObject.self, from: encoder.encode(value))
    }

    public static func value<T: Decodable>(_ type: T.Type, from object: JSONObject) throws -> T {
        try decoder.decode(T.self, from: encoder.encode(object))
    }
}
