import Foundation

extension KeyedDecodingContainer {
    func knownValue<T: RawRepresentable>(_ type: T.Type, forKey key: Key) throws -> T? where T.RawValue == String {
        try decodeIfPresent(String.self, forKey: key).flatMap(T.init(rawValue:))
    }

    func knownSet<T: RawRepresentable & Hashable>(_ type: T.Type, forKey key: Key) throws -> Set<T>
    where T.RawValue == String {
        Set(try decodeIfPresent([String].self, forKey: key)?.compactMap(T.init(rawValue:)) ?? [])
    }

    func knownArray<T: RawRepresentable>(_ type: T.Type, forKey key: Key) throws -> [T] where T.RawValue == String {
        try decodeIfPresent([String].self, forKey: key)?.compactMap(T.init(rawValue:)) ?? []
    }

    /// Decodes a JSON array while dropping individual elements that fail to decode (for example, items introducing
    /// unrecognized future patch values). A structural type mismatch on the key itself still throws.
    func lossyArray<T: Decodable>(_ type: T.Type, forKey key: Key) throws -> [T] {
        guard contains(key) else { return [] }
        if try decodeNil(forKey: key) { return [] }
        var unkeyed = try nestedUnkeyedContainer(forKey: key)
        return unkeyed.decodeLossyElements(of: T.self)
    }

    func lossyArrayIfPresent<T: Decodable>(_ type: T.Type, forKey key: Key) throws -> [T]? {
        guard contains(key) else { return nil }
        if try decodeNil(forKey: key) { return nil }
        var unkeyed = try nestedUnkeyedContainer(forKey: key)
        return unkeyed.decodeLossyElements(of: T.self)
    }
}

extension UnkeyedDecodingContainer {
    mutating func decodeLossyElements<T: Decodable>(of type: T.Type) -> [T] {
        var values: [T] = []
        if let count { values.reserveCapacity(count) }
        while !isAtEnd {
            if let decoded = try? decode(T.self) {
                values.append(decoded)
            } else {
                _ = try? decode(DiscardableJSONValue.self)
            }
        }
        return values
    }
}

struct DiscardableJSONValue: Decodable {
    init(from decoder: Decoder) throws {
        if let single = try? decoder.singleValueContainer(), single.decodeNil() {
            return
        }
        if var unkeyed = try? decoder.unkeyedContainer() {
            while !unkeyed.isAtEnd {
                _ = try? unkeyed.decode(Self.self)
            }
            return
        }
        if let keyed = try? decoder.container(keyedBy: StringCodingKey.self) {
            for key in keyed.allKeys {
                _ = try? keyed.decode(Self.self, forKey: key)
            }
            return
        }
    }
}

public enum CatalogFreshness: Sendable {
    /// Generous ceiling above `max(now, current)` that rejects far-future timestamp poisoning
    /// while remaining resilient to skewed device clocks.
    public static let defaultMaxFutureSkew: TimeInterval = 5 * 365 * 86_400

    static func validate(remote: Date, current: Date?, now: Date,
                         maxFutureSkew: TimeInterval = defaultMaxFutureSkew) throws(CatalogError) {
        if let current, remote < current {
            throw .stale(remote: remote, current: current)
        }
        let anchor = current.map { max(now, $0) } ?? now
        if remote > anchor.addingTimeInterval(maxFutureSkew) {
            throw .malformed
        }
    }
}
