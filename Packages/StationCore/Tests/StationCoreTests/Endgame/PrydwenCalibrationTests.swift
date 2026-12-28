import Foundation
import Testing
@testable import StationCore

struct PrydwenCalibrationTests {
    private let scorer = TeamScoringEngine()

    enum Account: CaseIterable {
        case modern, legacy, supportStarved, anomaly, starter, resisted

        var owned: Set<AgentID> {
            let ids: [Int] = switch self {
            case .modern: [1011, 1081, 1031, 1371, 1601, 1091, 1311, 1321, 1661, 1391, 1141, 1131, 1421, 1161, 1101]
            case .legacy: [1011, 1081, 1031, 1191, 1241, 1321, 1161, 1141, 1151, 1131, 1121, 1101]
            case .supportStarved: [1011, 1081, 1371, 1321, 1091, 1101, 1281, 1421, 1121, 1111]
            case .anomaly: [1011, 1081, 1031, 1091, 1331, 1261, 1171, 1221, 1281, 1271, 1151, 1411]
            case .starter: [1011, 1081, 1031, 1061, 1121, 1131, 1151, 1281, 1111]
            case .resisted: [1371, 1321, 1311, 1161, 1031, 1421, 1011, 1151, 1101]
            }
            return Set(ids.map(AgentID.init(_:)))
        }

        var bosses: [String] {
            self == .resisted ? ["Pompey", "Miasma Priest", "The Creator"] : ["Newborn Chain", "Scorched Horizon", "Blasphemer"]
        }
    }

    @Test func offElementYixuanBeatsAWellSupportedFireAlignedEvelyn() throws {
        let yixuan = AgentID(1371)
        let owned = Set([1371, 1391, 1421, 1321, 1161, 1311].map(AgentID.init(_:)))
        let fire = BossMatchupProfile(weaknesses: [.fire])
        let result = try EndgameTeamAllocator().allocate(roster: owned, encounters: [.init(id: "Fire", profile: fire)])
        let best = try #require(result.options.first?.teams.first?.breakdown)
        #expect(best.primaryCarry == yixuan)
        #expect(best.reasons.contains { $0.kind == .offElement && $0.consumer == yixuan })

        let dated = scorer.score([1321, 1161, 1391].map(AgentID.init(_:)), against:
            .init(weaknesses: [.fire], openings: [.parries, .stunWindows]))
        #expect(dated.grade == .good)
    }

    @Test func nicoleEarnsHerPlaceWithMiyabiButCannotTurnStarterDamageIntoExcellent() throws {
        let nicole = AgentID(1031), miyabi = AgentID(1091)
        let boss = try #require(scorer.boss(named: "Scorched Horizon"))
        let strong = scorer.score([nicole, miyabi, AgentID(1311)], against: boss)
        let starters = scorer.score([nicole, AgentID(1011), AgentID(1081)], against:
            .init(weaknesses: [.physical], openings: [.parries, .stunWindows]))
        #expect(strong.grade == .excellent && strong.legality == .legal)
        #expect(strong.reasons.contains { $0.supplier == nicole && $0.consumer == miyabi && $0.effects.contains(.crit) })
        #expect(starters.legality == .legal && [.weak, .ok].contains(starters.grade))
    }

    @Test(arguments: Account.allCases) func currentCycleMatrix(account: Account) throws {
        let stages = try account.bosses.map { name in
            let boss = try #require(scorer.boss(named: name))
            return DeadlyAssaultStageBrief(mode: .trial, bossName: name, enemyLevel: 70,
                                          weaknesses: Array(boss.weaknesses), resistances: Array(boss.resistances),
                                          suggestedSpecialty: nil, stageMechanic: .init(paragraphs: []),
                                          performanceRule: .init(paragraphs: []), targetScores: [])
        }
        let cycle = DeadlyAssaultCycleBrief(cycleId: "3.4", startsAt: .distantPast, endsAt: .distantFuture,
                                           artworkURL: nil, selectableBuffs: [], stages: stages, savedAt: nil)
        let resolved = account == .resisted
            ? cycle.matchingStages(stages.map { ("???", $0.weaknesses) }, mode: .trial, catalog: PublicCatalog.bundled.endgame)
            : stages.map(Optional.some)
        let expectedNames = account == .resisted ? ["???", "???", "???"] : account.bosses
        #expect(resolved.compactMap { $0?.bossName } == expectedNames)
        #expect(resolved.compactMap { $0?.weaknesses } == stages.map(\.weaknesses))

        let rooms = try resolved.enumerated().map { index, stage in
            let stage = try #require(stage)
            return EndgameTeamAllocator.Encounter(id: String(index + 1), profile: scorer.boss(for: stage))
        }
        let result = try EndgameTeamAllocator().allocate(roster: account.owned, encounters: rooms, limit: 3)
        let best = try #require(result.options.first)
        for option in result.options {
            let agents = option.teams.flatMap(\.agents)
            #expect(agents.count == 9 && Set(agents).count == 9 && Set(agents).isSubset(of: account.owned))
            #expect(option.score == option.teams.reduce(0) { $0 + $1.breakdown.score })
            for team in option.teams {
                #expect(team.breakdown.score == team.breakdown.reasons.reduce(0) { $0 + $1.points })
            }
        }
        let carries = best.teams.compactMap(\.breakdown.primaryCarry)
        let grades = best.teams.map(\.breakdown.grade)
        let pulls = RosterPullAdvisor(currentAssault: cycle).recommendations(for: account.owned).prefix(5).map(\.agentID)
        #expect(pulls.count == 5 && Set(pulls).count == 5 && Set(pulls).isDisjoint(with: account.owned))
        switch account {
        case .modern:
            #expect(carries == [1601, 1091, 1371].map(AgentID.init(_:)))
            // Blasphemer's Ether buff favors off-element Yixuan, so the team can still grade Excellent.
            #expect(grades == [.excellent, .excellent, .excellent])
            #expect(best.teams[2].breakdown.reasons.contains { $0.kind == .attributeBuff && $0.consumer == AgentID(1371) })
            #expect(best.teams[1].agents.contains(AgentID(1031)))
            #expect(pulls.first == AgentID(1631))
        case .legacy:
            #expect(Set(carries) == Set([1321, 1241, 1191].map(AgentID.init(_:))))
            #expect(result.options.flatMap(\.teams).allSatisfy { [.good, .ok, .weak].contains($0.breakdown.grade) })
        case .supportStarved:
            #expect(carries.contains(AgentID(1371)) && !grades.contains(.excellent))
            #expect(pulls.first == AgentID(1411))
        case .anomaly:
            #expect(carries[1] == AgentID(1091) && grades[1] == .excellent)
            #expect(Set([1601, 1611, 1371].map(AgentID.init(_:))).isSubset(of: Set(pulls)))
        case .starter:
            #expect(result.source == .greedyFallback && grades.allSatisfy { [.good, .ok, .weak].contains($0) })
            #expect(!Set([1371, 1091, 1601].map(AgentID.init(_:))).isDisjoint(with: pulls))
        case .resisted:
            #expect(carries.contains(AgentID(1371)))
            #expect(best.teams[0].breakdown.primaryCarry == AgentID(1321))
            #expect(best.teams[1].breakdown.primaryCarry == AgentID(1371))
            let creator = try #require(best.teams.last)
            #expect(creator.breakdown.primaryCarry != AgentID(1371))
            #expect(rooms[2].profile.resistances.contains(.ether))
        }
    }
}
