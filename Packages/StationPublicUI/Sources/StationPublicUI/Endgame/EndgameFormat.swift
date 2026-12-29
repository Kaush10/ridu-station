import Foundation
import StationCore
import Synchronization

struct EndgameFormat: Equatable {
    let timeZone: TimeZone
    let utcOffsetSeconds: Int

    init(region: ServerRegion) {
        timeZone = region.timeZone
        utcOffsetSeconds = region.utcOffsetSeconds
    }

    nonisolated static let locale = Locale(identifier: "en_US")
    nonisolated private static let shortMonths = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
    nonisolated private static let shortMonthsUpper = ["JAN", "FEB", "MAR", "APR", "MAY", "JUN", "JUL", "AUG", "SEP", "OCT", "NOV", "DEC"]
    nonisolated private static let shortWeekdays = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
    nonisolated private static let shortWeekdaysUpper = ["SUN", "MON", "TUE", "WED", "THU", "FRI", "SAT"]
    nonisolated private static let cachedCalendars = Mutex<[TimeZone: Calendar]>([:])

    nonisolated static func calendar(for timeZone: TimeZone) -> Calendar {
        cachedCalendars.withLock { cache in
            if let existing = cache[timeZone] { return existing }
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = timeZone
            calendar.locale = locale
            cache[timeZone] = calendar
            return calendar
        }
    }

    struct CivilParts {
        let year: Int
        let month: Int
        let day: Int
        let weekday: Int
        let hour: Int
        let minute: Int
    }

    nonisolated static func civilParts(_ date: Date, in timeZone: TimeZone) -> CivilParts {
        civilParts(date, utcOffsetSeconds: timeZone.secondsFromGMT(for: date))
    }

    nonisolated static func civilParts(_ date: Date, utcOffsetSeconds: Int) -> CivilParts {
        let localSeconds = Int64(floor(date.timeIntervalSince1970)) &+ Int64(utcOffsetSeconds)
        let days = localSeconds >= 0 ? localSeconds / 86_400 : (localSeconds &- 86_399) / 86_400
        let secOfDay = Int(localSeconds &- days &* 86_400)
        // 1970-01-01 was Thursday (4); normalize modulo 7 into 0 (Sun) ... 6 (Sat).
        let weekday = Int(((days % 7) &+ 11) % 7)
        let z = days &+ 719_468
        let era = (z >= 0 ? z : z &- 146_096) / 146_097
        let doe = z &- era &* 146_097
        let yoe = (doe &- doe / 1460 &+ doe / 36_524 &- doe / 146_096) / 365
        let y = yoe &+ era &* 400
        let doy = doe &- (365 &* yoe &+ yoe / 4 &- yoe / 100)
        let mp = (5 &* doy &+ 2) / 153
        let d = Int(doy &- (153 &* mp &+ 2) / 5 &+ 1)
        let m = Int(mp &+ (mp < 10 ? 3 : -9))
        let year = Int(y &+ (m <= 2 ? 1 : 0))
        return CivilParts(year: year, month: m, day: d, weekday: weekday, hour: secOfDay / 3600, minute: (secOfDay % 3600) / 60)
    }

    static func number(_ value: Int) -> String {
        TodayFormat.number(value)
    }

    static func signed(_ value: Int) -> String {
        value < 0 ? "\u{2212}\(number(-value))" : "+\(number(value))"
    }

    static func topPercent(_ basisPoints: Int) -> String {
        (Double(basisPoints) / 100).formatted(.number.precision(.fractionLength(0...1)).locale(locale)) + "%"
    }

    static func clear(_ seconds: Int) -> String {
        let mins = seconds / 60
        let secs = seconds % 60
        if secs >= 0 && secs < 10 {
            return "\(mins):0\(secs)"
        }
        if secs >= 10 {
            return "\(mins):\(secs)"
        }
        return "\(mins):\(String(format: "%02d", secs))"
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

    func day(_ date: Date) -> String {
        let p = Self.civilParts(date, utcOffsetSeconds: utcOffsetSeconds)
        return "\(Self.shortMonths[p.month - 1]) \(p.day)"
    }

    func weekdayDay(_ date: Date) -> String {
        let p = Self.civilParts(date, utcOffsetSeconds: utcOffsetSeconds)
        return "\(Self.shortWeekdays[p.weekday]) \(p.day)"
    }

    func weekday(_ date: Date) -> String {
        Self.shortWeekdays[Self.civilParts(date, utcOffsetSeconds: utcOffsetSeconds).weekday]
    }

    func monthCaps(_ date: Date) -> String {
        Self.shortMonthsUpper[Self.civilParts(date, utcOffsetSeconds: utcOffsetSeconds).month - 1]
    }

    func dayCaps(_ date: Date) -> (month: String, day: String) {
        let p = Self.civilParts(date, utcOffsetSeconds: utcOffsetSeconds)
        return (Self.shortMonthsUpper[p.month - 1], "\(p.day)")
    }

    func time(_ date: Date) -> String {
        let p = Self.civilParts(date, utcOffsetSeconds: utcOffsetSeconds)
        let h12 = p.hour % 12 == 0 ? 12 : p.hour % 12
        let ampm = p.hour < 12 ? "AM" : "PM"
        return p.minute < 10 ? "\(h12):0\(p.minute) \(ampm)" : "\(h12):\(p.minute) \(ampm)"
    }

    func weekdayTime(_ date: Date) -> String {
        let p = Self.civilParts(date, utcOffsetSeconds: utcOffsetSeconds)
        let h12 = p.hour % 12 == 0 ? 12 : p.hour % 12
        let ampm = p.hour < 12 ? "AM" : "PM"
        let min = p.minute < 10 ? "0\(p.minute)" : "\(p.minute)"
        return "\(Self.shortWeekdays[p.weekday]) \(h12):\(min) \(ampm)"
    }

    func weekdayDayTime(_ date: Date) -> String {
        let p = Self.civilParts(date, utcOffsetSeconds: utcOffsetSeconds)
        let h12 = p.hour % 12 == 0 ? 12 : p.hour % 12
        let ampm = p.hour < 12 ? "AM" : "PM"
        let min = p.minute < 10 ? "0\(p.minute)" : "\(p.minute)"
        return "\(Self.shortWeekdays[p.weekday]) \(Self.shortMonths[p.month - 1]) \(p.day), \(h12):\(min) \(ampm)"
    }

    func longDay(_ date: Date) -> String {
        let p = Self.civilParts(date, utcOffsetSeconds: utcOffsetSeconds)
        return "\(Self.shortWeekdays[p.weekday]) \(Self.shortMonths[p.month - 1]) \(p.day)"
    }

    func dayMonth(_ date: Date) -> String {
        let p = Self.civilParts(date, utcOffsetSeconds: utcOffsetSeconds)
        return "\(p.day) \(Self.shortMonths[p.month - 1])"
    }

    func dayMonthClock(_ date: Date) -> String {
        let p = Self.civilParts(date, utcOffsetSeconds: utcOffsetSeconds)
        let h = p.hour < 10 ? "0\(p.hour)" : "\(p.hour)"
        let m = p.minute < 10 ? "0\(p.minute)" : "\(p.minute)"
        return "\(p.day) \(Self.shortMonths[p.month - 1]), \(h):\(m)"
    }

    func range(_ opens: Date, _ closes: Date) -> String {
        "\(day(opens)) – \(day(closes.addingTimeInterval(-1)))"
    }

    func compactRange(_ opens: Date, _ closes: Date) -> String {
        let last = closes.addingTimeInterval(-1)
        let a = Self.civilParts(opens, utcOffsetSeconds: utcOffsetSeconds)
        let b = Self.civilParts(last, utcOffsetSeconds: utcOffsetSeconds)
        let start = "\(Self.shortMonths[a.month - 1]) \(a.day)"
        return a.year == b.year && a.month == b.month ? "\(start) – \(b.day)" : "\(start) – \(Self.shortMonths[b.month - 1]) \(b.day)"
    }

    func shelfRange(_ opens: Date, _ closes: Date) -> String {
        let last = closes.addingTimeInterval(-1)
        let a = Self.civilParts(opens, utcOffsetSeconds: utcOffsetSeconds)
        let b = Self.civilParts(last, utcOffsetSeconds: utcOffsetSeconds)
        let start = "\(Self.shortMonths[a.month - 1]) \(a.day)"
        return a.year == b.year && a.month == b.month ? "\(start)–\(b.day)" : "\(start)–\(Self.shortMonths[b.month - 1]) \(b.day)"
    }

    func trophyRange(_ opens: Date, _ closes: Date) -> String {
        let last = closes.addingTimeInterval(-1)
        let a = Self.civilParts(opens, utcOffsetSeconds: utcOffsetSeconds)
        let b = Self.civilParts(last, utcOffsetSeconds: utcOffsetSeconds)
        let year = b.year >= 1000 ? "\(b.year)" : String(format: "%04d", b.year)
        return "\(Self.shortMonthsUpper[a.month - 1]) \(a.day) – \(Self.shortMonthsUpper[b.month - 1]) \(b.day), \(year)"
    }

    func reset(_ closes: Date) -> String {
        time(Date(timeIntervalSinceReferenceDate: (closes.timeIntervalSinceReferenceDate / 60).rounded(.up) * 60))
    }

    func resetCaption(_ closes: Date) -> String {
        let rounded = Date(timeIntervalSinceReferenceDate: (closes.timeIntervalSinceReferenceDate / 60).rounded(.up) * 60)
        let p = Self.civilParts(rounded, utcOffsetSeconds: utcOffsetSeconds)
        let h12 = p.hour % 12 == 0 ? 12 : p.hour % 12
        let min = p.minute < 10 ? "0\(p.minute)" : "\(p.minute)"
        return "TO \(Self.shortWeekdaysUpper[p.weekday]) \(h12):\(min)"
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
        let a = Self.civilParts(first, utcOffsetSeconds: utcOffsetSeconds)
        let b = Self.civilParts(second, utcOffsetSeconds: utcOffsetSeconds)
        return a.year == b.year && a.month == b.month
    }

    var calendar: Calendar {
        Self.calendar(for: timeZone)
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
