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
            case let meter? where meter.max > 0 && meter.current >= meter.max: self = .dailiesComplete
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
    private var backfills: [GameUID: PlayActivityBackfill]?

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
        cell(of: uid, on: day).state
    }

    static let maxSpanDays = 3_660

    public func cells(of uid: GameUID, from first: GameDay, through last: GameDay) -> [Cell] {
        guard first <= last else { return [] }
        let (diff, overflow) = last.index.subtractingReportingOverflow(first.index)
        let startIndex = (overflow || diff >= Self.maxSpanDays) ? last.index - (Self.maxSpanDays - 1) : first.index
        return (startIndex...last.index).map { cell(of: uid, on: GameDay(index: $0)) }
    }

    private func cell(of uid: GameUID, on day: GameDay) -> Cell {
        let peak = peaks[uid]?[day]
        let state = if peak != nil { DayState(peak: peak) } else { backfills?[uid]?.days[day]?.state ?? .unobserved }
        return Cell(day: day, state: state, peakEngagement: peak)
    }

    public func firstObservedDay(of uid: GameUID) -> GameDay? {
        [peaks[uid]?.keys.min(), backfills?[uid]?.days.keys.min()].compactMap { $0 }.min()
    }

    public func needsBackfill(for uid: GameUID) -> Bool {
        (backfills?[uid]?.completedVersion ?? 0) < PlayActivityBackfill.version
    }

    public mutating func mergeBackfill(_ backfill: PlayActivityBackfill, for uid: GameUID) {
        guard !backfill.days.isEmpty || backfill.completedVersion != nil else { return }
        let merged = backfills?[uid].map { $0.merging(backfill) } ?? backfill
        if backfills == nil { backfills = [:] }
        backfills?[uid] = merged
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
        for (uid, history) in other.backfills ?? [:] { merged.mergeBackfill(history, for: uid) }
        return merged
    }

    private static func outranks(_ seen: TodaySnapshot.Meter, _ kept: TodaySnapshot.Meter) -> Bool {
        (seen.current, seen.max) > (kept.current, kept.max)
    }
}
