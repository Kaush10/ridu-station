import Foundation
import StationCore

struct PullsFormat: Hashable, Sendable {
    let timeZone: TimeZone

    init(region: ServerRegion) {
        timeZone = region.timeZone
    }

    static let locale = Locale(identifier: "en_US")

    static func number(_ value: Int) -> String {
        value.formatted(.number.locale(locale))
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

    static func decimal(_ value: Double) -> String { String(format: "%.1f", locale: locale, value) }

    static func age(since date: Date, now: Date) -> String {
        let seconds = now.timeIntervalSince(date)
        if seconds < 60 { return "just now" }
        return span(seconds) + " ago"
    }

    func timestamp(_ date: Date) -> String { string(date, "MMM d, yyyy · h:mm a") }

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

    static func spanParts(_ interval: TimeInterval) -> [(value: String, unit: String)] {
        let seconds = max(0, interval)
        let hours = Int(seconds) / 3600
        if hours >= 24 { return [("\(hours / 24)", "d"), ("\(hours % 24)", "h")] }
        if hours >= 1 { return [("\(hours)", "h")] }
        return [("\(max(1, Int((seconds / 60).rounded(.up))))", "m")]
    }

    func day(_ date: Date) -> String { string(date, "MMM d") }

    func day(_ day: GameDay) -> String {
        string(Date(timeIntervalSince1970: Double(day.index * 86_400 + 12 * 3600)), "MMM d", zone: .gmt)
    }

    func dayCaps(_ day: GameDay) -> String { self.day(day).uppercased() }

    func monthYear(_ date: Date) -> String { string(date, "MMM yyyy") }

    func weekdayDay(_ date: Date) -> String { string(date, "EEE MMM d") }

    func monthDayCaps(_ date: Date) -> (day: String, year: String) {
        (string(date, "MMM d").uppercased(), string(date, "yyyy"))
    }

    private func string(_ date: Date, _ format: String, zone: TimeZone? = nil) -> String {
        CachedFormatters.shared.date(date, format: format, locale: Self.locale, timeZone: zone ?? timeZone)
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

    /// What a pull on the channel gets you: Agent, W-Engine, Bangboo.
    var pullsKind: String { self == .exclusive ? "Agent" : pullsTitle }

    static let pullsOrder: [SignalChannel] = [.exclusive, .wEngine, .bangboo, .stable]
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
    var pullsKey: String {
        switch self {
        case .f2p: "F2P"
        case .interKnotPass: "+Pass"
        case .passAndCityFund: "+Fund"
        }
    }

    var pullsTitle: String {
        switch self {
        case .f2p: "F2P plan"
        case .interKnotPass: "Inter-Knot Pass plan"
        case .passAndCityFund: "Pass and City Fund plan"
        }
    }
}
