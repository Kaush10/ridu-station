import Foundation

public struct PlayActivityMatrix: Hashable, Codable, Sendable {
    public enum DayState: String, Hashable, Codable, Sendable {
        case unobserved
        case noEngagement
        case active
        case dailiesComplete

        init(peak: TodaySnapshot.Meter?) {
            switch peak {
            case nil: self = .unobserved
            case let meter? where meter.current <= 0: self = .noEngagement
            case let meter? where meter.current >= meter.max: self = .dailiesComplete
            case _?: self = .active
            }
        }

        public var isActive: Bool { self == .active || self == .dailiesComplete }
    }

    public struct Cell: Hashable, Sendable {
        public let day: GameDay
        public let state: DayState
        public let peakEngagement: TodaySnapshot.Meter?
    }

    public struct Summary: Hashable, Sendable {
        public let days: Int
        public let observedDays: Int
        public let unobservedDays: Int
        public let activeDays: Int
        public let dailiesCompleteDays: Int
        public let currentStreak: Int
        public let longestStreak: Int

        public var displayText: String {
            "\(activeDays) active of \(observedDays) observed days · \(unobservedDays) unobserved"
        }
    }

    private var peaks: [GameUID: [GameDay: TodaySnapshot.Meter]]

    public init() {
        peaks = [:]
    }

    mutating func record(_ snapshot: TodaySnapshot, clock: GameClock) {
        let day = clock.day(containing: snapshot.readAt)
        let seen = snapshot.engagement
        guard peaks[snapshot.uid]?[day].map({ Self.outranks(seen, $0) }) ?? true else { return }
        peaks[snapshot.uid, default: [:]][day] = seen
    }

    public func state(of uid: GameUID, on day: GameDay) -> DayState {
        DayState(peak: peaks[uid]?[day])
    }

    public func cells(of uid: GameUID, from first: GameDay, through last: GameDay) -> [Cell] {
        guard first <= last else { return [] }
        return (first.index...last.index).map { index in
            let day = GameDay(index: index)
            let peak = peaks[uid]?[day]
            return Cell(day: day, state: DayState(peak: peak), peakEngagement: peak)
        }
    }

    public func firstObservedDay(of uid: GameUID) -> GameDay? {
        peaks[uid]?.keys.min()
    }

    public func summary(of uid: GameUID, from first: GameDay, through last: GameDay) -> Summary {
        let states = cells(of: uid, from: first, through: last).map(\.state)
        var longest = 0
        var run = 0
        for state in states {
            run = state.isActive ? run + 1 : 0
            longest = max(longest, run)
        }
        let settled = states.last?.isActive == true ? states : states.dropLast()
        let current = settled.reversed().prefix { $0.isActive }.count
        let observed = states.filter { $0 != .unobserved }.count
        return Summary(days: states.count, observedDays: observed, unobservedDays: states.count - observed,
                       activeDays: states.filter(\.isActive).count,
                       dailiesCompleteDays: states.filter { $0 == .dailiesComplete }.count,
                       currentStreak: current, longestStreak: longest)
    }

    func merging(_ other: PlayActivityMatrix) -> PlayActivityMatrix {
        var merged = self
        for (uid, days) in other.peaks {
            merged.peaks[uid, default: [:]].merge(days) { local, incoming in
                Self.outranks(incoming, local) ? incoming : local
            }
        }
        return merged
    }

    private static func outranks(_ seen: TodaySnapshot.Meter, _ kept: TodaySnapshot.Meter) -> Bool {
        (seen.current, seen.max) > (kept.current, kept.max)
    }
}
