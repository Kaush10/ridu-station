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
        public let secondsSinceEpoch: Int

        public init?(year: Int, month: Int, day: Int, hour: Int, minute: Int, second: Int) {
            guard let date = GameDay(year: year, month: month, day: day),
                  (0...23).contains(hour), (0...59).contains(minute), (0...59).contains(second)
            else { return nil }
            secondsSinceEpoch = date.index * 86_400 + hour * 3600 + minute * 60 + second
        }

        public init?(_ text: String) {
            let parts = text.split(whereSeparator: { "-T :".contains($0) }).map { Int($0) }
            guard parts.count == 6, let year = parts[0], let month = parts[1], let day = parts[2],
                  let hour = parts[3], let minute = parts[4], let second = parts[5]
            else { return nil }
            self.init(year: year, month: month, day: day, hour: hour, minute: minute, second: second)
        }

        public var day: GameDay { GameDay(index: Int((Double(secondsSinceEpoch) / 86_400).rounded(.down))) }

        public var secondOfDay: Int { secondsSinceEpoch - day.index * 86_400 }

        public func instant(atUTCOffset offsetSeconds: Int) -> Date {
            Date(timeIntervalSince1970: Double(secondsSinceEpoch - offsetSeconds))
        }

        public static func < (lhs: WallClock, rhs: WallClock) -> Bool { lhs.secondsSinceEpoch < rhs.secondsSinceEpoch }

        public var description: String {
            let second = secondOfDay
            return "\(day) " + String(format: "%02d:%02d:%02d", second / 3600, second % 3600 / 60, second % 60)
        }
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
