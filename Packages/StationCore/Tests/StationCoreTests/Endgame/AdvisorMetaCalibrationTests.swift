import Foundation
import Testing
@testable import StationCore

@Suite("Advisor Meta Calibration & 6-Shape Stress Matrix")
struct AdvisorMetaCalibrationTests {
    private let catalog = PublicCatalog.bundled
    private let scorer = TeamScoringEngine()

    private func id(_ name: String) throws -> AgentID {
        try #require(catalog.agents.first { $0.name == name }, "Missing catalog agent \(name)").id
    }

    private func owned(_ names: [String], extraIDs: [AgentID] = []) throws -> Set<AgentID> {
        try Set(names.map(id) + extraIDs)
    }

    private func stages(for bossNames: [String]) throws -> [DeadlyAssaultStageBrief] {
        try bossNames.map { name in
            let profile = try #require(scorer.boss(named: name), "Missing boss profile \(name)")
            return DeadlyAssaultStageBrief(
                mode: .trial, bossName: name, enemyLevel: 70,
                weaknesses: Array(profile.weaknesses), resistances: Array(profile.resistances),
                suggestedSpecialty: nil, stageMechanic: .init(paragraphs: []),
                performanceRule: .init(paragraphs: []), targetScores: []
            )
        }
    }

    private func assertOptionInvariants(
        _ result: EndgameTeamAllocator.Result,
        owned: Set<AgentID>,
        encounters: [EndgameTeamAllocator.Encounter]
    ) throws {
        let mode: TeamScoringMode = result.source == .strict ? .strict : .lenient
        #expect(!result.options.isEmpty)
        for option in result.options {
            let fielded = option.teams.flatMap(\.agents)
            #expect(Set(fielded).count == fielded.count)
            #expect(Set(fielded).isSubset(of: owned))
            #expect(option.teams.map(\.encounterID) == encounters.map(\.id))
            #expect(option.score == option.teams.reduce(0) { $0 + $1.breakdown.score })
            for (team, room) in zip(option.teams, encounters) {
                #expect(team.breakdown.score == team.breakdown.reasons.reduce(0) { $0 + $1.points })
                #expect(team.breakdown == scorer.score(team.agents, against: room.profile, mode: mode))
            }
        }
    }

    // MARK: - 6-Shape Roster Stress Matrix

    @Test("Shape 1: Stacked 3.4 meta fields 3 Excellent squads and ranks T0 Roxy above T1/unranked gap fillers")
    func stacked34MetaRoster() throws {
        let roster = try owned([
            "Sunbringer", "Robin", "Velina", "Remielle", "Yixuan", "Lucia", "Dialyn", "Ju Fufu",
            "Miyabi", "Yuzuha", "Vivian", "Ye Shunguang", "Zhao", "Astra Yao", "Evelyn",
            "Nicole", "Koleda", "Anby",
        ], extraIDs: [AgentID(1261)])
        let rooms = try stages(for: ["Newborn Chain", "Scorched Horizon", "Blasphemer"]).map {
            EndgameTeamAllocator.Encounter(id: $0.bossName, profile: scorer.boss(for: $0))
        }
        let result = try EndgameTeamAllocator(scorer: scorer).allocate(roster: roster, encounters: rooms, limit: 3)
        try assertOptionInvariants(result, owned: roster, encounters: rooms)
        #expect(result.source == .strict)

        let top = try #require(result.options.first)
        #expect(top.teams.map(\.breakdown.grade) == [.excellent, .excellent, .excellent])
        #expect(try Set(top.teams[0].agents) == Set([id("Ju Fufu"), id("Sunbringer"), id("Robin")]))

        let picks = RosterPullAdvisor(scorer: scorer).recommendations(for: roster)
        let top10 = picks.prefix(10).compactMap { catalog.agent($0.agentID)?.name }
        #expect(top10.first == "Claret", "\(top10)")
        let roxyIndex = try #require(picks.firstIndex { catalog.agent($0.agentID)?.name == "Roxy" })
        let normaIndex = try #require(picks.firstIndex { catalog.agent($0.agentID)?.name == "Norma" })
        let harumasaIndex = try #require(picks.firstIndex { catalog.agent($0.agentID)?.name == "Harumasa" })
        let kafkaIndex = try #require(picks.firstIndex { catalog.agent($0.agentID)?.name == "Kafka" })
        // Ju Fufu already stuns for Sunbringer, so Roxy no longer leads the pack. Every T0 still outranks T1 fillers.
        #expect(max(roxyIndex, normaIndex) < min(harumasaIndex, kafkaIndex), "\(top10)")
    }

    @Test("Shape 2: Legacy 1.x-2.x account grades honestly and prioritizes Armorer + Void Hunter upgrades")
    func legacy1x2xRoster() throws {
        let roster = try owned([
            "Miyabi", "Yanagi", "Evelyn", "Lighter", "Astra Yao", "Ellen", "Lycaon", "Soukaku",
            "Zhu Yuan", "Qingyi", "Nicole", "Burnice", "Caesar", "Lucy", "Anby", "Billy",
        ])
        let rooms = try stages(for: ["Newborn Chain", "Scorched Horizon", "Blasphemer"]).map {
            EndgameTeamAllocator.Encounter(id: $0.bossName, profile: scorer.boss(for: $0))
        }
        let result = try EndgameTeamAllocator(scorer: scorer).allocate(roster: roster, encounters: rooms, limit: 3)
        try assertOptionInvariants(result, owned: roster, encounters: rooms)
        #expect(result.source == .strict)

        let top = try #require(result.options.first)
        #expect(try top.teams[0].breakdown.primaryCarry == id("Evelyn"))
        #expect(top.teams[0].breakdown.grade == .good)
        #expect(try top.teams[1].breakdown.primaryCarry == id("Miyabi"))
        #expect(top.teams[1].breakdown.grade == .excellent)

        let top4 = RosterPullAdvisor(scorer: scorer).recommendations(for: roster).prefix(4)
            .compactMap { catalog.agent($0.agentID)?.name }
        #expect(top4.first == "Sunbringer", "\(top4)")
        #expect(Set(top4.prefix(3)) == ["Sunbringer", "Claret", "Yixuan"], "\(top4)")
    }

    @Test("Shape 3: Support-starved roster avoids resisted Billy over Anby, caps unmet Ye Shunguang, and ranks supports Top 5")
    func supportStarvedRoster() throws {
        let roster = try owned([
            "Miyabi", "Yixuan", "Evelyn", "Ye Shunguang", "Koleda", "Lycaon", "Nicole",
            "Pan Yinhu", "Anby", "Piper", "Billy",
        ])
        let rooms = try stages(for: ["Newborn Chain", "Scorched Horizon", "Blasphemer"]).map {
            EndgameTeamAllocator.Encounter(id: $0.bossName, profile: scorer.boss(for: $0))
        }
        let result = try EndgameTeamAllocator(scorer: scorer).allocate(roster: roster, encounters: rooms, limit: 3)
        try assertOptionInvariants(result, owned: roster, encounters: rooms)
        #expect(result.source == .strict)

        let top = try #require(result.options.first)
        // Piper joins Miyabi since 3.1, which leaves Nicole for Evelyn and keeps unveiled Ye Shunguang on the bench.
        #expect(try top.teams.map { Set($0.agents) } == [
            Set([id("Anby"), id("Nicole"), id("Evelyn")]),
            Set([id("Miyabi"), id("Lycaon"), id("Piper")]),
            Set([id("Koleda"), id("Yixuan"), id("Pan Yinhu")]),
        ])
        #expect(top.teams.map(\.breakdown.grade) == [.good, .good, .great])
        let newborn = rooms[0].profile
        let unveiled = try scorer.score([id("Piper"), id("Pan Yinhu"), id("Ye Shunguang")], against: newborn)
        #expect(unveiled.grade == .ok)
        #expect(unveiled.reasons.contains { $0.kind == .missingEnabler && $0.points == -16 })
        // Anby + Nicole + Miyabi beats resisted Billy + Nicole + Miyabi on Scorched Horizon.
        let scorched = try EndgameTeamAllocator(scorer: scorer).allocate(
            roster: owned(["Anby", "Billy", "Nicole", "Miyabi"]), encounters: [rooms[1]], limit: 1)
        #expect(try Set(#require(scorched.options.first?.teams.first).agents) == Set([id("Anby"), id("Nicole"), id("Miyabi")]))

        let top5 = RosterPullAdvisor(scorer: scorer).recommendations(for: roster).prefix(5)
            .compactMap { catalog.agent($0.agentID)?.name }
        #expect(Set(top5) == ["Sunna", "Zhao", "Lucia", "Yuzuha", "Astra Yao"], "\(top5)")
    }

    @Test("Shape 4: Anomaly-heavy account fields 3 strict Anomaly squads and recommends non-Anomaly meta carries")
    func anomalyHeavyRoster() throws {
        let roster = try owned([
            "Miyabi", "Yanagi", "Burnice", "Vivian", "Alice", "Yuzuha", "Piper",
            "Nicole", "Lucy", "Seth", "Anby", "Billy",
        ], extraIDs: [AgentID(1261)])
        let rooms = try stages(for: ["Newborn Chain", "Scorched Horizon", "Blasphemer"]).map {
            EndgameTeamAllocator.Encounter(id: $0.bossName, profile: scorer.boss(for: $0))
        }
        let result = try EndgameTeamAllocator(scorer: scorer).allocate(roster: roster, encounters: rooms, limit: 3)
        try assertOptionInvariants(result, owned: roster, encounters: rooms)
        #expect(result.source == .strict)

        let top = try #require(result.options.first)
        #expect(try top.teams[1].breakdown.primaryCarry == id("Miyabi"))
        #expect(top.teams[1].breakdown.grade == .excellent)

        let top4 = RosterPullAdvisor(scorer: scorer).recommendations(for: roster).prefix(4)
            .compactMap { catalog.agent($0.agentID)?.name }
        #expect(Set(top4).isSuperset(of: ["Yixuan", "Sunbringer", "Claret"]), "\(top4)")
    }

    @Test("Shape 5: Thin F2P A-rank account stays honestly graded while keeping titled Void Hunters at the top")
    func thinF2PARankRoster() throws {
        let roster = try owned([
            "Nicole", "Anby", "Billy", "Corin", "Soukaku", "Lucy", "Piper", "Ben", "Pulchra", "Pan Yinhu",
        ])
        let rooms = try stages(for: ["Newborn Chain", "Scorched Horizon", "Blasphemer"]).map {
            EndgameTeamAllocator.Encounter(id: $0.bossName, profile: scorer.boss(for: $0))
        }
        let result = try EndgameTeamAllocator(scorer: scorer).allocate(roster: roster, encounters: rooms, limit: 3)
        try assertOptionInvariants(result, owned: roster, encounters: rooms)
        #expect(result.source == .greedyFallback)

        let top = try #require(result.options.first)
        #expect(top.teams.allSatisfy { [.ok, .weak].contains($0.breakdown.grade) })

        let top10 = RosterPullAdvisor(scorer: scorer).recommendations(for: roster).prefix(10)
            .compactMap { catalog.agent($0.agentID)?.name }
        #expect(top10.first == "Sunbringer", "\(top10)")
        #expect(top10.contains("Yixuan") && top10.contains("Miyabi"), "\(top10)")
    }

    @Test func fullyMaskedStagesUseTheirLiveAffinitiesInBothAdvisorAndScan() throws {
        let partners = try owned(["Astra Yao", "Lighter"])
        let candidate = try id("Evelyn")
        for resisted in [false, true] {
            let stage = DeadlyAssaultStageBrief(
                mode: .trial, bossName: "???", enemyLevel: 70,
                weaknesses: resisted ? [] : [.fire], resistances: resisted ? [.fire] : [],
                suggestedSpecialty: nil, stageMechanic: .init(paragraphs: []),
                performanceRule: .init(paragraphs: []), targetScores: []
            )
            let cycle = DeadlyAssaultCycleBrief(cycleId: "masked", startsAt: .distantPast, endsAt: .distantFuture,
                                                artworkURL: nil, selectableBuffs: [], stages: [stage], savedAt: nil)
            let advisor = RosterPullAdvisor(scorer: scorer, currentAssault: cycle)
            let pick = try #require(advisor.recommendations(for: partners, candidates: [candidate]).first)
            let room = EndgameTeamAllocator.Encounter(id: stage.bossName, profile: scorer.boss(for: stage))
            let scan = try EndgameTeamAllocator(scorer: scorer).allocate(roster: partners.union([candidate]),
                                                                        encounters: [room], limit: 1)
            #expect((scan.source == .strict) == !resisted)
            #expect(pick.openedMatchups.contains("???") == (scan.source == .strict))
        }
    }

    @Test("Shape 6: Resisted-element and masked ??? bosses preserve spoiler masking and never over-grade resisted carries")
    func resistedAndMaskedBossScenario() throws {
        let roster = try owned([
            "Miyabi", "Yixuan", "Evelyn", "Astra Yao", "Lighter", "Nicole", "Pan Yinhu",
            "Lycaon", "Soukaku", "Koleda", "Lucy", "Anby",
        ])
        let bossStages = try stages(for: [
            "Newborn Chain - ???",
            "Miasma Priest",
            "Primordial Nightmare - \"The Creator\"",
        ])
        let cycle = DeadlyAssaultCycleBrief(
            cycleId: "3.4", startsAt: .distantPast, endsAt: .distantFuture,
            artworkURL: nil, selectableBuffs: [], stages: bossStages, savedAt: nil
        )
        let matched = cycle.matchingStages(
            [("???", [.fire]), ("Miasma Priest", [.ether]), ("Primordial Nightmare - \"The Creator\"", [.physical])],
            mode: .trial, catalog: catalog.endgame
        )
        #expect(matched.first??.bossName == "Newborn Chain - ???")
        #expect(matched.first??.bossName.contains("???") == true)

        let advisor = RosterPullAdvisor(scorer: scorer, currentAssault: cycle)
        let picks = try advisor.recommendations(for: owned(["Astra Yao", "Lighter"]), candidates: [id("Evelyn")])
        let openings = try #require(picks.first).openedMatchups
        #expect(openings.filter { $0.hasPrefix("Newborn Chain") } == ["Newborn Chain - ???"])

        let rooms = try matched.map { stage in
            let resolved = try #require(stage)
            return EndgameTeamAllocator.Encounter(id: resolved.bossName, profile: scorer.boss(for: resolved))
        }
        let allocator = EndgameTeamAllocator(scorer: scorer)
        let result = try allocator.allocate(roster: roster, encounters: rooms, limit: 3)
        try assertOptionInvariants(result, owned: roster, encounters: rooms)
        #expect(result.source == .greedyFallback)

        let top = try #require(result.options.first)
        #expect(top.teams[0].encounterID == "Newborn Chain - ???")
        #expect(try top.teams[0].breakdown.primaryCarry == id("Evelyn"))
        #expect(try top.teams[1].breakdown.primaryCarry == id("Yixuan"))
        #expect(top.teams[2].breakdown.grade == .weak)
        #expect(top.teams[2].breakdown.reasons.contains { $0.kind == .resistedCarry })

        // Resisted primary carry on a non-shilled boss never grades Good or higher in lenient fallback.
        let resistedCases: [([String], String)] = [
            (["Yixuan", "Lucia", "Dialyn"], "Primordial Nightmare - \"The Creator\""),
            (["Ye Shunguang", "Sunna", "Dialyn"], "Sacrifice - Bringer"),
            (["Miyabi", "Lycaon", "Soukaku"], "Newborn Chain - ???"),
            (["Miyabi", "Astra Yao", "Yuzuha"], "Integrated - Kusarikku"),
        ]
        for (teamNames, bossName) in resistedCases {
            let teamIDs = try teamNames.map(id)
            let boss = try #require(scorer.boss(named: bossName))
            let lenient = scorer.score(teamIDs, against: boss, mode: .lenient)
            #expect(lenient.legality == .lenient)
            #expect([.ok, .weak].contains(lenient.grade), "\(bossName): \(lenient.grade) (\(lenient.score))")
            #expect(lenient.score == lenient.reasons.reduce(0) { $0 + $1.points })

            let fallback = try allocator.allocate(
                roster: Set(teamIDs), encounters: [.init(id: bossName, profile: boss)], limit: 1
            )
            #expect(fallback.source == .greedyFallback)
            #expect(fallback.options.first?.teams.first?.breakdown == lenient)
        }
    }

    // MARK: - Targeted Drift Regressions

    @Test("Armorer carries receive CRIT synergy from Roxy, Ju Fufu, Astra Yao, and Nicole")
    func armorerCarriesConsumeCritSynergy() throws {
        let fire = BossMatchupProfile(weaknesses: [.fire])
        let sunbringer = try id("Sunbringer"), robin = try id("Robin"), roxy = try id("Roxy"), koleda = try id("Koleda")
        let withRoxy = scorer.score([sunbringer, robin, roxy], against: fire)
        let withKoleda = scorer.score([sunbringer, robin, koleda], against: fire)
        #expect(withRoxy.legality == .legal && withKoleda.legality == .legal)
        #expect(withRoxy.reasons.contains { $0.supplier == roxy && $0.consumer == sunbringer && $0.effects.contains(.crit) })
        #expect(withRoxy.score > withKoleda.score)
        #expect(withRoxy.score == withRoxy.reasons.reduce(0) { $0 + $1.points })
    }

    @Test("Missing mandatory kit enabler caps grade at Great even on-element")
    func missingMandatoryEnablerCapsAtGreat() throws {
        let defiler = try #require(scorer.boss(named: "The Defiler"))
        let unenabled = try scorer.score([id("Ye Shunguang"), id("Dialyn"), id("Astra Yao")], against: defiler)
        let enabled = try scorer.score([id("Ye Shunguang"), id("Dialyn"), id("Sunna")], against: defiler)
        #expect(unenabled.legality == .legal && enabled.legality == .legal)
        #expect(unenabled.reasons.contains { $0.kind == .missingEnabler && $0.effects == [.etherVeil] && $0.points == -16 })
        #expect(unenabled.grade == .great, "Unveiled Ye Shunguang must cap below Excellent: \(unenabled.score)")
        #expect(enabled.grade == .excellent)
        #expect(enabled.score > unenabled.score)
    }

    @Test("Resisted secondary carry strips damage buffs while keeping Anomaly reaction buildup")
    func resistedSecondaryCarryFiltersDamageBuffsOnly() throws {
        let scorched = try #require(scorer.boss(named: "Scorched Horizon"))
        let billyTeam = try scorer.score([id("Nicole"), id("Billy"), id("Miyabi")], against: scorched)
        let nicole = try id("Nicole"), billy = try id("Billy")
        #expect(!billyTeam.reasons.contains { $0.supplier == nicole && $0.consumer == billy })
        #expect(billyTeam.score == billyTeam.reasons.reduce(0) { $0 + $1.points })

        let fiend = try #require(scorer.boss(named: "Miasmic Fiend - Unfathomable"))
        let burnice = try id("Burnice"), nangong = try id("Nangong Yu"), aria = try id("Aria")
        let disorderTeam = scorer.score([burnice, aria, nangong], against: fiend)
        #expect(disorderTeam.grade == .excellent)
        #expect(disorderTeam.reasons.contains {
            $0.supplier == nangong && $0.consumer == burnice && $0.effects.contains(.disorder)
        })
    }
}
