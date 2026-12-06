import Foundation
import Testing
@testable import StationCore

struct EndgameAllocatorBenchmark {
    @Test func threeRoomsWithThirtyEightAgents() throws {
        let scorer = TeamScoringEngine()
        let allocator = EndgameTeamAllocator(scorer: scorer)
        let catalog = PublicCatalog.bundled
        let names = ["Sacrifice Bringer", "Miasma Priest", "Typhon Destroyer"]
        let rooms = try names.map { name in
            try EndgameTeamAllocator.Encounter(id: name, profile: #require(scorer.boss(named: name)))
        }
        let roster = Set([
            1011, 1021, 1031, 1041, 1051, 1061, 1071, 1091, 1101, 1111, 1131, 1141, 1151, 1161, 1171, 1181,
            1191, 1201, 1211, 1221, 1241, 1251, 1261, 1271, 1291, 1301, 1311, 1321, 1331, 1351, 1361, 1371,
            1381, 1391, 1401, 1411, 1451, 1481,
        ].map(AgentID.init(_:)))
        #expect(roster.count == 38)

        let clock = ContinuousClock()
        var ranked: [Double] = []
        var creative: [Double] = []
        var sample: [EndgameTeamAllocator.Option] = []
        for _ in 0..<5 {
            let rankedStart = clock.now
            let result = try allocator.allocate(roster: roster, encounters: rooms, limit: 10)
            ranked.append(milliseconds(rankedStart.duration(to: clock.now)))
            #expect(result.source == .strict)
            #expect(result.options.count == 10)
            #expect(result.options.allSatisfy(isFullPlan))

            let creativeStart = clock.now
            let alternatives = try allocator.allocate(roster: roster, encounters: rooms, limit: 10, mode: .creative())
            creative.append(milliseconds(creativeStart.duration(to: clock.now)))
            #expect(alternatives.source == .strict)
            #expect(alternatives.options.first == result.options.first)
            #expect(alternatives.options.count > 1)
            #expect(alternatives.options.allSatisfy(isFullPlan))
            sample = alternatives.options
        }
        report("ranked", ranked)
        report("creative", creative)
        for option in sample.prefix(3) {
            let squads = option.teams.map { squad in
                let names = squad.agents.compactMap { catalog.agent($0)?.name }.joined(separator: " / ")
                return "\(squad.encounterID) \(names) (\(squad.breakdown.score))"
            }
            print("GAR-15 option \(option.rank) score \(option.score) | \(squads.joined(separator: " | "))")
        }
        #if !DEBUG
        #expect(ranked.sorted()[2] < 50)
        #expect(creative.sorted()[2] < 50)
        #endif
    }

    private func isFullPlan(_ option: EndgameTeamAllocator.Option) -> Bool {
        let teams = option.teams
        return teams.count == 3 && Set(teams.flatMap(\.agents)).count == 9
            && teams.allSatisfy { $0.agents.count == 3 && $0.breakdown.legality == .legal }
            && teams.reduce(0) { $0 + $1.breakdown.score } == option.score
    }

    private func milliseconds(_ elapsed: Duration) -> Double {
        Double(elapsed.components.seconds) * 1_000 + Double(elapsed.components.attoseconds) / 1e15
    }

    private func report(_ mode: String, _ times: [Double]) {
        let sorted = times.sorted()
        let formatted = [sorted[2], sorted[0], sorted[4]].map { String(format: "%.2f", $0) }
        print("GAR-15 \(mode) median \(formatted[0]) ms (range \(formatted[1])–\(formatted[2]) ms, n=5)")
    }
}
