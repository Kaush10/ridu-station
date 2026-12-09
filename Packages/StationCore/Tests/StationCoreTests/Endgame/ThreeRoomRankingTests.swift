import Testing
@testable import StationCore

struct ThreeRoomRankingTests {
    @Test(arguments: [false, true])
    func rankedTotalsMatchEveryDisjointAssignmentIncludingTiesAndLumifluxOrder(reserveCarry: Bool) throws {
        let scorer = TeamScoringEngine()
        var ids = [1601, 1661, 1101, 1561, 1581, 1261, 1371, 1451, 1481].map(AgentID.init(_:))
        if reserveCarry { ids.append(AgentID(1321)) }
        let fire = try #require(scorer.boss(named: "Newborn Chain"))
        let rooms: [EndgameTeamAllocator.Encounter] = [
            .init(id: "first", profile: fire),
            .init(id: "second", profile: try #require(scorer.boss(named: "Scorched Horizon"))),
            .init(id: "third", profile: fire),
        ]
        var trios: [[AgentID]] = []
        for i in ids.indices {
            for j in ids.indices.dropFirst(i + 1) {
                for k in ids.indices.dropFirst(j + 1) { trios.append([ids[i], ids[j], ids[k]]) }
            }
        }
        let legal = rooms.map { room in
            trios.compactMap { trio -> (agents: Set<AgentID>, score: Int)? in
                // The two cyclic orders put each possible partner after Lumiflux.
                let scores = [trio, trio.reversed()].map { scorer.score($0, against: room.profile) }
                guard let best = scores.filter({ $0.legality == .legal }).map(\.score).max() else { return nil }
                return (Set(trio), best)
            }
        }
        var totals: [Int] = []
        for first in legal[0] {
            for second in legal[1] where second.agents.isDisjoint(with: first.agents) {
                let used = first.agents.union(second.agents)
                for third in legal[2] where third.agents.isDisjoint(with: used) {
                    totals.append(first.score + second.score + third.score)
                }
            }
        }

        let allocator = EndgameTeamAllocator(scorer: scorer)
        let ranked = try allocator.allocate(roster: Set(ids), encounters: rooms, limit: 6)
        #expect(ranked.source == .strict)
        #expect(ranked.options.map(\.rank) == Array(1...6))
        #expect(ranked.options.map(\.score) == Array(totals.sorted(by: >).prefix(6)))
        for option in ranked.options {
            #expect(option.score == option.teams.flatMap(\.breakdown.reasons).reduce(0) { $0 + $1.points })
        }
        let tied = try #require(ranked.options.first?.score)
        #expect(ranked.options.prefix(2).map(\.score) == [tied, tied])
        #expect(Set(ranked.options.map { $0.teams.map { Set($0.agents) } }).count == 6)
        let prefix = try allocator.allocate(roster: Set(ids.reversed()), encounters: rooms, limit: 2)
        #expect(prefix.options == Array(ranked.options.prefix(2)))
    }
}
