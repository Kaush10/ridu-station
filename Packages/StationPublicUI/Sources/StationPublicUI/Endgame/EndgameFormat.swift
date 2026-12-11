import Foundation
import StationCore

struct EndgameFormat {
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

    static func topPercent(_ basisPoints: Int) -> String {
        (Double(basisPoints) / 100).formatted(.number.precision(.fractionLength(0...1)).locale(locale)) + "%"
    }

    static func clear(_ seconds: Int) -> String {
        "\(seconds / 60):\(String(format: "%02d", seconds % 60))"
    }

    static func span(_ interval: TimeInterval) -> (value: [String], units: [String]) {
        let seconds = max(0, interval)
        if seconds >= 86_400 {
            let hours = Int(seconds) / 3600
            return (["\(hours / 24)", "\(hours % 24)"], ["d", "h"])
        }
        if seconds >= 3600 { return (["\(Int((seconds / 3600).rounded(.up)))"], ["h"]) }
        return (["\(max(1, Int((seconds / 60).rounded(.up))))"], ["m"])
    }

    static func spanText(_ interval: TimeInterval) -> String {
        let span = span(interval)
        return zip(span.value, span.units).map { $0 + $1 }.joined(separator: " ")
    }

    func day(_ date: Date) -> String { string(date, "MMM d") }

    func weekdayDay(_ date: Date) -> String { string(date, "EEE d") }

    func weekday(_ date: Date) -> String { string(date, "EEE") }

    func monthCaps(_ date: Date) -> String { string(date, "MMM").uppercased() }

    func dayCaps(_ date: Date) -> (month: String, day: String) { (string(date, "MMM").uppercased(), string(date, "d")) }

    func time(_ date: Date) -> String { string(date, "h:mm a") }

    func weekdayTime(_ date: Date) -> String { string(date, "EEE h:mm a") }

    func weekdayDayTime(_ date: Date) -> String { "\(string(date, "EEE MMM d")), \(time(date))" }

    func longDay(_ date: Date) -> String { string(date, "EEE MMM d") }

    func dayMonth(_ date: Date) -> String { string(date, "d MMM") }

    func dayMonthClock(_ date: Date) -> String { string(date, "d MMM, HH:mm") }

    func range(_ opens: Date, _ closes: Date) -> String {
        "\(day(opens)) – \(day(closes.addingTimeInterval(-1)))"
    }

    func compactRange(_ opens: Date, _ closes: Date) -> String {
        let last = closes.addingTimeInterval(-1)
        return "\(day(opens)) – \(sameMonth(opens, last) ? string(last, "d") : day(last))"
    }

    func shelfRange(_ opens: Date, _ closes: Date) -> String {
        let last = closes.addingTimeInterval(-1)
        return "\(day(opens))–\(sameMonth(opens, last) ? string(last, "d") : day(last))"
    }

    func trophyRange(_ opens: Date, _ closes: Date) -> String {
        let last = closes.addingTimeInterval(-1)
        return "\(day(opens)) – \(day(last)), \(string(last, "yyyy"))".uppercased()
    }

    func reset(_ closes: Date) -> String {
        time(Date(timeIntervalSinceReferenceDate: (closes.timeIntervalSinceReferenceDate / 60).rounded(.up) * 60))
    }

    func resetCaption(_ closes: Date) -> String {
        let rounded = Date(timeIntervalSinceReferenceDate: (closes.timeIntervalSinceReferenceDate / 60).rounded(.up) * 60)
        return "TO \(string(rounded, "EEE").uppercased()) \(string(rounded, "h:mm"))"
    }

    static func clockDigits(_ interval: TimeInterval) -> String {
        let seconds = max(0, Int(interval))
        if seconds >= 86_400 {
            let totalHours = seconds / 3600
            let days = totalHours / 24
            let hours = totalHours % 24
            return "\(days)D \(hours)H"
        }
        let totalMinutes = max(1, Int((max(0, interval) / 60).rounded(.up)))
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        return String(format: "%02d:%02d", hours, minutes)
    }

    func serverLine(_ region: ServerRegion, resetsAt closes: Date?) -> String {
        let hours = region.utcOffsetSeconds / 3600
        let offset = hours < 0 ? "UTC\u{2212}\(-hours)" : "UTC+\(hours)"
        let server = "\(EventsFormat.regionName(region)) server"
        guard let closes else { return server }
        return "\(server) · resets \(reset(closes)) (\(offset))"
    }

    func sameMonth(_ first: Date, _ second: Date) -> Bool {
        calendar.dateComponents([.year, .month], from: first) == calendar.dateComponents([.year, .month], from: second)
    }

    var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        calendar.locale = Self.locale
        return calendar
    }

    private func string(_ date: Date, _ format: String) -> String {
        CachedFormatters.shared.date(date, format: format, locale: Self.locale, timeZone: timeZone)
    }
}

extension ShiyuCycle.Rating {
    var title: String { rawValue }
}

extension EndgameArchiveRow.Mark {
    var label: String {
        switch self {
        case .rating(let rating): rating.rawValue
        case .frontier(let frontier): "\(frontier)/\(ShiyuCycle.frontierCount)"
        case .stars(let stars): "\(stars)"
        }
    }
}

extension EndgameMode {
    var title: String {
        switch self {
        case .shiyu: "Shiyu Defense"
        case .assault: "Deadly Assault"
        }
    }
}
