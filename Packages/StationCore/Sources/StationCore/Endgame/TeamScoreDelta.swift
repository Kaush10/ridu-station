public struct TeamScoreDelta: Hashable, Sendable {
    public struct Matchup: Sendable {
        public let boss: String
        public let teams: [[AgentID]]

        public init(boss: String, teams: [[AgentID]]) {
            self.boss = boss
            self.teams = teams
        }
    }

    public struct Snapshot: Hashable, Sendable {
        public let rank: Int?
        public let breakdown: TeamScoreBreakdown
    }

    public let boss: String
    public let team: [AgentID]
    public let before: Snapshot?
    public let after: Snapshot?

    public var points: Int? {
        guard let before, let after else { return nil }
        return after.breakdown.score - before.breakdown.score
    }

    public static func compare(_ corpus: [Matchup], before: TeamScoringEngine,
                               after: TeamScoringEngine) -> [TeamScoreDelta] {
        corpus.flatMap { matchup in
            let teams = Set(matchup.teams.map { team -> [AgentID] in
                guard team.count == 3, let start = team.indices.min(by: { team[$0] < team[$1] }),
                      team.contains(where: { before.attribute(of: $0) == .lumiflux || after.attribute(of: $0) == .lumiflux }) else {
                    return team.sorted()
                }
                return Array(team[start...] + team[..<start])
            }).sorted { $0.lexicographicallyPrecedes($1) }
            let previous = snapshots(teams, boss: before.boss(named: matchup.boss), engine: before)
            let current = snapshots(teams, boss: after.boss(named: matchup.boss), engine: after)
            return teams.enumerated().compactMap { index, team -> TeamScoreDelta? in
                let before = previous?[index]
                let after = current?[index]
                guard before != after else { return nil }
                return TeamScoreDelta(boss: matchup.boss, team: team, before: before, after: after)
            }
        }
    }

    private static func snapshots(_ teams: [[AgentID]], boss: BossMatchupProfile?,
                                  engine: TeamScoringEngine) -> [Snapshot]? {
        guard let boss else { return nil }
        let scores = teams.map { engine.score($0, against: boss) }
        let eligible = scores.indices.filter { scores[$0].legality == .legal }.sorted {
            scores[$0].score == scores[$1].score ? $0 < $1 : scores[$0].score > scores[$1].score
        }
        var ranks: [Int: Int] = [:]
        for (offset, team) in eligible.enumerated() { ranks[team] = offset + 1 }
        return scores.enumerated().map { Snapshot(rank: ranks[$0.offset], breakdown: $0.element) }
    }
}
