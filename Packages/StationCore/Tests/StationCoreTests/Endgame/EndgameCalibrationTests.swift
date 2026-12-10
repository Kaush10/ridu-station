import Testing
@testable import StationCore

struct EndgameCalibrationTests {
    enum Account: CaseIterable {
        case modern, legacy, supportStarved, anomaly, starter

        var roster: Set<AgentID> {
            let additions: [GradingAgent] = switch self {
            case .modern: [.sunbringer, .robin, .remielle, .velina, .yixuan, .miyabi, .evelyn, .vivian,
                           .yuzuha, .astraYao, .dialyn, .koleda]
            case .legacy: [.miyabi, .evelyn, .lighter, .astraYao, .yanagi, .yixuan, .panYinhu, .lucy, .soukaku]
            case .supportStarved: [.miyabi, .evelyn, .yixuan, .koleda, .piper, .panYinhu]
            case .anomaly: [.miyabi, .vivian, .ratThiren, .burnice, .yanagi, .piper, .seth, .lucy]
            case .starter: [.corin, .ben, .soukaku, .lucy, .piper, .anton]
            }
            return Set(([.anby, .billy, .nicole] + additions).map(\.id))
        }
    }

    @Test func phoenixAmplifiesVortexAndLuminize() throws {
        let scorer = TeamScoringEngine()
        let phoenix = AgentID(1641), remielle = AgentID(1581), velina = AgentID(1561)
        let boss = try #require(scorer.boss(named: "Scorched Horizon"))
        let team = scorer.score([remielle, velina, phoenix], against: boss)
        for partner in [velina, remielle] {
            #expect(team.reasons.contains { $0.supplier == phoenix && $0.consumer == partner &&
                $0.effects.contains(.anomalyCrit) })
        }
        let evelyn = AgentID(1321)
        let mixed = scorer.score([phoenix, evelyn, AgentID(1311)], against: boss, mode: .lenient)
        #expect(!mixed.reasons.contains { $0.supplier == phoenix && $0.consumer == evelyn && $0.effects.contains(.fireDamage) })
        let substitute = scorer.score([remielle, velina, AgentID(1221)], against: boss)
        #expect(team.legality == .legal && team.score > substitute.score)
    }

    @Test func sunnaSuppliesYeShunguangsEtherVeil() {
        let sunna = AgentID(1491), ye = AgentID(1431)
        let team = TeamScoringEngine().score([ye, sunna, AgentID(1481)], against: .init())
        #expect(team.reasons.contains { $0.supplier == sunna && $0.consumer == ye &&
            $0.effects.contains(.etherVeil) })
    }

    @Test func sigridOutranksOlderIceAttackersWithTheSamePartners() {
        let scorer = TeamScoringEngine()
        let boss = BossMatchupProfile(weaknesses: [.ice])
        func withLycaonAndSoukaku(_ carry: Int) -> TeamScoreBreakdown {
            scorer.score([AgentID(carry), AgentID(1141), AgentID(1131)], against: boss)
        }
        let sigrid = withLycaonAndSoukaku(1591)
        for other in [1191, 1291] {
            let older = withLycaonAndSoukaku(other)
            #expect(sigrid.legality == .legal && older.legality == .legal)
            #expect(sigrid.score > older.score)
        }
    }

    @Test(arguments: Account.allCases) func rotationAndPulls(account: Account) throws {
        let scorer = TeamScoringEngine()
        let catalog = PublicCatalog.bundled
        let owned = account.roster
        let rooms = try ["Newborn Chain", "Scorched Horizon", "Blasphemer"].map {
            EndgameTeamAllocator.Encounter(id: $0, profile: try #require(scorer.boss(named: $0)))
        }
        let allocation = try EndgameTeamAllocator(scorer: scorer).allocate(roster: owned, encounters: rooms, limit: 1)
        let teams = try #require(allocation.options.first?.teams)
        let picks = RosterPullAdvisor(scorer: scorer).recommendations(for: owned).prefix(5).map(\.agentID)
        func names(_ ids: [AgentID]) -> [String] { ids.compactMap { catalog.agent($0)?.name } }
        let squads = teams.map { names($0.agents) }
        let pulls = names(picks)
        #expect(Set(teams.flatMap(\.agents)).count == 9)
        #expect(Set(teams.flatMap(\.agents)).isSubset(of: owned))
        #expect(Set(picks).isDisjoint(with: owned) && pulls.count == 5)
        switch account {
        case .modern:
            #expect(Set(["Sunbringer", "Robin"]).isSubset(of: squads[0]))
            #expect(Set(["Velina", "Remielle"]).isSubset(of: squads[2]))
            #expect(pulls.contains("Cissia") && !pulls.contains("Anton"))
        case .legacy:
            #expect(allocation.source == .strict && squads[1].contains("Miyabi"))
            #expect(!Set(["Norma", "Remielle", "Velina", "Sunbringer", "Claret"]).isDisjoint(with: pulls.prefix(3)))
        case .supportStarved:
            #expect(allocation.source == .greedyFallback)
            #expect(squads.contains { Set(["Yixuan", "Pan Yinhu"]).isSubset(of: $0) })
            // Koleda's Rupture trigger already gives Yixuan a legal stunner, so a support now ranks fifth.
            #expect(!Set(["Astra Yao", "Yuzuha", "Lucia", "Sunna"]).isDisjoint(with: pulls))
        case .anomaly:
            #expect(allocation.source == .strict)
            #expect(squads.contains { Set(["Miyabi", "Vivian"]).isSubset(of: $0) })
            // Vivian's same-attribute trigger with Nicole lifts Yixuan into the top three beside Sunbringer.
            #expect(Set(pulls.prefix(4)).isSuperset(of: ["Sunbringer", "Claret", "Yixuan"]))
        case .starter:
            #expect(allocation.source == .greedyFallback)
            #expect(!Set(["Sunbringer", "Phoenix", "Claret", "Severian", "Ye Shunguang"]).isDisjoint(with: pulls))
            #expect(pulls.contains("Miyabi"))
        }
    }
}
