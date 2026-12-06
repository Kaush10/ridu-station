public struct StationLiveMemo<Key: Equatable, Value> {
    private var entry: (key: Key, value: Value)?
    public private(set) var buildCount = 0

    public init() {}

    public mutating func value(for key: Key, build: () throws -> Value) rethrows -> Value {
        if let entry, entry.key == key {
            return entry.value
        }
        let value = try build()
        entry = (key, value)
        buildCount += 1
        return value
    }
}
