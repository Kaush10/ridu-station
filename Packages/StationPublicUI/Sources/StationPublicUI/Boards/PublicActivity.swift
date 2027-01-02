import Foundation
import StationCore

public struct PublicActivity: Hashable, Sendable {
    public enum State: Hashable, Sendable {
        case unobserved
        case noEngagement
        case partial
        case full
    }

    public enum Milestone: Hashable, Sendable {
        case build(agent: AgentID, name: String?, at: Date)
        case pull(PullRecord)

        public var name: String? {
            switch self {
            case .build(_, let name, _): name
            case .pull(let record): record.name
            }
        }

        public var at: Date {
            switch self {
            case .build(_, _, let at): at
            case .pull(let record): record.time
            }
        }
    }

    public struct Day: Hashable, Sendable {
        public let day: GameDay
        public let state: State
        public let engagement: TodaySnapshot.Meter?
        public let milestones: [Milestone]
        public let isToday: Bool
    }

    public let today: GameDay
    public let archiveStart: GameDay?
    public let streak: Int
    public let activeDays: Int
    public let days: Int
    public let milestones: Int

    private let matrix: PlayActivityMatrix
    private let uid: GameUID
    private let milestonesByDay: [GameDay: [Milestone]]

    /// Exact bidirectional pull-window boundaries within `today` across which `PublicActivity` stays invariant.
    struct PullWindow: Equatable, Sendable {
        let oldestIncludedSRank: Date?
        let newestIncludedSRank: Date?
        let latestExpiredSRank: Date?
        let earliestFutureSRank: Date?
    }

    @MainActor final class Memo {
        private struct Key: Equatable {
            let uid: GameUID
            let today: GameDay
            let region: ServerRegion
            let activity: PlayActivityMatrix
            let builds: BuildSnapshotHistory
            let pulls: PullHistoryStore
            let catalog: PublicCatalog
        }

        private var cached: (key: Key, window: PullWindow, value: PublicActivity)?

        func isValid(for inputs: PublicInputs, uid: GameUID) -> Bool {
            guard let cached else { return false }
            let today = inputs.clock.day(containing: inputs.now)
            let key = Key(uid: uid, today: today, region: inputs.region, activity: inputs.archive.activity,
                          builds: inputs.archive.builds, pulls: inputs.archive.pulls, catalog: inputs.catalog)
            guard cached.key == key else { return false }
            return Self.windowMatches(cached.window, now: inputs.now, region: inputs.region)
        }

        private static func windowMatches(_ window: PullWindow, now: Date, region: ServerRegion) -> Bool {
            let futureOK = window.earliestFutureSRank.map { now < $0 } ?? true
            guard futureOK else { return false }
            let newestOK = window.newestIncludedSRank.map { $0 <= now } ?? true
            guard newestOK else { return false }
            if window.oldestIncludedSRank == nil && window.latestExpiredSRank == nil {
                return true
            }
            let earliest = EventsBoard.calendar(for: region).date(byAdding: .month, value: -6, to: now)
            let oldestOK = window.oldestIncludedSRank.map { oldest in
                earliest.map { $0 <= oldest } ?? false
            } ?? true
            let expiredOK = window.latestExpiredSRank.map { expired in
                earliest.map { expired < $0 } ?? false
            } ?? true
            return oldestOK && expiredOK
        }

        func value(for inputs: PublicInputs, uid: GameUID) -> PublicActivity {
            let today = inputs.clock.day(containing: inputs.now)
            let key = Key(uid: uid, today: today, region: inputs.region, activity: inputs.archive.activity,
                          builds: inputs.archive.builds, pulls: inputs.archive.pulls, catalog: inputs.catalog)
            if let cached, cached.key == key, Self.windowMatches(cached.window, now: inputs.now, region: inputs.region) {
                return cached.value
            }
            let (built, window) = PublicActivity.makeWithWindow(inputs, uid: uid)
            cached = (key, window, built)
            return built
        }
    }

    init(_ inputs: PublicInputs, uid: GameUID) {
        self = Self.makeWithWindow(inputs, uid: uid).0
    }

    private static func makeWithWindow(_ inputs: PublicInputs, uid: GameUID) -> (PublicActivity, PullWindow) {
        let clock = inputs.clock
        let today = clock.day(containing: inputs.now)
        let matrix = inputs.archive.activity
        let observedStart = matrix.firstObservedDay(of: uid)
        var byDay: [GameDay: [Milestone]] = [:]
        for agent in inputs.archive.builds.agents(for: uid) {
            for snapshot in inputs.archive.builds.snapshots(of: agent, for: uid).dropFirst() {
                let day = clock.day(containing: snapshot.takenAt)
                guard let observedStart, day >= observedStart, day <= today else { continue }
                byDay[day, default: []].append(.build(agent: agent, name: inputs.catalog.agent(agent)?.name, at: snapshot.takenAt))
            }
        }
        let calendar = EventsBoard.calendar(for: inputs.region)
        var oldestIncludedSRank: Date?
        var newestIncludedSRank: Date?
        var latestExpiredSRank: Date?
        var earliestFutureSRank: Date?
        if let earliest = calendar.date(byAdding: .month, value: -6, to: inputs.now) {
            for pull in inputs.archive.pulls.history(of: uid).records where pull.rarity == .s {
                if pull.time > inputs.now {
                    if earliestFutureSRank == nil || pull.time < earliestFutureSRank! {
                        earliestFutureSRank = pull.time
                    }
                } else if pull.time >= earliest {
                    if oldestIncludedSRank == nil || pull.time < oldestIncludedSRank! {
                        oldestIncludedSRank = pull.time
                    }
                    if newestIncludedSRank == nil || pull.time > newestIncludedSRank! {
                        newestIncludedSRank = pull.time
                    }
                    byDay[clock.day(containing: pull.time), default: []].append(.pull(pull))
                } else if latestExpiredSRank == nil || pull.time > latestExpiredSRank! {
                    latestExpiredSRank = pull.time
                }
            }
        }
        let milestonesByDay = byDay.mapValues { $0.sorted { $0.at < $1.at } }
        let archiveStart = [observedStart, byDay.keys.min()].compactMap { $0 }.min()
        let milestones = byDay.values.reduce(0) { $0 + $1.count }
        let streak: Int
        let activeDays: Int
        let days: Int
        if let start = archiveStart, start <= today {
            let summary = matrix.summary(of: uid, from: start, through: today)
            streak = summary.currentStreak
            activeDays = summary.activeDays
            days = summary.days
        } else {
            streak = 0
            activeDays = 0
            days = 0
        }
        let activity = PublicActivity(today: today, archiveStart: archiveStart, streak: streak, activeDays: activeDays,
                                      days: days, milestones: milestones, matrix: matrix, uid: uid,
                                      milestonesByDay: milestonesByDay)
        return (activity, PullWindow(oldestIncludedSRank: oldestIncludedSRank, newestIncludedSRank: newestIncludedSRank,
                                     latestExpiredSRank: latestExpiredSRank, earliestFutureSRank: earliestFutureSRank))
    }

    private init(today: GameDay, archiveStart: GameDay?, streak: Int, activeDays: Int, days: Int, milestones: Int,
                 matrix: PlayActivityMatrix, uid: GameUID, milestonesByDay: [GameDay: [Milestone]]) {
        self.today = today
        self.archiveStart = archiveStart
        self.streak = streak
        self.activeDays = activeDays
        self.days = days
        self.milestones = milestones
        self.matrix = matrix
        self.uid = uid
        self.milestonesByDay = milestonesByDay
    }

    public var isDayOne: Bool { archiveStart == today }

    /// The grid's days: whole weeks from Monday `count - 1` weeks back through today.
    public func weeks(_ count: Int) -> [Day] {
        let first = GameWeek(containing: today).monday.adding(days: -7 * max(0, count - 1))
        return matrix.cells(of: uid, from: first, through: today).map(day)
    }

    /// The last `count` game days through today, oldest first.
    public func recent(_ count: Int) -> [Day] {
        matrix.cells(of: uid, from: today.adding(days: -max(0, count - 1)), through: today).map(day)
    }

    public func day(_ day: GameDay) -> Day {
        matrix.cells(of: uid, from: day, through: day).first.map(self.day)
            ?? Day(day: day, state: .unobserved, engagement: nil, milestones: [], isToday: day == today)
    }

    private func day(_ cell: PlayActivityMatrix.Cell) -> Day {
        let state: State = switch cell.state {
        case .unobserved: .unobserved
        case .noEngagement: .noEngagement
        case .active: .partial
        case .dailiesComplete: .full
        }
        return Day(day: cell.day, state: state, engagement: cell.peakEngagement,
                   milestones: milestonesByDay[cell.day] ?? [], isToday: cell.day == today)
    }
}
