import Foundation

public enum GradingFormat {
    public static func oneDecimal(_ value: Double) -> String {
        // Weighted roll sums can land just below an exact half-tenth in binary floating point.
        let tenths = (abs(value) * 10 + 1e-9).rounded(.toNearestOrAwayFromZero)
        let rounded = value < 0 ? -tenths / 10 : tenths / 10
        return String(format: "%.1f", tenths == 0 ? 0 : rounded)
    }

    public static func signedOneDecimal(_ value: Double) -> String {
        let formatted = oneDecimal(value)
        return value > 0 && formatted != "0.0" ? "+" + formatted : formatted
    }

    public static func whole(_ value: Double) -> String {
        String(Int(value.rounded(.toNearestOrAwayFromZero)))
    }
}
