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

    init(_ inputs: PublicInputs, uid: GameUID) {
        let clock = inputs.clock
        let today = clock.day(containing: inputs.now)
        self.today = today
        matrix = inputs.archive.activity
        self.uid = uid
        let observedStart = matrix.firstObservedDay(of: uid)
        var byDay: [GameDay: [Milestone]] = [:]
        for agent in inputs.archive.builds.agents(for: uid) {
            for snapshot in inputs.archive.builds.snapshots(of: agent, for: uid).dropFirst() {
                let day = clock.day(containing: snapshot.takenAt)
                guard let observedStart, day >= observedStart, day <= today else { continue }
                byDay[day, default: []].append(.build(agent: agent, name: inputs.catalog.agent(agent)?.name, at: snapshot.takenAt))
            }
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = inputs.region.timeZone
        if let earliest = calendar.date(byAdding: .month, value: -6, to: inputs.now) {
            for pull in inputs.archive.pulls.history(of: uid).records
                where pull.rarity == .s && pull.time >= earliest && pull.time <= inputs.now {
                byDay[clock.day(containing: pull.time), default: []].append(.pull(pull))
            }
        }
        milestonesByDay = byDay.mapValues { $0.sorted { $0.at < $1.at } }
        archiveStart = [observedStart, byDay.keys.min()].compactMap { $0 }.min()
        milestones = byDay.values.reduce(0) { $0 + $1.count }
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
