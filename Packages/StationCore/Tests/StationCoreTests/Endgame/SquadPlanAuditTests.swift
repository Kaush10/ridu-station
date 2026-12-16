import Foundation
import Testing
@testable import StationCore

struct SquadPlanAuditTests {
    private let scorer = TeamScoringEngine()
    private var allocator: EndgameTeamAllocator { .init(scorer: scorer) }

    private func ids(_ values: [Int]) -> Set<AgentID> { Set(values.map(AgentID.init(_:))) }

    private func rooms(_ names: [String], pins: [String: [Int]] = [:]) throws -> [EndgameTeamAllocator.Encounter] {
        try names.map { name in
            .init(id: name, profile: try #require(scorer.boss(named: name)), pins: ids(pins[name] ?? []))
        }
    }

    private static let thin: [(owned: [Int], bosses: [String], pins: [String: [Int]])] = [
        // Seven starters: Billy's full squad belongs on the Thrall's Physical weakness, not the Sweeper's resistance.
        ([1031, 1081, 1151, 1271, 1281, 1351, 1421],
         ["Ye Shiyuan the Thrall", "Rewritten - Sanguine Sweeper", "Unknown Corruption Complex"], [:]),
        // Seven and eight agents leave one or two rooms a slot short.
        ([1121, 1181, 1291, 1331, 1401, 1411, 1481],
         ["Miasmic Fiend - Unfathomable", "Newborn Chain - Nameless Kelim", "Rewritten - Sanguine Sweeper"], [:]),
        ([1021, 1091, 1101, 1121, 1261, 1281, 1431, 1461],
         ["Dead End Butcher", "Sacrifice - Bringer", "Rewritten - Sanguine Sweeper"], [:]),
        // Nine agents fill every slot, yet no split makes all three teams legal.
        ([1081, 1101, 1141, 1241, 1271, 1331, 1391, 1471, 1491],
         ["Notorious - Marionette", "Typhon Slugger", "Miasmic Fiend - Unfathomable"], [:]),
        // Pinning Zhu Yuan to a boss she has no legal team for must not cost the other two bosses their best squads.
        ([1031, 1081, 1221, 1241, 1281, 1321, 1431, 1451, 1481, 1501],
         ["Sacrifice - Bringer", "Kusarikku", "Girtablullu"], ["Girtablullu": [1241]]),
    ]

    @Test(arguments: thin.indices) func aThinRosterGetsTheBestPlanItsAgentsAllow(_ index: Int) throws {
        let (owned, bosses, pins) = Self.thin[index]
        let encounters = try rooms(bosses, pins: pins)
        let result = try allocator.allocate(roster: ids(owned), encounters: encounters)
        let plan = try #require(result.options.first)
        #expect(result.source == .greedyFallback && result.options.count == 1)
        #expect(plan.score == plan.teams.reduce(0) { $0 + $1.breakdown.score })
        let fielded = plan.teams.flatMap(\.agents)
        #expect(Set(fielded).count == fielded.count && fielded.count == min(9, owned.count))
        for (team, room) in zip(plan.teams, encounters) { #expect(room.pins.isSubset(of: team.agents)) }
        let sizes = plan.teams.map(\.agents.count)
        let best = bestTotal(owned.map(AgentID.init(_:)), encounters, sharing: sizes.sorted())
        #expect(plan.score == best, "\(plan.teams.map(\.agents))")
    }

    /// Scores every way to split the roster into rooms whose sizes match `sharing` in any order.
    private func bestTotal(_ owned: [AgentID], _ rooms: [EndgameTeamAllocator.Encounter], sharing: [Int]) -> Int {
        var cache = Array(repeating: [Set<AgentID>: Int](), count: rooms.count)
        func score(_ squad: Set<AgentID>, _ room: Int) -> Int {
            if let known = cache[room][squad] { return known }
            // Reversing three agents covers both partners a Lumiflux agent can borrow an element from.
            let orders = [squad.sorted(), squad.sorted().reversed()]
            let value = orders.map { scorer.score($0, against: rooms[room].profile, mode: .lenient).score }.max() ?? 0
            cache[room][squad] = value
            return value
        }
        var best = Int.min
        func place(_ next: Int, _ squads: [Set<AgentID>], benched: Int) {
            if next == owned.count {
                guard squads.map(\.count).sorted() == sharing,
                      zip(squads, rooms).allSatisfy({ $1.pins.isSubset(of: $0) }) else { return }
                best = max(best, squads.indices.reduce(0) { $0 + score(squads[$1], $1) })
                return
            }
            for room in squads.indices where squads[room].count < 3 {
                var trial = squads
                trial[room].insert(owned[next])
                place(next + 1, trial, benched: benched)
            }
            if benched < owned.count - sharing.reduce(0, +) { place(next + 1, squads, benched: benched + 1) }
        }
        place(0, Array(repeating: [], count: rooms.count), benched: 0)
        return best
    }

    @Test(arguments: [
        // Both splits of these six total the same, and each boss has as many legal teams as the other.
        ([1041, 1101, 1251, 1301, 1391, 1441], ["Integrated - Phaethon of the Scorched Horizon", "Girtablullu"]),
        ([1081, 1101, 1141, 1241, 1271, 1331, 1391, 1471, 1491],
         ["Notorious - Marionette", "Typhon Slugger", "Miasmic Fiend - Unfathomable"]),
        ([1011, 1031, 1061, 1081, 1121], ["Newborn Chain - Nameless Kelim", "Phaethon of the Scorched Horizon", "Etheric Other - Truvia"]),
        // With no Wind or Armorer agent, both Girtablullus rate every squad the same.
        ([1071, 1301, 1511, 1531, 1581],
         ["Integrated - Girtablullu", "Integrated - Girtablullu - Stagnant Aberrant", "Miasma Priest"]),
    ])
    func bossOrderNeverChangesWhichSquadEachBossGets(owned: [Int], bosses: [String]) throws {
        func squads(_ names: [String]) throws -> [String: [AgentID]] {
            let plan = try #require(try allocator.allocate(roster: ids(owned), encounters: rooms(names)).options.first)
            return Dictionary(plan.teams.map { ($0.encounterID, $0.agents) }, uniquingKeysWith: { first, _ in first })
        }
        let expected = try squads(bosses)
        let reordered = bosses.count == 2 ? [[1, 0]] : [[0, 2, 1], [1, 0, 2], [1, 2, 0], [2, 0, 1], [2, 1, 0]]
        for order in reordered {
            let names = order.map { bosses[$0] }
            #expect(try squads(names) == expected, "\(names)")
        }
    }

    @Test func aSavedScanShowsItsWeakestTeamsGrade() throws {
        // Ye Shunguang runs off-element into the Priest, so her team scores higher than the Fiend's but tops out at Great.
        let lineup = try rooms(["Miasma Priest", "Miasmic Fiend - Unfathomable"])
        let pins = [1: ids([1431, 1461, 1491]), 2: ids([1171, 1501, 1511])]
        let owned = pins.values.reduce(into: Set()) { $0.formUnion($1) }
        let live = try allocator.allocate(roster: owned, encounters: zip(lineup, 1...2).map {
            .init(id: $0.id, profile: $0.profile, pins: pins[$1] ?? [])
        })
        let teams = try #require(live.options.first).teams.map(\.breakdown)
        #expect(teams.map(\.grade) == [.great, .excellent])
        #expect(teams[0].score > teams[1].score)

        let saved = try allocator.scan(assaultLineup: lineup.map { ($0.id, $0.profile) }, cycleID: "current",
                                       roster: .owning(owned.sorted()), pins: pins)
        #expect(saved.grade == .great)
        #expect(teams[0].reasons.contains { $0.text == saved.reasonSummary })
    }
}
