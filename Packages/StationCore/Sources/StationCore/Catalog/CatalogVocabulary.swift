extension KeyedDecodingContainer {
    func knownValue<T: RawRepresentable>(_ type: T.Type, forKey key: Key) throws -> T? where T.RawValue == String {
        try decodeIfPresent(String.self, forKey: key).flatMap(T.init(rawValue:))
    }

    func knownSet<T: RawRepresentable & Hashable>(_ type: T.Type, forKey key: Key) throws -> Set<T>
    where T.RawValue == String {
        Set(try decodeIfPresent([String].self, forKey: key)?.compactMap(T.init(rawValue:)) ?? [])
    }
}
