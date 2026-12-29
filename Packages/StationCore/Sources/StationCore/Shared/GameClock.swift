import Foundation

public struct GameClock: Hashable, Sendable {
    public static let resetHour = 4

    /// The four-digit civil years supported by GameDay and the archive format.
    static let supportedDays = GameDay(year: 1, month: 1, day: 1)!...GameDay(year: 9999, month: 12, day: 31)!
    static let supportedInstants: Range<Date> = {
        let start = Date(timeIntervalSince1970: Double(supportedDays.lowerBound.index * 86_400))
        return start..<Date(timeIntervalSince1970: Double((supportedDays.upperBound.index + 1) * 86_400))
    }()

    public let utcOffsetSeconds: Int

    public init(utcOffsetSeconds: Int) {
        self.utcOffsetSeconds = utcOffsetSeconds
    }

    public func day(containing instant: Date) -> GameDay {
        let shifted = instant.timeIntervalSince1970 + Double(utcOffsetSeconds) - Double(Self.resetHour * 3600)
        let days = (shifted / 86_400).rounded(.down)
        guard !days.isNaN else { return GameDay(index: 0) }
        let lower = Double(Self.supportedDays.lowerBound.index)
        let upper = Double(Self.supportedDays.upperBound.index)
        if days <= lower { return Self.supportedDays.lowerBound }
        if days >= upper { return Self.supportedDays.upperBound }
        return GameDay(index: Int(days))
    }

    public func start(of day: GameDay) -> Date {
        let seconds = Double(day.index) * 86_400 - Double(utcOffsetSeconds) + Double(Self.resetHour * 3600)
        return Date(timeIntervalSince1970: seconds)
    }

    public func nextDailyReset(after instant: Date) -> Date {
        start(of: day(containing: instant).adding(days: 1))
    }

    public func week(containing instant: Date) -> GameWeek {
        GameWeek(containing: day(containing: instant))
    }

    public func start(of week: GameWeek) -> Date {
        start(of: week.monday)
    }

    public func nextWeeklyReset(after instant: Date) -> Date {
        start(of: week(containing: instant).next)
    }
}

public struct GameDay: Hashable, Comparable, Sendable, CustomStringConvertible {
    public let index: Int

    public init(index: Int) {
        self.index = index
    }

    public init?(year: Int, month: Int, day: Int) {
        guard (1...9999).contains(year), (1...12).contains(month), (1...31).contains(day) else { return nil }
        let idx = Self.daysFromCivil(year: year, month: month, day: day)
        let civil = Self.civil(from: idx)
        guard civil.year == year, civil.month == month, civil.day == day else { return nil }
        self.index = idx
    }

    public var year: Int { Self.civil(from: index).year }
    public var month: Int { Self.civil(from: index).month }
    public var day: Int { Self.civil(from: index).day }

    public var weekdayFromMonday: Int { ((index % 7) + 10) % 7 }

    public func adding(days: Int) -> GameDay { GameDay(index: index + days) }

    public static func < (lhs: GameDay, rhs: GameDay) -> Bool { lhs.index < rhs.index }

    public var description: String {
        let (year, month, day) = Self.civil(from: index)
        guard (0...9999).contains(year), (0...99).contains(month), (0...99).contains(day) else {
            return String(format: "%04ld-%02d-%02d", year, month, day)
        }
        return String(unsafeUninitializedCapacity: 10) { buf in
            buf[0] = UInt8(48 &+ (year / 1000))
            buf[1] = UInt8(48 &+ ((year / 100) % 10))
            buf[2] = UInt8(48 &+ ((year / 10) % 10))
            buf[3] = UInt8(48 &+ (year % 10))
            buf[4] = 45 // '-'
            buf[5] = UInt8(48 &+ (month / 10))
            buf[6] = UInt8(48 &+ (month % 10))
            buf[7] = 45 // '-'
            buf[8] = UInt8(48 &+ (day / 10))
            buf[9] = UInt8(48 &+ (day % 10))
            return 10
        }
    }

    public init?(_ description: String) {
        let utf8 = description.utf8
        if utf8.count == 10 {
            let parsed: (Int, Int, Int)? = description.utf8.withContiguousStorageIfAvailable { b -> (Int, Int, Int)? in
                guard b[4] == 45, b[7] == 45 else { return nil }
                let y0 = b[0] &- 48, y1 = b[1] &- 48, y2 = b[2] &- 48, y3 = b[3] &- 48
                let m0 = b[5] &- 48, m1 = b[6] &- 48
                let d0 = b[8] &- 48, d1 = b[9] &- 48
                guard y0 <= 9, y1 <= 9, y2 <= 9, y3 <= 9,
                      m0 <= 9, m1 <= 9, d0 <= 9, d1 <= 9 else { return nil }
                let year = Int(y0) * 1000 &+ Int(y1) * 100 &+ Int(y2) * 10 &+ Int(y3)
                let month = Int(m0) * 10 &+ Int(m1)
                let day = Int(d0) * 10 &+ Int(d1)
                return (year, month, day)
            } ?? nil
            if let (year, month, day) = parsed {
                self.init(year: year, month: month, day: day)
                return
            }
        }
        let parts = description.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]) else {
            return nil
        }
        self.init(year: year, month: month, day: day)
    }

    private static func daysFromCivil(year: Int, month: Int, day: Int) -> Int {
        let y = month <= 2 ? year - 1 : year
        let era = y / 400
        let yearOfEra = y - era * 400
        let dayOfYear = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1
        let dayOfEra = yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear
        return era * 146_097 + dayOfEra - 719_468
    }

    private static func civil(from index: Int) -> (year: Int, month: Int, day: Int) {
        let daysPerEra = 146_097
        let (wholeEras, remainder) = index.quotientAndRemainder(dividingBy: daysPerEra)
        // Shift the remainder so adding the civil epoch also works at either Int limit.
        let shifted = remainder + 719_468
        let era = wholeEras + shifted / daysPerEra
        let dayOfEra = shifted % daysPerEra
        let yearOfEra = (dayOfEra - dayOfEra / 1460 + dayOfEra / 36_524 - dayOfEra / 146_096) / 365
        let dayOfYear = dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100)
        let mp = (5 * dayOfYear + 2) / 153
        let day = dayOfYear - (153 * mp + 2) / 5 + 1
        let month = mp < 10 ? mp + 3 : mp - 9
        return (yearOfEra + era * 400 + (month <= 2 ? 1 : 0), month, day)
    }
}

extension GameDay: Codable, CodingKeyRepresentable {
    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        guard let day = GameDay(raw) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Not a yyyy-MM-dd day"))
        }
        self = day
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(description)
    }

    public var codingKey: CodingKey { StringCodingKey(stringValue: description) }

    public init?<T: CodingKey>(codingKey: T) {
        self.init(codingKey.stringValue)
    }
}

public struct GameWeek: Hashable, Comparable, Codable, Sendable {
    public let monday: GameDay

    public init(containing day: GameDay) {
        monday = day.adding(days: -day.weekdayFromMonday)
    }

    private enum CodingKeys: String, CodingKey { case monday }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        monday = try c.decode(GameDay.self, forKey: .monday)
        guard monday.weekdayFromMonday == 0 else {
            throw DecodingError.dataCorruptedError(forKey: .monday, in: c, debugDescription: "Week must start on Monday")
        }
    }

    public var next: GameWeek { GameWeek(containing: monday.adding(days: 7)) }

    public var days: [GameDay] { (0..<7).map { monday.adding(days: $0) } }

    public static func < (lhs: GameWeek, rhs: GameWeek) -> Bool { lhs.monday < rhs.monday }
}
