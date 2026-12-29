import Foundation
import StationCore
import Synchronization

public struct SidebarBattery: Equatable, Sendable {
    public enum State: Equatable, Sendable {
        case green, amber, cobalt, crimson

        public var usesBackupIcon: Bool { self == .cobalt || self == .crimson }
        public var usesAccentTiming: Bool { self != .green }
    }

    public enum Timing: Equatable, Sendable {
        case forecast(Date)
        case countdown(TimeInterval)
        case full(TimeInterval?)
        case text(String)

        private struct FormatKey: Hashable, Sendable {
            let locale: Locale
            let timeZone: TimeZone
        }

        private static let timeStyleCache = Mutex<[FormatKey: Date.FormatStyle]>([:])

        private static func timeStyle(locale: Locale, timeZone: TimeZone) -> Date.FormatStyle {
            let key = FormatKey(locale: locale, timeZone: timeZone)
            if let cached = timeStyleCache.withLock({ $0[key] }) { return cached }
            let style = Date.FormatStyle(locale: locale, timeZone: timeZone).hour().minute()
            timeStyleCache.withLock { cache in
                if cache.count >= 16 { cache.removeAll(keepingCapacity: true) }
                cache[key] = style
            }
            return style
        }

        public func text(locale: Locale, timeZone: TimeZone) -> String {
            switch self {
            case .forecast(let date):
                let style = Self.timeStyle(locale: locale, timeZone: timeZone)
                return "Full \(date.formatted(style))"
            case .countdown(let remaining):
                let minutes = max(1, Int((max(0, remaining) / 60).rounded(.up)))
                return "Full in \(Self.span(minutes: minutes, dropMinutesAt: .max))"
            case .full(.some(let elapsed)):
                let minutes = Int(max(0, elapsed) / 60)
                guard minutes > 0 else { return "Full" }
                return "Full \(Self.span(minutes: minutes, dropMinutesAt: 48 * 60))"
            case .full(.none):
                return "Full"
            case .text(let value):
                return value
            }
        }

        private static func span(minutes: Int, dropMinutesAt: Int) -> String {
            let hours = minutes / 60, remainder = minutes % 60
            if hours == 0 { return "\(remainder)m" }
            if remainder == 0 || minutes >= dropMinutesAt { return "\(hours)h" }
            return "\(hours)h \(remainder)m"
        }
    }

    public let state: State
    public let current: Int
    public let maximum: Int
    public let estimate: Int?
    public let timing: Timing

    public init(
        state: State,
        current: Int,
        maximum: Int,
        estimate: Int? = nil,
        timing: Timing
    ) {
        self.state = state
        self.maximum = max(1, maximum)
        self.current = max(0, min(self.maximum, current))
        self.estimate = estimate
        self.timing = timing
    }

    public init(
        current: Int,
        maximum: Int = 240,
        fullAt: Date?,
        observedFullAt: Date? = nil,
        backupEstimate: Int? = nil,
        now: Date
    ) {
        let clampedMaximum = max(1, maximum)
        let clampedCurrent = max(0, min(clampedMaximum, current))
        if clampedCurrent >= clampedMaximum {
            let elapsed = observedFullAt.map { max(0, now.timeIntervalSince($0)) }
            let resolvedState: State = elapsed.map { $0 > 48 * 3600 } == true ? .crimson : .cobalt
            self.init(
                state: resolvedState,
                current: clampedCurrent,
                maximum: clampedMaximum,
                estimate: backupEstimate,
                timing: .full(elapsed)
            )
        } else if let fullAt {
            let remaining = max(0, fullAt.timeIntervalSince(now))
            let resolvedState: State = clampedCurrent >= 200 || remaining < 4 * 3600 ? .amber : .green
            self.init(
                state: resolvedState,
                current: clampedCurrent,
                maximum: clampedMaximum,
                estimate: nil,
                timing: resolvedState == .amber ? .countdown(remaining) : .forecast(fullAt)
            )
        } else {
            let resolvedState: State = clampedCurrent >= 200 ? .amber : .green
            self.init(
                state: resolvedState,
                current: clampedCurrent,
                maximum: clampedMaximum,
                estimate: nil,
                timing: .text("")
            )
        }
    }

    public init(_ reading: BatteryReading, now: Date) {
        let battery = reading.estimated(at: now)
        self.init(
            current: battery.current,
            maximum: battery.max,
            fullAt: battery.fullAt,
            observedFullAt: battery.observedFullAt,
            backupEstimate: battery.backupEstimate(at: now)?.gainedSinceCap,
            now: now
        )
    }

    public var chambers: [Double] {
        let units = Double(current) * 4 / Double(max(1, maximum))
        return (0..<4).map { min(1, max(0, units - Double($0))) }
    }

    public var estimateDetail: String? {
        guard let estimate, estimate > 0 else { return nil }
        return "+\(estimate) est."
    }

    public var countDetail: String {
        if let estimateDetail { return " · \(estimateDetail)" }
        return state.usesBackupIcon ? "" : " / \(maximum)"
    }
}
