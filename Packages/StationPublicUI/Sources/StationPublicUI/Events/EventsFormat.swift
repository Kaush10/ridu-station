import Foundation
import StationCore

struct EventsFormat {
    struct Part: Hashable {
        let value: String
        let unit: String
    }

    let zone: TimeZone

    init(region: ServerRegion) {
        zone = region.timeZone
    }

    func day(_ date: Date) -> String {
        string(date, "\(month: .abbreviated) \(day: .defaultDigits)")
    }

    func weekdayDay(_ date: Date) -> String {
        string(date, "\(weekday: .abbreviated) \(month: .abbreviated) \(day: .defaultDigits)")
    }

    func time(_ date: Date) -> String {
        string(date, "\(hour: .defaultDigits(clock: .twelveHour, hourCycle: .oneBased)):\(minute: .twoDigits) \(dayPeriod: .standard(.abbreviated))")
    }

    func weekdayTime(_ date: Date) -> String {
        "\(weekday(date)) \(time(date))"
    }

    func dayOfMonth(_ date: Date) -> String {
        string(date, "\(day: .defaultDigits)")
    }

    func weekday(_ date: Date) -> String {
        string(date, "\(weekday: .abbreviated)")
    }

    func dayCaps(_ date: Date) -> String {
        day(date).uppercased()
    }

    func month(_ date: Date) -> Int {
        calendar.component(.month, from: date)
    }

    func startOfDay(_ date: Date) -> Date {
        calendar.startOfDay(for: date)
    }

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar
    }

    private func string(_ date: Date, _ format: Date.FormatString) -> String {
        date.formatted(Date.VerbatimFormatStyle(format: format, locale: Self.locale, timeZone: zone, calendar: calendar))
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
        return "\(seconds / 60):\(String(format: "%02d", seconds % 60))"
    }

    static func length(_ interval: DateInterval) -> String {
        let days = Int((interval.duration / 86_400).rounded())
        if days == 7 { return "one week" }
        return days == 1 ? "1 day" : "\(days) days"
    }

    static func reward(_ reward: PublicReward) -> String {
        let name = shortNames[reward.name] ?? reward.name
        guard let count = reward.count else { return name }
        return "\(count.formatted(.number.locale(locale))) \(count == 1 ? name : plural(name))"
    }

    static func rewards(_ rewards: [PublicReward]) -> String {
        rewards.map(reward).joined(separator: " · ")
    }

    static func number(_ count: Int) -> String {
        count.formatted(.number.locale(locale))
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
