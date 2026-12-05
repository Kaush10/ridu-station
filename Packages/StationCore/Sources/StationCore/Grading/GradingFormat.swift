import Foundation

public enum GradingFormat {
    public static func oneDecimal(_ value: Double) -> String {
        let tenths = (value * 10).rounded(.toNearestOrAwayFromZero)
        return String(format: "%.1f", tenths == 0 ? 0 : tenths / 10)
    }

    public static func signedOneDecimal(_ value: Double) -> String {
        let tenths = (value * 10).rounded(.toNearestOrAwayFromZero)
        return tenths > 0 ? "+" + oneDecimal(value) : oneDecimal(value)
    }

    public static func whole(_ value: Double) -> String {
        String(Int(value.rounded(.toNearestOrAwayFromZero)))
    }
}
