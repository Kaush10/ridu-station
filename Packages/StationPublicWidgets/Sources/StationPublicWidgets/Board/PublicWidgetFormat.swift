import StationCore

nonisolated enum PublicWidgetFormat {
    static func maskedUID(_ uid: GameUID) -> String {
        let digits = uid.rawValue
        guard digits.count > 6 else { return digits }
        return "\(digits.prefix(4))····\(digits.suffix(2))"
    }
}
