import Foundation
import Testing
@testable import StationCore

/// Kaush's 38-agent account as HoYoLAB reported it on 2026-12-09, against the live 3.4 Deadly Assault rotation.
struct RealRosterSquadTests {
    private let scorer = TeamScoringEngine()

    private static let kaush: Set<AgentID> = ids(
        // Built at level 60.
        1661, 1611, 1601, 1581, 1561, 1481, 1451, 1431, 1411, 1391, 1371, 1341, 1331, 1321, 1311, 1261, 1141, 1091, 1031,
        // Partly built at level 50 to 55.
        1351, 1131, 1021, 1421,
        // Unbuilt at level 10 to 30.
        1211, 1181, 1151, 1011, 1551, 1101, 1071, 1041, 1441, 1281, 1271, 1121, 1111, 1081, 1061)

    /// Levels HoYoLAB reported for the same account. Sunbringer and Robin are level 60.
    private static let levels: [AgentID: Int] = Dictionary([
        1661: 60, 1611: 60, 1601: 60, 1581: 60, 1561: 60, 1481: 60, 1451: 60, 1431: 60, 1411: 60, 1391: 60,
        1371: 60, 1341: 60, 1331: 60, 1321: 60, 1311: 60, 1261: 60, 1141: 60, 1091: 60, 1031: 60,
        1351: 55, 1131: 55, 1021: 50, 1421: 50,
        1211: 30, 1181: 30, 1151: 20, 1011: 20, 1551: 10, 1101: 10, 1071: 10, 1041: 10, 1441: 10, 1281: 10,
        1271: 10, 1121: 10, 1111: 10, 1081: 10, 1061: 10,
    ].map { (AgentID($0.key), $0.value) }, uniquingKeysWith: { _, last in last })

    private static func roster(_ levels: [AgentID: Int]) -> AgentRoster {
        var roster = AgentRoster()
        roster.recordAgents(levels.map { id, level in
            HoYoLABAgentSummary(id: id, name: "", level: level, mindscape: 0, rarity: nil, attribute: nil, specialty: nil)
        }, readAt: .distantPast)
        return roster
    }

    private static let ye = AgentID(1431), zhao = AgentID(1341), juFufu = AgentID(1391), dialyn = AgentID(1481)
    private static let yixuan = AgentID(1371), lucia = AgentID(1451)

    private static func ids(_ values: Int...) -> Set<AgentID> { Set(values.map(AgentID.init(_:))) }

    private static func stage(_ name: String, _ weak: [Attribute], _ resist: [Attribute],
                              _ specialty: Specialty) -> DeadlyAssaultStageBrief {
        .init(mode: .trial, bossName: name, enemyLevel: 70, weaknesses: weak, resistances: resist,
              suggestedSpecialty: specialty, stageMechanic: .init(paragraphs: []),
              performanceRule: .init(paragraphs: []), targetScores: [])
    }

    private static let live = [stage("Newborn Chain - ???", [.fire], [.ice], .armorer),
                               stage("Phaethon of the Scorched Horizon", [.wind], [.physical], .anomaly),
                               stage("Etheric Other - Truvia", [.fire], [.ice], .anomaly)]

    private var blasphemer: BossMatchupProfile { scorer.boss(for: Self.live[2]) }

    private func defiler() throws -> BossMatchupProfile { try #require(scorer.boss(named: "The Defiler")) }

    @Test func aSecondStunnerAddsNoStunWindowsTheFirstAlreadyOpens() {
        let doubleStun = scorer.score([Self.yixuan, Self.juFufu, Self.dialyn], against: .init())
        let windows = doubleStun.reasons.filter { $0.kind == .synergy && $0.consumer == Self.yixuan && $0.effects.contains(.stunWindow) }
        #expect(doubleStun.legality == .legal)
        #expect(windows.map(\.supplier) == [Self.juFufu])
        #expect(doubleStun.reasons.contains { $0.supplier == Self.dialyn && $0.consumer == Self.yixuan && $0.effects.contains(.damage) })
        #expect(doubleStun.reasons.contains { $0.kind == .supportless })
        let supported = scorer.score([Self.yixuan, Self.dialyn, Self.lucia], against: .init())
        #expect(supported.score > doubleStun.score)
    }

    @Test func yeShunguangPairsHerEtherVeilEnablerBeforeASecondStunner() throws {
        for boss in [BossMatchupProfile(), blasphemer, try defiler()] {
            let doubleStun = scorer.score([Self.ye, Self.juFufu, Self.dialyn], against: boss)
            #expect(doubleStun.legality == .disqualified)
            #expect(doubleStun.reasons.contains { $0.kind == .inactiveAdditionalAbility && $0.consumer == Self.ye })
            let missing = doubleStun.reasons.filter { $0.kind == .missingEnabler }
            #expect(missing.map(\.consumer) == [Self.ye])
            #expect(missing.first?.effects == [.etherVeil])
            for stunner in [Self.juFufu, Self.dialyn] {
                let veiled = scorer.score([Self.ye, Self.zhao, stunner], against: boss)
                #expect(veiled.legality == .legal && !veiled.reasons.contains { $0.kind == .missingEnabler })
                #expect(veiled.score > doubleStun.score, "\(veiled.score) vs \(doubleStun.score)")
            }
        }
    }

    @Test func blasphemersEtherBuffLiftsYixuanAboveEveryYeShunguangTeam() throws {
        #expect(blasphemer.buffedAttributes == [.ice, .ether])
        func best(pinning carry: AgentID) throws -> EndgameTeamAllocator.Team {
            let room = EndgameTeamAllocator.Encounter(id: "Blasphemer", profile: blasphemer, pins: [carry])
            let result = try EndgameTeamAllocator(scorer: scorer).allocate(roster: Self.kaush, encounters: [room], limit: 1)
            #expect(result.source == .strict)
            return try #require(result.options.first?.teams.first)
        }
        let yixuan = try best(pinning: Self.yixuan)
        let ye = try best(pinning: Self.ye)
        #expect(yixuan.breakdown.primaryCarry == Self.yixuan && ye.breakdown.primaryCarry == Self.ye)
        #expect(yixuan.agents.contains(Self.lucia))
        #expect(yixuan.breakdown.reasons.contains { $0.kind == .attributeBuff && $0.consumer == Self.yixuan })
        #expect(ye.agents.contains(Self.zhao))
        #expect(yixuan.breakdown.score > ye.breakdown.score, "\(yixuan.agents) vs \(ye.agents)")
    }

    @Test func liveRotationFieldsYixuanOnBlasphemerAndNeverStacksStunnersOnYeShunguang() throws {
        let rooms = Self.live.map { EndgameTeamAllocator.Encounter(id: $0.bossName, profile: scorer.boss(for: $0)) }
        let result = try EndgameTeamAllocator(scorer: scorer).allocate(roster: Self.kaush, encounters: rooms, limit: 10)
        #expect(result.source == .strict && result.options.count == 10)
        let best = try #require(result.options.first).teams.map { Set($0.agents) }
        #expect(Self.ids(1601, 1661).isSubset(of: best[0]))
        #expect(Self.ids(1561, 1581).isSubset(of: best[1]))
        let blasphemer = result.options.prefix(3).map { Set($0.teams[2].agents) }
        #expect(Set(blasphemer) == [[Self.yixuan, Self.lucia, Self.juFufu], [Self.yixuan, Self.lucia, Self.dialyn]])
        let teams = result.options.flatMap(\.teams)
        #expect(!teams.contains { Set($0.agents) == [Self.ye, Self.juFufu, Self.dialyn] })
        #expect(teams.allSatisfy { $0.breakdown.legality == .legal })
    }

    enum Roster: CaseIterable {
        case kaush, modern, legacy, supportStarved, anomaly, starter

        var owned: Set<AgentID> {
            switch self {
            case .kaush: RealRosterSquadTests.kaush
            case .modern: RealRosterSquadTests.ids(1601, 1661, 1101, 1261, 1581, 1561, 1481, 1371, 1451, 1091, 1331, 1411,
                                                  1311, 1321, 1391, 1441)
            case .legacy: RealRosterSquadTests.ids(1191, 1141, 1131, 1241, 1251, 1031, 1321, 1161, 1311, 1261, 1271, 1171,
                                                  1111, 1011, 1151, 1051, 1361, 1371, 1381, 1451, 1481)
            case .supportStarved: RealRosterSquadTests.ids(1011, 1081, 1371, 1321, 1091, 1101, 1281, 1421, 1121, 1111)
            case .anomaly: RealRosterSquadTests.ids(1011, 1081, 1031, 1091, 1331, 1261, 1171, 1221, 1281, 1271, 1151, 1411)
            case .starter: RealRosterSquadTests.ids(1011, 1081, 1031, 1061, 1121, 1131, 1151, 1281, 1111)
            }
        }

        /// The Blasphemer carry the zzz-utils team builder also fields for this roster.
        var blasphemerCarry: AgentID? {
            switch self {
            case .kaush, .modern, .legacy: AgentID(1371)
            case .supportStarved, .anomaly, .starter: nil
            }
        }
    }

    @Test(arguments: Roster.allCases) func liveRotationNeverStacksStunnersOnAHypercarry(_ roster: Roster) throws {
        let rooms = Self.live.map { EndgameTeamAllocator.Encounter(id: $0.bossName, profile: scorer.boss(for: $0)) }
        let result = try EndgameTeamAllocator(scorer: scorer).allocate(roster: roster.owned, encounters: rooms, limit: 3)
        #expect(result.source == (roster == .starter ? .greedyFallback : .strict))
        for team in result.options.flatMap(\.teams) {
            let stunners = team.agents.filter { PublicCatalog.bundled.agent($0)?.specialty == .stun }
            #expect(stunners.count < 2 || team.breakdown.archetype == .stunBurst, "\(team.agents)")
        }
        if let carry = roster.blasphemerCarry {
            #expect(result.options.first?.teams[2].breakdown.primaryCarry == carry)
        }
    }

    @Test func remoteCatalogShipsEnablersAndStageBuffsWithoutAnAppRelease() throws {
        #expect(try JSONDecoder().decode(TeamCombatCatalog.self, from: JSONEncoder().encode(TeamCombatCatalog.bundled)) == .bundled)
        let json = Data("""
        {"agents": {"1371": {"role": "carry", "archetype": "rupture", "fieldTime": "onField", "requires": ["Ether Veil", "Future"]}},
         "bosses": {"Blasphemer": {"weaknesses": ["Fire"], "buffedAttributes": ["Physical"]}}}
        """.utf8)
        let remote = try JSONDecoder().decode(TeamCombatCatalog.self, from: json)
        #expect(remote.agents[Self.yixuan]?.requires == [.etherVeil])
        let engine = TeamScoringEngine(overrides: remote)
        let boss = try #require(engine.boss(named: "Blasphemer"))
        #expect(boss.buffedAttributes == [.physical])
        let ye = engine.score([Self.ye, Self.zhao, Self.dialyn], against: boss)
        #expect(ye.reasons.contains { $0.kind == .attributeBuff && $0.consumer == Self.ye })
        let yixuan = engine.score([Self.yixuan, Self.juFufu, AgentID(1421)], against: boss)
        #expect(yixuan.reasons.contains { $0.kind == .missingEnabler && $0.effects == [.etherVeil] })
    }

    @Test func builtAgentsKeepTheUnbuiltBenchOutOfEveryBestTeam() throws {
        #expect(Set(Self.levels.keys) == Self.kaush)
        let allocator = EndgameTeamAllocator(scorer: scorer)
        let names = scorer.bosses.values.map(\.name).sorted()
        for start in 0..<(names.count - 2) {
            let rooms = try names[start..<(start + 3)].map { name in
                EndgameTeamAllocator.Encounter(id: name, profile: try #require(scorer.boss(named: name)))
            }
            let result = try allocator.allocate(roster: Self.roster(Self.levels), encounters: rooms, limit: 1)
            #expect(result.source == .strict)
            let fielded = try #require(result.options.first).teams.flatMap(\.agents)
            #expect(fielded.filter { Self.levels[$0, default: 0] < 50 } == [], "\(rooms.map(\.id))")
        }
    }

    @Test func aPinnedUnbuiltAgentShowsItsLevelGap() throws {
        let koleda = AgentID(1101)
        let room = EndgameTeamAllocator.Encounter(id: "Newborn Chain", profile: scorer.boss(for: Self.live[0]), pins: [koleda])
        let allocator = EndgameTeamAllocator(scorer: scorer)
        let leveled = try #require(try allocator.allocate(roster: Self.roster(Self.levels), encounters: [room], limit: 1)
            .options.first?.teams.first?.breakdown)
        let gaps = leveled.reasons.filter { $0.kind == .underleveled }
        #expect(gaps.map(\.consumer) == [koleda])
        #expect(gaps.map(\.points) == [-50])
        #expect(leveled.score == leveled.reasons.map(\.points).reduce(0, +))
        #expect(leveled.grade == .good)
    }

    @Test func aThinRosterAtOneLevelPlaysExactlyAsWithoutLevels() throws {
        let rooms = Self.live.map { EndgameTeamAllocator.Encounter(id: $0.bossName, profile: scorer.boss(for: $0)) }
        let allocator = EndgameTeamAllocator(scorer: scorer)
        let owned = Roster.starter.owned
        let even = Self.roster(Dictionary(owned.map { ($0, 40) }, uniquingKeysWith: { _, last in last }))
        let plain = try allocator.allocate(roster: owned, encounters: rooms, limit: 3)
        #expect(try allocator.allocate(roster: even, encounters: rooms, limit: 3) == plain)
        #expect(plain.options.first?.teams.map(\.agents.count) == [3, 3, 3])

        let mixed = Self.roster(Dictionary(owned.sorted().enumerated().map { ($1, $0 < 4 ? 40 : 20) }, uniquingKeysWith: { _, last in last }))
        let thin = try #require(try allocator.allocate(roster: mixed, encounters: rooms, limit: 3).options.first)
        #expect(Set(thin.teams.flatMap(\.agents)) == owned)
    }

    @Test func offElementCarriesTopOutAtGreatUnlessTheStageFavorsThem() throws {
        let yixuan = scorer.score([Self.yixuan, Self.juFufu, Self.lucia], against: blasphemer)
        #expect(yixuan.legality == .legal && yixuan.primaryCarry == Self.yixuan)
        #expect(yixuan.reasons.contains { $0.kind == .offElement && $0.consumer == Self.yixuan })
        #expect(yixuan.reasons.contains { $0.kind == .attributeBuff && $0.consumer == Self.yixuan })
        #expect(yixuan.grade == .excellent)

        let unbuffed = scorer.score([Self.ye, Self.zhao, Self.dialyn], against: blasphemer)
        #expect(unbuffed.legality == .legal && unbuffed.primaryCarry == Self.ye)
        #expect(!unbuffed.reasons.contains { $0.kind == .attributeBuff || $0.kind == .archetypeMatchup })
        #expect(unbuffed.score >= TeamScoreBreakdown.Grade.excellentMinimum && unbuffed.grade == .great)

        let miyabi = scorer.score([1031, 1091, 1331].map(AgentID.init(_:)), against: scorer.boss(for: Self.live[1]))
        #expect(miyabi.primaryCarry == AgentID(1091))
        #expect(miyabi.reasons.contains { $0.kind == .offElement } && miyabi.grade == .excellent)

        let ye = scorer.score([Self.ye, Self.zhao, Self.dialyn], against: try defiler())
        #expect(ye.reasons.contains { $0.kind == .elementWeakness } && ye.grade == .excellent)
    }

    @Test func aDisorderSubCarryWithNoAnomalyPartnerTopsOutAtGreat() throws {
        let newborn = scorer.boss(for: Self.live[0])
        let sunbringer = AgentID(1601), robin = AgentID(1661), vivian = AgentID(1331)
        let stranded = scorer.score([vivian, sunbringer, robin], against: newborn)
        #expect(stranded.legality == .legal && stranded.primaryCarry == sunbringer)
        #expect(stranded.grade == .great)
        let claret = scorer.score([AgentID(1611), sunbringer, robin], against: newborn)
        #expect(claret.grade == .excellent && claret.score > stranded.score, "\(claret.score) vs \(stranded.score)")

        let paired = scorer.score([AgentID(1561), vivian, AgentID(1581)], against: scorer.boss(for: Self.live[1]))
        #expect(paired.legality == .legal && paired.grade == .excellent)

        let disorder = TeamCombatCatalog.bundled.agents.filter { $0.value.supplies.contains(.disorder) }.keys
        for supplier in disorder.sorted() {
            let team = scorer.score([supplier, sunbringer, robin], against: newborn)
            guard team.legality == .legal, team.primaryCarry == sunbringer else { continue }
            #expect(team.grade != .excellent, "\(supplier)")
        }

        let rooms = Self.live.map { EndgameTeamAllocator.Encounter(id: $0.bossName, profile: scorer.boss(for: $0)) }
        let result = try EndgameTeamAllocator(scorer: scorer).allocate(roster: Self.kaush, encounters: rooms, limit: 10)
        // Clears field Ju Fufu beside Sunbringer and Robin six times as often as Claret.
        #expect(Set(try #require(result.options.first).teams[0].agents) == [Self.juFufu, sunbringer, robin])
        #expect(!result.options.flatMap(\.teams).contains { $0.agents.contains(vivian) && $0.agents.contains(sunbringer) && $0.breakdown.grade == .excellent })
    }

    @Test func defilerGivesYeShunguangZhaoAndOneStunner() throws {
        let rooms = Self.live.prefix(2).map { EndgameTeamAllocator.Encounter(id: $0.bossName, profile: scorer.boss(for: $0)) }
            + [.init(id: "The Defiler", profile: try defiler())]
        let result = try EndgameTeamAllocator(scorer: scorer).allocate(roster: Self.kaush, encounters: rooms, limit: 1)
        let defiler = try #require(result.options.first?.teams.last)
        #expect(defiler.breakdown.primaryCarry == Self.ye && defiler.breakdown.grade == .excellent)
        #expect(defiler.agents.contains(Self.zhao))
        #expect(Set(defiler.agents).intersection([Self.juFufu, Self.dialyn]).count == 1)
    }
}
