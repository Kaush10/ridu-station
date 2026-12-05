nonisolated public enum LipTone: String, CaseIterable, Hashable, Sendable {
    case green, amber, cobalt, crimson, unlit

    public static let red = Self.crimson
}

nonisolated public enum LipVerdict {
    public static func resolve(battery: BatteryChamberReading.State?, closingSoon: Bool) -> LipTone {
        switch (battery, closingSoon) {
        case (.crimson, _): .crimson
        case (.amber, _), (_, true): .amber
        case (.cobalt, false): .cobalt
        case (.green, false): .green
        case (nil, false): .unlit
        }
    }
}
