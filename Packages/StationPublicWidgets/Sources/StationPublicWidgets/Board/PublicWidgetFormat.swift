import Foundation
import StationCore

nonisolated struct PublicWidgetFormat {
    private static let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
    private static let weekdays = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]

    private let calendar: Calendar

    init(zone: TimeZone = NSTimeZone.default) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        self.calendar = calendar
    }

    func time(_ date: Date, meridiem: Bool = true) -> String {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        let hour = parts.hour ?? 0, minute = parts.minute ?? 0
        let clock = "\(hour % 12 == 0 ? 12 : hour % 12):\(minute < 10 ? "0" : "")\(minute)"
        return meridiem ? "\(clock) \(hour < 12 ? "AM" : "PM")" : clock
    }

    func weekday(_ date: Date) -> String {
        Self.weekdays[(calendar.component(.weekday, from: date) + 5) % 7]
    }

    func weekdayTime(_ date: Date) -> String { "\(weekday(date)) \(time(date))" }

    func weekdayMonthDay(_ date: Date) -> String {
        let parts = calendar.dateComponents([.month, .day], from: date)
        return "\(weekday(date)) \(Self.months[(parts.month ?? 1) - 1]) \(parts.day ?? 1)"
    }

    static func month(of day: GameDay) -> String { months[day.month - 1] }

    /// The minute a window closes on, as the app's reset lines read it: one ending 3:59:59 closes at 4:00 AM.
    static func closing(_ end: Date) -> Date {
        Date(timeIntervalSinceReferenceDate: (end.timeIntervalSinceReferenceDate / 60).rounded(.up) * 60)
    }

    /// Inside a day this counts whole hours, then minutes in the last one: a timeline steps no more often than that.
    static func span(_ interval: TimeInterval, spaced: Bool = false) -> String {
        let gap = spaced ? " " : ""
        guard interval >= 86_400 else {
            let left = closesIn(interval)
            return "\(left.value)\(gap)\(left.unit)"
        }
        let hours = Int(interval) / 3600
        return "\(hours / 24)\(gap)d \(hours % 24)\(gap)h"
    }

    static func closesIn(_ interval: TimeInterval) -> (value: String, unit: String) {
        let minutes = max(0, Int((interval / 60).rounded(.up)))
        if minutes < 60 { return ("\(minutes)", "m") }
        let hours = Int((interval / 3600).rounded(.up))
        return hours <= 24 ? ("\(hours)", "h") : ("\(Int(interval) / 86_400)", "d")
    }

    static func ticker(_ interval: TimeInterval) -> String {
        let seconds = max(0, Int(interval.rounded(.up)))
        let minutes = seconds / 60 % 60, hours = seconds / 3600
        let tail = "\(seconds % 60 < 10 ? "0" : "")\(seconds % 60)"
        return hours > 0 ? "\(hours):\(minutes < 10 ? "0" : "")\(minutes):\(tail)" : "\(minutes):\(tail)"
    }

    static func number(_ value: Int) -> String {
        value.formatted(.number.locale(Locale(identifier: "en_US")))
    }

    static func name(of drop: EventKind.DoubleDrop) -> String {
        switch drop {
        case .areaPatrol: "Area Patrol"
        case .combatSimulation: "Combat Simulation"
        case .routineCleanup: "Routine Cleanup"
        }
    }

    static func maskedUID(_ uid: GameUID) -> String {
        let digits = uid.rawValue
        guard digits.count > 6 else { return digits }
        return "\(digits.prefix(4))····\(digits.suffix(2))"
    }
}
