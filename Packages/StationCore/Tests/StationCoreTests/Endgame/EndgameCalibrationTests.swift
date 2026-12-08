import Testing
@testable import StationCore

struct EndgameCalibrationTests {
    enum Account: CaseIterable {
        case modern, legacy, supportStarved, anomaly, starter

        var roster: Set<AgentID> {
            let additions: [Int] = switch self {
            case .modern: [1601, 1661, 1581, 1561, 1371, 1091, 1321, 1331, 1411, 1311, 1481, 1101]
            case .legacy: [1091, 1321, 1161, 1311, 1221, 1371, 1421, 1151, 1131]
            case .supportStarved: [1091, 1321, 1371, 1101, 1281, 1421]
            case .anomaly: [1091, 1331, 1261, 1171, 1221, 1281, 1271, 1151]
            case .starter: [1061, 1121, 1131, 1151, 1281, 1111]
            }
            return Set(([1011, 1081, 1031] + additions).map(AgentID.init(_:)))
        }
    }

    @Test func phoenixAmplifiesVortexAndLuminize() throws {
        let scorer = TeamScoringEngine()
        let phoenix = AgentID(1641), remielle = AgentID(1581), velina = AgentID(1561)
        let boss = try #require(scorer.boss(named: "Scorched Horizon"))
        let team = scorer.score([remielle, velina, phoenix], against: boss)
        for partner in [velina, remielle] {
            #expect(team.reasons.contains { $0.supplier == phoenix && $0.consumer == partner &&
                $0.effects.contains { $0.rawValue == "Anomaly CRIT" } })
        }
        let substitute = scorer.score([remielle, velina, AgentID(1221)], against: boss)
        #expect(team.legality == .legal && team.score > substitute.score)
    }

    @Test func sunnaSuppliesYeShunguangsEtherVeil() {
        let sunna = AgentID(1491), ye = AgentID(1431)
        let team = TeamScoringEngine().score([ye, sunna, AgentID(1481)], against: .init())
        #expect(team.reasons.contains { $0.supplier == sunna && $0.consumer == ye &&
            $0.effects.contains { $0.rawValue == "Ether Veil" } })
    }

    @Test(arguments: Account.allCases) func rotationAndPulls(account: Account) throws {
        let scorer = TeamScoringEngine()
        let owned = account.roster
        let rooms = try ["Newborn Chain", "Scorched Horizon", "Blasphemer"].map {
            EndgameTeamAllocator.Encounter(id: $0, profile: try #require(scorer.boss(named: $0)))
        }
        let allocation = try EndgameTeamAllocator(scorer: scorer).allocate(roster: owned, encounters: rooms, limit: 1)
        let teams = try #require(allocation.options.first?.teams)
        let picks = RosterPullAdvisor(scorer: scorer).recommendations(for: owned).prefix(5).map(\.agentID)
        let names = { (ids: [AgentID]) in ids.compactMap { PublicCatalog.bundled.agent($0)?.name }.joined(separator: "/") }
        print("BENCH \(account) \(allocation.source): \(teams.map { names($0.agents) }.joined(separator: " | ")) ; \(names(picks))")
        #expect(Set(teams.flatMap(\.agents)).count == 9)
        #expect(Set(teams.flatMap(\.agents)).isSubset(of: owned))
        let priorities: [Int] = switch account {
        case .modern: [1641, 1611, 1571, 1621, 1631, 1431, 1391]
        case .legacy: [1601, 1611, 1561, 1641, 1631, 1591]
        case .supportStarved: [1311, 1411, 1451, 1491]
        case .anomaly: [1411, 1561, 1581]
        case .starter: [1601, 1431, 1611, 1631, 1591, 1641]
        }
        #expect(!Set(priorities.map(AgentID.init(_:))).isDisjoint(with: picks))
    }
}
