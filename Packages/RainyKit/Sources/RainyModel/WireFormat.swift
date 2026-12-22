import Foundation

// How the server's JSON maps to these models.
//
// The app and the server are updated separately, so an answer stays readable when a field is missing: numbers become 0,
// texts "", flags false and lists []. Only an entity's own `id` is required. The overloads below do that for every
// model of this module: its synthesized `Decodable` conformances pick them over the standard library's methods.
//
// Two values the server writes for "none" become `nil`: 0 as a time, and "" as an id.

extension KeyedDecodingContainer {
    func decode(_ type: Bool.Type, forKey key: Key) throws -> Bool {
        try decodeIfPresent(type, forKey: key) ?? false
    }

    func decode(_ type: Int.Type, forKey key: Key) throws -> Int {
        try decodeIfPresent(type, forKey: key) ?? 0
    }

    func decode(_ type: Int64.Type, forKey key: Key) throws -> Int64 {
        try decodeIfPresent(type, forKey: key) ?? 0
    }

    func decode(_ type: Double.Type, forKey key: Key) throws -> Double {
        try decodeIfPresent(type, forKey: key) ?? 0
    }

    func decode(_ type: String.Type, forKey key: Key) throws -> String {
        try decodeIfPresent(type, forKey: key) ?? ""
    }

    func decode<Element: Decodable>(_ type: [Element].Type, forKey key: Key) throws -> [Element] {
        try decodeIfPresent(type, forKey: key) ?? []
    }

    func decode<Code: OpenCode>(_ type: Code.Type, forKey key: Key) throws -> Code {
        Code(rawValue: try decodeIfPresent(String.self, forKey: key) ?? "")
    }

    /// Times are milliseconds since 1970.
    func decodeIfPresent(_ type: Date.Type, forKey key: Key) throws -> Date? {
        guard let milliseconds = try decodeIfPresent(Int64.self, forKey: key), milliseconds != 0 else { return nil }
        return Date(millisecondsSince1970: milliseconds)
    }

    func decodeIfPresent<Entity>(_ type: EntityID<Entity>.Type, forKey key: Key) throws -> EntityID<Entity>? {
        guard let rawValue = try decodeIfPresent(String.self, forKey: key), !rawValue.isEmpty else { return nil }
        return EntityID(rawValue)
    }
}

extension KeyedEncodingContainer {
    mutating func encodeIfPresent(_ value: Date?, forKey key: Key) throws {
        guard let value else { return }
        try encode(value.millisecondsSince1970, forKey: key)
    }
}

extension Date {
    public init(millisecondsSince1970 milliseconds: Int64) {
        self.init(timeIntervalSince1970: Double(milliseconds) / 1000)
    }

    public var millisecondsSince1970: Int64 {
        Int64((timeIntervalSince1970 * 1000).rounded())
    }
}

/// A code the server may add values to. An unknown one is kept as it is instead of failing the whole answer.
public protocol OpenCode: RawRepresentable, Hashable, Codable, Sendable where RawValue == String {
    init(rawValue: String)
}
