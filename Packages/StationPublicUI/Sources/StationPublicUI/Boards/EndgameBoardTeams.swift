import Foundation
import StationCore

public struct EndgameTeamUsage: Hashable, Sendable {
    public struct Row: Hashable, Identifiable, Sendable {
        public let face: EndgameFace
        public let ran: [Bool]

        public var id: Int { face.id }
        public var count: Int { ran.count { $0 } }
    }

    public struct Fight: Hashable, Sendable {
        public let column: Int
        public let opens: Date
        public let score: Int
    }

    public struct Rematch: Hashable, Identifiable, Sendable {
        public let boss: String
        public let shortName: String
        public let lineup: EndgameLineup
        public let fights: [Fight]

        public var id: String { boss }
        public var score: Int { fights.last?.score ?? 0 }
        public var previous: Fight? { fights.dropLast().last }
        public var change: Int? { previous.map { score - $0.score } }
    }

    public static let columnCount = 8

    public let mode: EndgameMode
    /// Oldest first; the last is the newest cycle.
    public let columns: [EndgameArchiveRow]
    public let rows: [Row]
    public let rematches: [Rematch]

    public init(_ inputs: PublicInputs, mode: EndgameMode) {
        let archive = EndgameArchiveRows(inputs)
        let lineups = EndgameLineups(inputs)
        self.mode = mode
        columns = Array(archive.rows(mode).prefix(Self.columnCount).reversed())
        let teams: [[EndgameTeam]] = columns.map { column in
            switch mode {
            case .assault: archive.assaultCycle(column.ref.id)?.runs.compactMap(\.team) ?? []
            case .shiyu: archive.shiyuCycle(column.ref.id)?.frontiers.flatMap { $0.nodes.map(\.team) } ?? []
            }
        }

        var order: [AgentID] = []
        var faces: [AgentID: EndgameFace] = [:]
        for team in teams.reversed().joined() {
            for agent in team.agents where faces[agent.id] == nil {
                order.append(agent.id)
                faces[agent.id] = lineups.face(agent)
            }
        }
        let ran = teams.map { Set($0.flatMap(\.agentIDs)) }
        rows = order.compactMap { id in faces[id].map { Row(face: $0, ran: ran.map { $0.contains(id) }) } }

        guard mode == .assault, let newest = columns.last, let cycle = archive.assaultCycle(newest.ref.id) else {
            rematches = []
            return
        }
        let window = columns.compactMap { archive.assaultCycle($0.ref.id) }
        rematches = cycle.runs.compactMap { run in
            guard let team = run.team else { return nil }
            let fights = window.enumerated().compactMap { column, older -> Fight? in
                older.runs.first { $0.boss == run.boss && $0.team?.agentIDs == team.agentIDs }
                    .map { Fight(column: column, opens: older.opens, score: $0.score) }
            }
            guard fights.count >= 2 else { return nil }
            return Rematch(boss: run.boss, shortName: lineups.catalog.endgame.boss(named: run.boss)?.shortName ?? run.boss,
                           lineup: lineups.lineup(team), fights: fights)
        }
    }
}
