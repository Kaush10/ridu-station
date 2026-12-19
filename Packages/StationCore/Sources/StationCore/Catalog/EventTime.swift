import Foundation

public enum EventTime: Hashable, Codable, Sendable {
    case instant(Date)
    case serverLocal(WallClock)

    public func instant(on region: ServerRegion) -> Date {
        switch self {
        case .instant(let date): date
        case .serverLocal(let wall): wall.instant(atUTCOffset: region.utcOffsetSeconds)
        }
    }

    public struct WallClock: Hashable, Comparable, Codable, Sendable, CustomStringConvertible {
        private static let supportedYears = 1...9999
        private static let supportedSecondsRange: ClosedRange<Int> = {
            guard let first = Self(year: supportedYears.lowerBound, month: 1, day: 1, hour: 0, minute: 0, second: 0),
                  let last = Self(year: supportedYears.upperBound, month: 12, day: 31, hour: 23, minute: 59, second: 59)
            else {
                preconditionFailure("EventTime.WallClock supportedYears bounds are invalid")
            }
            return first.secondsSinceEpoch...last.secondsSinceEpoch
        }()
        public let secondsSinceEpoch: Int

        public init?(year: Int, month: Int, day: Int, hour: Int, minute: Int, second: Int) {
            guard Self.supportedYears.contains(year), let date = GameDay(year: year, month: month, day: day),
                  (0...23).contains(hour), (0...59).contains(minute), (0...59).contains(second)
            else { return nil }
            secondsSinceEpoch = date.index * 86_400 + hour * 3600 + minute * 60 + second
        }

        public init?(_ text: String) {
            let parts = text.split(maxSplits: 1, whereSeparator: { $0 == "T" || $0 == " " })
            guard parts.count == 2, let day = GameDay(String(parts[0])) else { return nil }
            let clock = parts[1].split(separator: ":", omittingEmptySubsequences: false)
            guard clock.count == 3, clock.allSatisfy({ $0.allSatisfy { $0.isASCII && $0.isNumber } }),
                  let hour = Int(clock[0]), let minute = Int(clock[1]), let second = Int(clock[2])
            else { return nil }
            self.init(year: day.year, month: day.month, day: day.day, hour: hour, minute: minute, second: second)
        }

        public var day: GameDay {
            let (quotient, remainder) = secondsSinceEpoch.quotientAndRemainder(dividingBy: 86_400)
            return GameDay(index: remainder < 0 ? quotient - 1 : quotient)
        }

        public var secondOfDay: Int {
            let remainder = secondsSinceEpoch % 86_400
            return remainder < 0 ? remainder + 86_400 : remainder
        }

        public func instant(atUTCOffset offsetSeconds: Int) -> Date {
            Date(timeIntervalSince1970: Double(secondsSinceEpoch) - Double(offsetSeconds))
        }

        public static func < (lhs: WallClock, rhs: WallClock) -> Bool { lhs.secondsSinceEpoch < rhs.secondsSinceEpoch }

        public var description: String {
            let second = secondOfDay
            return "\(day) " + String(format: "%02d:%02d:%02d", second / 3600, second % 3600 / 60, second % 60)
        }
    }
}

extension EventTime.WallClock {
    private enum CodingKeys: String, CodingKey { case secondsSinceEpoch }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let seconds = try container.decode(Int.self, forKey: .secondsSinceEpoch)
        guard Self.supportedSecondsRange.contains(seconds) else {
            throw DecodingError.dataCorruptedError(forKey: .secondsSinceEpoch, in: container,
                                                   debugDescription: "Wall clock is outside the supported years")
        }
        secondsSinceEpoch = seconds
    }
}

public struct EventWindow: Hashable, Codable, Sendable {
    public enum Status: Hashable, Sendable {
        case upcoming
        case active
        case ended
    }

    public let start: EventTime
    public let end: EventTime

    public init?(start: EventTime, end: EventTime) {
        guard ServerRegion.allCases.allSatisfy({ start.instant(on: $0) < end.instant(on: $0) }) else { return nil }
        self.start = start
        self.end = end
    }

    public func interval(on region: ServerRegion) -> DateInterval {
        DateInterval(start: start.instant(on: region), end: end.instant(on: region))
    }

    public func status(at now: Date, on region: ServerRegion) -> Status {
        let interval = interval(on: region)
        if now < interval.start { return .upcoming }
        return now < interval.end ? .active : .ended
    }
}

extension EventWindow {
    private enum CodingKeys: String, CodingKey { case start, end }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let window = EventWindow(start: try c.decode(EventTime.self, forKey: .start),
                                       end: try c.decode(EventTime.self, forKey: .end))
        else { throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Ends before it starts")) }
        self = window
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(start, forKey: .start)
        try c.encode(end, forKey: .end)
    }
}
