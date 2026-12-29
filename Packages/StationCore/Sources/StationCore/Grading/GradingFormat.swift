import Foundation

public enum GradingFormat {
    public static func oneDecimal(_ value: Double) -> String {
        guard value.isFinite else { return "0.0" }
        // Weighted roll sums can land just below an exact half-tenth in binary floating point.
        let scaled = abs(value) * 10 + 1e-9
        guard scaled.isFinite else { return String(format: "%.1f", value) }
        let tenths = scaled.rounded(.toNearestOrAwayFromZero)
        if tenths == 0 { return "0.0" }
        // At 2^49 the spacing between Doubles exceeds a tenth. Preserve the rounded Double's printed value there.
        if tenths < 0x1p49 * 10 {
            let total = Int64(tenths)
            let whole = total / 10
            let frac = total % 10
            return value < 0 ? "-\(whole).\(frac)" : "\(whole).\(frac)"
        }
        let rounded = value < 0 ? -tenths / 10 : tenths / 10
        return String(format: "%.1f", rounded)
    }

    public static func signedOneDecimal(_ value: Double) -> String {
        guard value.isFinite else { return "0.0" }
        let formatted = oneDecimal(value)
        return value > 0 && formatted != "0.0" ? "+" + formatted : formatted
    }

    public static func whole(_ value: Double) -> String {
        guard value.isFinite else { return "0" }
        let rounded = value.rounded(.toNearestOrAwayFromZero)
        if rounded <= Double(Int.min) { return String(Int.min) }
        if rounded >= Double(Int.max) { return String(Int.max) }
        return String(Int(rounded))
    }
}
