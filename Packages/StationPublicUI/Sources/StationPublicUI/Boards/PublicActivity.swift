import Foundation
import StationCore

public struct PublicActivity: Hashable, Sendable {
    public enum State: Hashable, Sendable {
        case unobserved
        case noEngagement
        case partial
        case full
    }

    public struct Milestone: Hashable, Sendable {
        public let agent: AgentID
        public let name: String?
        public let at: Date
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
        archiveStart = matrix.firstObservedDay(of: uid)
        var byDay: [GameDay: [Milestone]] = [:]
        for agent in inputs.archive.builds.agents(for: uid) {
            for snapshot in inputs.archive.builds.snapshots(of: agent, for: uid).dropFirst() {
                byDay[clock.day(containing: snapshot.takenAt), default: []]
                    .append(Milestone(agent: agent, name: inputs.catalog.agent(agent)?.name, at: snapshot.takenAt))
            }
        }
        milestonesByDay = byDay.mapValues { $0.sorted { ($0.at, $0.agent) < ($1.at, $1.agent) } }
        if let start = archiveStart, start <= today {
            let summary = matrix.summary(of: uid, from: start, through: today)
            streak = summary.currentStreak
            activeDays = summary.activeDays
            days = summary.days
            milestones = byDay.filter { $0.key >= start && $0.key <= today }.values.map(\.count).reduce(0, +)
        } else {
            streak = 0
            activeDays = 0
            days = 0
            milestones = 0
        }
    }

    public var isDayOne: Bool { archiveStart == today }

    /// The grid's days: whole weeks from Monday `count - 1` weeks back through today.
    public func weeks(_ count: Int) -> [Day] {
        let first = GameWeek(containing: today).monday.adding(days: -7 * max(0, count - 1))
        return matrix.cells(of: uid, from: first, through: today).map(day)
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
