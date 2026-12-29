import Foundation
import StationCore

struct PullsFormat: Hashable, Sendable {
    let timeZone: TimeZone
    let utcOffsetSeconds: Int

    init(region: ServerRegion) {
        timeZone = region.timeZone
        utcOffsetSeconds = region.utcOffsetSeconds
    }

    static let locale = Locale(identifier: "en_US")
    private static let shortMonths = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
    private static let shortMonthsUpper = ["JAN", "FEB", "MAR", "APR", "MAY", "JUN", "JUL", "AUG", "SEP", "OCT", "NOV", "DEC"]
    private static let shortWeekdays = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]

    static func number(_ value: Int) -> String {
        TodayFormat.number(value)
    }

    static func signed(_ value: Int) -> String {
        value < 0 ? "\u{2212}\(number(-value))" : "+\(number(value))"
    }

    static func percent(_ probability: Double) -> Int {
        let percent = Int((probability * 100).rounded())
        return percent == 100 && probability < 1 - 1e-9 ? 99 : percent
    }

    static func odds(_ probability: Double) -> String {
        let percent = probability >= 1 - 1e-9 ? 100 : min(99.9, probability * 100)
        return "\(decimal(percent))%"
    }

    static func decimal(_ value: Double) -> String {
        guard value.isFinite, abs(value) < 1e14 else {
            return String(format: "%.1f", locale: locale, value)
        }
        let roundedTenths = (value * 10).rounded(.toNearestOrEven)
        let negative = value.sign == .minus
        let mag = UInt64(abs(roundedTenths))
        let whole = mag / 10
        let frac = mag % 10
        return negative ? "-\(whole).\(frac)" : "\(whole).\(frac)"
    }

    static func age(since date: Date, now: Date) -> String {
        let seconds = now.timeIntervalSince(date)
        if seconds < 60 { return "just now" }
        return span(seconds) + " ago"
    }

    func timestamp(_ date: Date) -> String {
        let p = EndgameFormat.civilParts(date, utcOffsetSeconds: utcOffsetSeconds)
        let h12 = p.hour % 12 == 0 ? 12 : p.hour % 12
        let ampm = p.hour < 12 ? "AM" : "PM"
        let mm = p.minute < 10 ? "0\(p.minute)" : "\(p.minute)"
        return "\(Self.shortMonths[p.month - 1]) \(p.day), \(p.year) · \(h12):\(mm) \(ampm)"
    }

    static func ordinal(_ value: Int) -> (number: String, suffix: String) {
        let tens = value % 100, ones = value % 10
        let suffix = (11...13).contains(tens) ? "th" : ones == 1 ? "st" : ones == 2 ? "nd" : ones == 3 ? "rd" : "th"
        return ("\(value)", suffix)
    }

    static func span(_ interval: TimeInterval) -> String {
        let seconds = max(0, interval)
        if seconds >= 48 * 3600 {
            let hours = Int(seconds) / 3600
            return "\(hours / 24)d \(hours % 24)h"
        }
        if seconds >= 3600 { return "\(Int(seconds) / 3600) h" }
        return "\(max(1, Int((seconds / 60).rounded(.up)))) m"
    }

    func day(_ date: Date) -> String {
        let p = EndgameFormat.civilParts(date, utcOffsetSeconds: utcOffsetSeconds)
        return "\(Self.shortMonths[p.month - 1]) \(p.day)"
    }

    func day(_ day: GameDay) -> String {
        "\(Self.shortMonths[day.month - 1]) \(day.day)"
    }

    func dayCaps(_ day: GameDay) -> String {
        "\(Self.shortMonthsUpper[day.month - 1]) \(day.day)"
    }

    func monthYear(_ date: Date) -> String {
        let p = EndgameFormat.civilParts(date, utcOffsetSeconds: utcOffsetSeconds)
        return "\(Self.shortMonths[p.month - 1]) \(p.year)"
    }

    func weekdayDay(_ date: Date) -> String {
        let p = EndgameFormat.civilParts(date, utcOffsetSeconds: utcOffsetSeconds)
        return "\(Self.shortWeekdays[p.weekday]) \(Self.shortMonths[p.month - 1]) \(p.day)"
    }
}

extension SignalChannel {
    var pullsTitle: String {
        switch self {
        case .exclusive: "Exclusive"
        case .wEngine: "W-Engine"
        case .bangboo: "Bangboo"
        case .stable: "Stable"
        }
    }
}

extension ServerRegion {
    var pullsTitle: String {
        switch self {
        case .america: "America"
        case .europe: "Europe"
        case .asia: "Asia"
        case .twHKMO: "TW, HK, MO"
        }
    }
}

extension PatchIncomeCalculator.Plan {
    var pullsTitle: String {
        switch self {
        case .f2p: "F2P plan"
        case .interKnotPass: "Inter-Knot Pass plan"
        case .passAndCityFund: "Pass and City Fund plan"
        }
    }
}
