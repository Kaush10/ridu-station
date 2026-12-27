import Foundation
import Testing
@testable import StationCore

/// Drift found by comparing the scorer with Prydwen's 2026-12-20 clear usage and the live 3.4 kit text.
struct RecordedClearCalibrationTests {
    private let scorer = TeamScoringEngine()

    private func ids(_ values: [Int]) -> [AgentID] { values.map(AgentID.init(_:)) }

    /// The most-used squads across Shiyu Defense stages 5-1 to 5-3 and the 3.4 Deadly Assault bosses.
    private static let clears: [(boss: String?, squads: [[Int]])] = [
        ("Newborn Chain", [
            [1601, 1361, 1661], [1601, 1571, 1661], [1601, 1621, 1661], [1601, 1391, 1661], [1601, 1101, 1661],
            [1601, 1211, 1661], [1611, 1601, 1661], [1601, 1031, 1661], [1601, 1361, 1211], [1611, 1571, 1661],
        ]),
        ("Ye Shiyuan the Thrall", [
            [1431, 1481, 1491], [1431, 1491, 1341], [1431, 1481, 1341], [1531, 1481, 1451], [1631, 1481, 1491],
            [1021, 1481, 1491], [1631, 1481, 1311], [1371, 1481, 1451], [1431, 1311, 1341], [1591, 1481, 1491],
        ]),
        ("Girtablullu", [
            [1581, 1641, 1561], [1581, 1501, 1561], [1581, 1541, 1561], [1581, 1171, 1561], [1581, 1261, 1561],
            [1581, 1401, 1561], [1581, 1561, 1331], [1581, 1641, 1331], [1091, 1511, 1411], [1171, 1561, 1411],
        ]),
        (nil, [[1611, 1571, 1211], [1611, 1621, 1211], [1501, 1511, 1491], [1371, 1391, 1451], [1581, 1091, 1561],
               [1541, 1331, 1411]]),
    ]

    @Test func everyMostUsedClearIsALegalSquadThatGradesGoodOrBetter() throws {
        for (boss, squads) in Self.clears {
            let profile = try boss.map { try #require(scorer.boss(named: $0)) } ?? .init()
            for squad in squads {
                let score = scorer.score(ids(squad), against: profile)
                #expect(score.legality == .legal, "\(squad): \(score.reasons.map(\.text))")
                #expect([.good, .great, .excellent].contains(score.grade), "\(squad): \(score.score)")
                #expect(score.score == score.reasons.reduce(0) { $0 + $1.points })
            }
        }
    }

    /// The exemption covers the slot only. Whatever the Additional Ability adds stays off.
    @Test(arguments: [(1391, CombatEffect.decibels), (1571, .damage)])
    func anArmorerPartnerKeepsItsSlotButNotItsAdditionalAbility(partner: Int, joinedSupply: CombatEffect) throws {
        let fire = BossMatchupProfile(weaknesses: [.fire])
        let besideArmorer = scorer.score(ids([1601, partner, 1661]), against: fire)
        #expect(besideArmorer.legality == .legal)
        #expect(!besideArmorer.reasons.contains { $0.supplier == AgentID(partner) && $0.effects.contains(joinedSupply) })
        // An Anomaly carry neither triggers the ability nor earns the exemption.
        let besideAnomaly = scorer.score(ids([1401, partner, 1411]), against: .init())
        #expect(besideAnomaly.reasons.contains { $0.kind == .inactiveAdditionalAbility && $0.consumer == AgentID(partner) })
    }

    @Test func rinasSquadDefenseReachesAnArmorerButRobinStaysAhead() {
        let claret = AgentID(1611), rina = AgentID(1211)
        let withRina = scorer.score([claret, AgentID(1621), rina], against: .init())
        let withRobin = scorer.score([claret, AgentID(1621), AgentID(1661)], against: .init())
        #expect(withRina.reasons.contains { $0.supplier == rina && $0.consumer == claret && $0.effects == [.defense] })
        #expect(!withRina.reasons.contains { $0.kind == .supportless })
        #expect(withRina.grade == .great && withRobin.grade == .excellent)
    }

    @Test func equalSquadsPreferTheHigherTierAgents() throws {
        let truvia = try #require(scorer.boss(named: "Etheric Other - Truvia"))
        let piper = ids([1281, 1581, 1641]), velina = ids([1561, 1581, 1641])
        #expect(scorer.score(piper, against: truvia).score == scorer.score(velina, against: truvia).score)
        let result = try EndgameTeamAllocator(scorer: scorer).allocate(
            roster: Set(piper + velina), encounters: [.init(id: "Truvia", profile: truvia)], limit: 1)
        #expect(Set(try #require(result.options.first?.teams.first).agents) == Set(velina))
    }

    @Test func publishedProfilesMayOmitOrSetPartnersThatNeedNoAdditionalAbility() throws {
        func decode(_ extra: String) throws -> AgentCombatProfile {
            try JSONDecoder().decode(AgentCombatProfile.self, from: Data("""
            {"role":"stunner","fieldTime":"offField","join":[{"specialty":{"_0":"Attack"}}]\(extra)}
            """.utf8))
        }
        #expect(try decode("").playsWithoutJoin.isEmpty)
        #expect(try decode(#","playsWithoutJoin":[{"specialty":{"_0":"Armorer"}},{"future":{}}]"#).playsWithoutJoin
            == [.specialty(.armorer)])
        let bundled = try #require(TeamCombatCatalog.bundled.agents[AgentID(1391)])
        #expect(try JSONDecoder().decode(AgentCombatProfile.self, from: JSONEncoder().encode(bundled)) == bundled)
    }

    // MARK: - Roster matrix

    enum Shape: String, CaseIterable {
        case stacked, legacy, supportStarved, anomalyHeavy, thinFreeToPlay, resisted, modernAttack, freeToPlayWithRobin
        case twoArmorers, modern

        var owned: Set<AgentID> {
            let ids: [Int] = switch self {
            case .stacked: [1601, 1661, 1561, 1581, 1371, 1451, 1481, 1391, 1091, 1411, 1331, 1431, 1341, 1311, 1321,
                            1031, 1101, 1011, 1261]
            case .legacy: [1091, 1221, 1321, 1161, 1311, 1191, 1141, 1131, 1241, 1251, 1031, 1171, 1071, 1151, 1011, 1081]
            case .supportStarved: [1091, 1371, 1321, 1431, 1101, 1141, 1031, 1421, 1011, 1281, 1081]
            case .anomalyHeavy: [1091, 1221, 1171, 1331, 1401, 1411, 1281, 1031, 1151, 1271, 1011, 1081, 1261]
            case .thinFreeToPlay: [1031, 1011, 1081, 1061, 1131, 1151, 1281, 1121, 1351, 1421]
            case .resisted: [1091, 1371, 1321, 1311, 1161, 1031, 1421, 1141, 1131, 1101, 1151, 1011]
            case .modernAttack: [1591, 1631, 1571, 1481, 1391, 1311, 1491, 1031, 1101, 1011, 1131, 1151, 1141, 1661]
            case .freeToPlayWithRobin: [1661, 1031, 1011, 1081, 1061, 1131, 1151, 1281, 1121, 1351, 1421, 1101, 1141,
                                        1041, 1271, 1111, 1441]
            case .twoArmorers: [1601, 1611, 1101, 1131, 1151, 1351, 1421, 1031, 1011, 1081]
            case .modern: [1601, 1661, 1101, 1091, 1411, 1331, 1371, 1481, 1311, 1031, 1321, 1561, 1581, 1011]
            }
            return Set(ids.map(AgentID.init(_:)))
        }

        var bosses: [String] {
            self == .resisted ? ["Newborn Chain", "Miasma Priest", "Primordial Nightmare - \"The Creator\""]
                : ["Newborn Chain", "Scorched Horizon", "Blasphemer"]
        }

        /// The best three squads by room, or nil when the roster cannot fill three legal ones.
        var squads: [Set<Int>]? {
            switch self {
            case .stacked: [[1391, 1601, 1661], [1091, 1561, 1581], [1371, 1451, 1481]]
            case .legacy: [[1161, 1311, 1321], [1091, 1171, 1221], [1031, 1241, 1251]]
            case .supportStarved: [[1011, 1031, 1321], [1091, 1141, 1281], [1101, 1371, 1421]]
            case .anomalyHeavy: [[1221, 1261, 1411], [1031, 1091, 1331], [1171, 1281, 1401]]
            case .freeToPlayWithRobin: [[1351, 1421, 1441], [1041, 1101, 1661], [1031, 1081, 1281]]
            case .modern: [[1101, 1601, 1661], [1091, 1561, 1581], [1031, 1371, 1481]]
            case .thinFreeToPlay, .resisted, .modernAttack, .twoArmorers: nil
            }
        }

        var topPulls: [Int] {
            switch self {
            case .stacked: [1611, 1521, 1461]
            case .legacy: [1601, 1611, 1371]
            case .supportStarved: [1491, 1341, 1451]
            case .anomalyHeavy: [1631, 1371, 1601]
            case .thinFreeToPlay: [1601, 1631, 1611]
            case .resisted: [1631, 1601, 1611]
            case .modernAttack, .freeToPlayWithRobin: [1601, 1611]
            case .twoArmorers: [1661]
            case .modern: [1521, 1461]
            }
        }
    }

    private func rooms(_ shape: Shape, maskingFirst: Bool = false) throws -> [EndgameTeamAllocator.Encounter] {
        try shape.bosses.enumerated().map { index, name in
            let profile = try #require(scorer.boss(named: name))
            guard maskingFirst, index == 0 else { return .init(id: name, profile: profile) }
            let stage = DeadlyAssaultStageBrief(
                mode: .trial, bossName: "\(name) - ???", enemyLevel: 70,
                weaknesses: Array(profile.weaknesses), resistances: Array(profile.resistances),
                suggestedSpecialty: nil, stageMechanic: .init(paragraphs: []),
                performanceRule: .init(paragraphs: []), targetScores: [])
            return .init(id: stage.bossName, profile: scorer.boss(for: stage))
        }
    }

    @Test(arguments: Shape.allCases) func rosterMatrixFieldsAndRecommendsTheCalibratedPicks(_ shape: Shape) throws {
        let rooms = try rooms(shape)
        let allocator = EndgameTeamAllocator(scorer: scorer)
        let result = try allocator.allocate(roster: shape.owned, encounters: rooms, limit: 1)
        let best = try #require(result.options.first)
        #expect(result.source == (shape.squads == nil ? .greedyFallback : .strict))
        if let squads = shape.squads {
            #expect(best.teams.map { Set($0.agents.map(\.rawValue)) } == squads)
        }
        for (team, room) in zip(best.teams, rooms) {
            let mode: TeamScoringMode = result.source == .strict ? .strict : .lenient
            #expect(team.breakdown == scorer.score(team.agents, against: room.profile, mode: mode))
            #expect(team.breakdown.score == team.breakdown.reasons.reduce(0) { $0 + $1.points })
        }
        let pulls = RosterPullAdvisor(scorer: scorer).recommendations(for: shape.owned).map(\.agentID.rawValue)
        #expect(Array(pulls.prefix(shape.topPulls.count)) == shape.topPulls, "\(pulls.prefix(8))")

        // A masked room is scored from its live affinities and never gives away the boss's full name.
        let masked = try allocator.allocate(roster: shape.owned, encounters: self.rooms(shape, maskingFirst: true), limit: 1)
        let maskedBest = try #require(masked.options.first)
        #expect(maskedBest.teams.first?.encounterID == "Newborn Chain - ???")
        #expect(maskedBest.teams.map(\.breakdown) == best.teams.map(\.breakdown))
    }

    /// Scores every trio in every room with the explained path, then compares the best disjoint plan with the allocator's.
    @Test(arguments: Shape.allCases.filter { $0.squads != nil })
    func theAllocatorFindsTheBestDisjointPlan(_ shape: Shape) throws {
        struct Squad { let mask: UInt32, graded: Int, score: Int }
        let agents = shape.owned.sorted()
        let rooms = try rooms(shape)
        let excellent = TeamScoreBreakdown.Grade.excellentMinimum
        let legal = rooms.map { room in
            var squads: [Squad] = []
            for i in agents.indices { for j in agents.indices.dropFirst(i + 1) { for k in agents.indices.dropFirst(j + 1) {
                let score = scorer.score([agents[i], agents[j], agents[k]], against: room.profile)
                guard score.legality == .legal else { continue }
                squads.append(.init(mask: 1 << i | 1 << j | 1 << k,
                                    graded: score.grade == .excellent ? score.score : min(score.score, excellent - 1),
                                    score: score.score))
            } } }
            return squads.sorted { ($0.graded, $0.score) > ($1.graded, $1.score) }
        }
        var best = (graded: Int.min, score: Int.min)
        for first in legal[0] {
            for second in legal[1] where second.mask & first.mask == 0 {
                let used = first.mask | second.mask
                guard let third = legal[2].first(where: { $0.mask & used == 0 }) else { continue }
                let plan = (graded: first.graded + second.graded + third.graded, score: first.score + second.score + third.score)
                if plan > best { best = plan }
            }
        }
        let result = try EndgameTeamAllocator(scorer: scorer).allocate(roster: shape.owned, encounters: rooms, limit: 1)
        let option = try #require(result.options.first)
        #expect(result.source == .strict)
        #expect(option.score == best.score)
    }
}
