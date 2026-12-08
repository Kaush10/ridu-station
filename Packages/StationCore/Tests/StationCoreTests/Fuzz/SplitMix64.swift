import Foundation

struct SplitMix64 {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func nextUInt64() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    mutating func nextUnitDouble() -> Double {
        Double(nextUInt64() >> 11) * (1.0 / Double(UInt64(1) << 53))
    }

    mutating func index(_ count: Int) -> Int { Int(nextUInt64() % UInt64(count)) }

    mutating func truncated(_ bytes: Data) -> [Data] {
        // Exclude trailing whitespace, which can be removed without corrupting JSON.
        guard let end = bytes.lastIndex(where: { ![9, 10, 13, 32].contains($0) }) else { return [Data()] }
        return [Data(), bytes.prefix(end)] + (0..<6).map { _ in Data(bytes.prefix(index(end + 1))) }
    }
}

extension SplitMix64 {
    /// Replace a value inside a valid payload. Sorting keys keeps the chosen path reproducible.
    mutating func mutations(of bytes: Data, payload: String) throws -> [Data] {
        var root = try JSONSerialization.jsonObject(with: bytes) as? [String: Any] ?? [:]
        guard let source = root[payload] else { throw CocoaError(.coderValueNotFound) }
        let replacements: [Any] = [NSNull(), [], [:], false, Int.min, Int.max, -1, 1e300,
                                   "", "NaN", "-Infinity", String(repeating: "界", count: 4096)]
        return try replacements.map { value in
            root[payload] = replacingOneValue(in: source, with: value)
            return try JSONSerialization.data(withJSONObject: root, options: .sortedKeys)
        }
    }

    private mutating func replacingOneValue(in node: Any, with value: Any) -> Any {
        if var object = node as? [String: Any], !object.isEmpty {
            let key = object.keys.sorted()[index(object.count)]
            if let child = object[key] { object[key] = replacingOneValue(in: child, with: value) }
            return object
        }
        if var array = node as? [Any], !array.isEmpty {
            let i = index(array.count)
            array[i] = replacingOneValue(in: array[i], with: value)
            return array
        }
        return value
    }
}
