import Foundation
import StationCore

struct EventsFormat {
    struct Part: Hashable {
        let value: String
        let unit: String
    }

    let zone: TimeZone
    let utcOffsetSeconds: Int

    init(region: ServerRegion) {
        zone = region.timeZone
        utcOffsetSeconds = region.utcOffsetSeconds
    }

    private static let shortMonths = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
    private static let shortMonthsUpper = ["JAN", "FEB", "MAR", "APR", "MAY", "JUN", "JUL", "AUG", "SEP", "OCT", "NOV", "DEC"]
    private static let shortWeekdays = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]

    func day(_ date: Date) -> String {
        let p = EndgameFormat.civilParts(date, utcOffsetSeconds: utcOffsetSeconds)
        return "\(Self.shortMonths[p.month - 1]) \(p.day)"
    }

    func weekdayDay(_ date: Date) -> String {
        let p = EndgameFormat.civilParts(date, utcOffsetSeconds: utcOffsetSeconds)
        return "\(Self.shortWeekdays[p.weekday]) \(Self.shortMonths[p.month - 1]) \(p.day)"
    }

    func time(_ date: Date) -> String {
        let p = EndgameFormat.civilParts(date, utcOffsetSeconds: utcOffsetSeconds)
        let h12 = p.hour % 12 == 0 ? 12 : p.hour % 12
        let ampm = p.hour < 12 ? "AM" : "PM"
        return p.minute < 10 ? "\(h12):0\(p.minute) \(ampm)" : "\(h12):\(p.minute) \(ampm)"
    }

    func weekdayTime(_ date: Date) -> String {
        let p = EndgameFormat.civilParts(date, utcOffsetSeconds: utcOffsetSeconds)
        let h12 = p.hour % 12 == 0 ? 12 : p.hour % 12
        let ampm = p.hour < 12 ? "AM" : "PM"
        let min = p.minute < 10 ? "0\(p.minute)" : "\(p.minute)"
        return "\(Self.shortWeekdays[p.weekday]) \(h12):\(min) \(ampm)"
    }

    func dayOfMonth(_ date: Date) -> String {
        "\(EndgameFormat.civilParts(date, utcOffsetSeconds: utcOffsetSeconds).day)"
    }

    func weekday(_ date: Date) -> String {
        Self.shortWeekdays[EndgameFormat.civilParts(date, utcOffsetSeconds: utcOffsetSeconds).weekday]
    }

    func dayCaps(_ date: Date) -> String {
        let p = EndgameFormat.civilParts(date, utcOffsetSeconds: utcOffsetSeconds)
        return "\(Self.shortMonthsUpper[p.month - 1]) \(p.day)"
    }

    func month(_ date: Date) -> Int {
        EndgameFormat.civilParts(date, utcOffsetSeconds: utcOffsetSeconds).month
    }

    func startOfDay(_ date: Date) -> Date {
        let localSeconds = Int64(floor(date.timeIntervalSince1970)) &+ Int64(utcOffsetSeconds)
        let days = localSeconds >= 0 ? localSeconds / 86_400 : (localSeconds &- 86_399) / 86_400
        return Date(timeIntervalSince1970: Double(days &* 86_400 &- Int64(utcOffsetSeconds)))
    }

    nonisolated static let locale = Locale(identifier: "en_US")

    static func countdown(_ interval: TimeInterval) -> [Part] {
        let minutes = max(0, Int(interval) / 60)
        let days = minutes / 1440, hours = minutes % 1440 / 60, mins = minutes % 60
        if days > 0 { return [Part(value: "\(days)", unit: "d"), Part(value: "\(hours)", unit: "h")] }
        if hours > 0 { return [Part(value: "\(hours)", unit: "h"), Part(value: "\(mins)", unit: "m")] }
        return [Part(value: "\(mins)", unit: "m")]
    }

    static func remaining(_ interval: TimeInterval) -> Part {
        countdown(interval)[0]
    }

    static func seconds(_ interval: TimeInterval) -> String {
        let seconds = max(0, Int(interval.rounded(.up)))
        let secs = seconds % 60
        return secs < 10 ? "\(seconds / 60):0\(secs)" : "\(seconds / 60):\(secs)"
    }

    static func length(_ interval: DateInterval) -> String {
        let days = Int((interval.duration / 86_400).rounded())
        if days == 7 { return "one week" }
        return days == 1 ? "1 day" : "\(days) days"
    }

    static func reward(_ reward: PublicReward) -> String {
        let name = shortNames[reward.name] ?? reward.name
        guard let count = reward.count else { return name }
        return "\(TodayFormat.number(count)) \(count == 1 ? name : plural(name))"
    }

    static func rewards(_ rewards: [PublicReward]) -> String {
        rewards.map(reward).joined(separator: " · ")
    }

    static func number(_ count: Int) -> String {
        TodayFormat.number(count)
    }

    static func polychromes(_ count: Int) -> String {
        "\(number(count)) \(count == 1 ? "Polychrome" : "Polychromes")"
    }

    static func polychromeTotal(_ rewards: [String]) -> Int? {
        let totals = rewards.compactMap { text -> Int? in
            let parts = text.split(separator: " ", maxSplits: 1)
            guard parts.count == 2, parts[1].hasPrefix("Polychrome") else { return nil }
            return Int(parts[0].replacingOccurrences(of: ",", with: ""))
        }
        return totals.isEmpty ? nil : totals.reduce(0, +)
    }

    private static let shortNames = ["Bangboo Algorithm Module": "Bangboo module", "W-Engine Energy Module": "W-Engine module"]

    private static func plural(_ name: String) -> String {
        if name.hasSuffix("y"), !name.hasSuffix("ey") { return name.dropLast() + "ies" }
        return name.hasSuffix("s") ? name : name + "s"
    }

    static func shortName(_ name: String) -> String {
        guard let colon = name.firstIndex(of: ":") else { return name }
        let rest = name[name.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        return rest.isEmpty ? name : rest
    }

    static func capsuleName(_ name: String) -> String {
        let words = shortName(name).split(separator: " ")
        guard words.count > 2 else { return words.joined(separator: " ") }
        let tail = words.suffix(2)
        guard tail.first?.first?.isLowercase == true else { return tail.joined(separator: " ") }
        return words.count == 3 ? words.joined(separator: " ") : String(words[0])
    }

    static func maskedUID(_ uid: GameUID) -> String {
        let raw = uid.rawValue
        guard raw.count > 6 else { return raw }
        return "\(raw.prefix(4))····\(raw.suffix(2))"
    }

    static func regionName(_ region: ServerRegion) -> String {
        switch region {
        case .america: "America"
        case .europe: "Europe"
        case .asia: "Asia"
        case .twHKMO: "TW, HK, MO"
        }
    }

    static func uidLine(_ uid: GameUID?, region: ServerRegion) -> String {
        guard let uid else { return regionName(region) }
        return "UID \(maskedUID(uid)) · \(regionName(region))"
    }
}
