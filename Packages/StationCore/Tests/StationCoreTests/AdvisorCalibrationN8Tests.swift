import Foundation
import Testing
@testable import StationCore

@Suite("Advisor & Allocator Calibration")
struct AdvisorCalibrationN8Tests {
    private let catalog = PublicCatalog.bundled

    private func id(named name: String) throws -> AgentID {
        try #require(catalog.agents.first { $0.name == name }).id
    }

    private func roster(_ names: [String], extraIDs: [AgentID] = []) throws -> AgentRoster {
        let namedAgents = try names.map { name in
            try #require(catalog.agents.first { $0.name == name })
        }
        let extraAgents = try extraIDs.map { id in
            try #require(catalog.agent(id))
        }
        let summaries = (namedAgents + extraAgents).map { agent in
            HoYoLABAgentSummary(id: agent.id, name: agent.name, level: 60, mindscape: 0,
                                rarity: agent.rarity, attribute: agent.attribute, specialty: agent.specialty)
        }
        var roster = AgentRoster()
        roster.recordAgents(summaries, readAt: .distantPast)
        return roster
    }

    // MARK: - Bug #1: Allocator ranks by (graded, score), not uncapped raw score

    @Test("Shiyu 2-team prefers on-element Excellent over uncapped off-element Great")
    func allocatorPrefersGradedExcellentOverCappedRawScore() throws {
        let scorer = TeamScoringEngine(catalog: catalog)
        let allocator = EndgameTeamAllocator(scorer: scorer)
        let modern = try roster([
            "Sunbringer", "Robin", "Koleda", "Miyabi", "Yuzuha", "Vivian",
            "Yixuan", "Dialyn", "Astra Yao", "Nicole", "Evelyn", "Velina", "Remielle", "Anby",
        ])
        let half1 = BossMatchupProfile(weaknesses: [.fire, .physical], resistances: [.ice])
        let half2 = BossMatchupProfile(weaknesses: [.ice, .ether], resistances: [.fire])

        let result = try allocator.allocate(
            roster: modern,
            encounters: [
                .init(id: "1", profile: half1),
                .init(id: "2", profile: half2),
            ],
            limit: 1,
            mode: .ranked
        )
        let top = try #require(result.options.first)
        let team1 = try #require(top.teams.first { $0.encounterID == "1" })
        let team2 = try #require(top.teams.first { $0.encounterID == "2" })
        // On-element Fire team (graded 116, Excellent) must beat off-element Velina+Remielle+Vivian (capped 115 Great).
        let expectedFireTeam = try Set([id(named: "Sunbringer"), id(named: "Robin"), id(named: "Koleda")])
        #expect(team1.breakdown.grade == .excellent)
        #expect(team2.breakdown.grade == .excellent)
        #expect(Set(team1.agents) == expectedFireTeam)
    }

    // MARK: - Bug #2: RosterPullAdvisor carry-breadth calibration & free/standard/A-rank exclusion

    @Test("Support-starved roster ranks at least one limited S-rank support in Top 3")
    func pullAdvisorPrioritizesSupportWhenSupportStarved() throws {
        let scorer = TeamScoringEngine(catalog: catalog)
        let supportStarved = try roster([
            "Miyabi", "Yixuan", "Evelyn", "Anby", "Koleda", "Nicole", "Pan Yinhu", "Billy", "Piper",
        ])
        let picks = RosterPullAdvisor(scorer: scorer).recommendations(for: supportStarved)
        let top3 = picks.prefix(3)
        let hasLimitedSupport = top3.contains { pick in
            let profile = scorer.profile(for: pick.agentID)
            let isStandard = catalog.standardPool.agents.contains(pick.agentID)
            let isSRank = catalog.agent(pick.agentID)?.rarity == .s
            return profile?.role == .support && isSRank && !isStandard
        }
        #expect(hasLimitedSupport, "Expected a limited Support in Top 3 for a roster with 0 limited supports")
    }

    @Test("Two Armorers without a limited support put Robin, a Defense support, first")
    func pullAdvisorCreditsDefenseSupportsWhenSupportStarved() throws {
        let armorers = try roster([
            "Sunbringer", "Claret", "Koleda", "Soukaku", "Lucy", "Pulchra", "Pan Yinhu", "Nicole", "Anby", "Billy",
        ])
        let picks = RosterPullAdvisor(scorer: TeamScoringEngine(catalog: catalog)).recommendations(for: armorers)
        let names = picks.prefix(8).compactMap { catalog.agent($0.agentID)?.name }
        #expect(names.first == "Robin", "\(names)")
    }

    @Test("Pull Advisor excludes permanently free story unit Pyrois and standard/A-rank agents")
    func pullAdvisorExcludesUnpullableFreeAndStandardAgents() throws {
        let scorer = TeamScoringEngine(catalog: catalog)
        let anomalyRoster = try roster([
            "Miyabi", "Yanagi", "Burnice", "Vivian", "Piper", "Nicole", "Lucy", "Seth", "Anby", "Billy",
        ], extraIDs: [AgentID(1261)])
        let picks = RosterPullAdvisor(scorer: scorer).recommendations(for: anomalyRoster)
        let recommendedIDs = Set(picks.map(\.agentID))
        #expect(!recommendedIDs.contains(AgentID(1551)), "Pyrois (1551) is a free story unit and must not be recommended as a pull")
        #expect(recommendedIDs.isDisjoint(with: Set(catalog.standardPool.agents)),
                "Standard banner S-ranks must not appear in default Pull Advisor recommendations")
        #expect(picks.allSatisfy { catalog.agent($0.agentID)?.rarity == .s },
                "A-rank agents must not appear in default limited Pull Advisor recommendations")
    }

    @Test("Pull Advisor boosts Ether Veil enablers for Ye Shunguang accounts and discounts unmet requires")
    func pullAdvisorBoostsEtherVeilEnablersAndDiscountsUnmetRequires() throws {
        let scorer = TeamScoringEngine(catalog: catalog)
        let advisor = RosterPullAdvisor(scorer: scorer)

        let ruptureAttack = try roster([
            "Yidhari", "Ye Shunguang", "Evelyn", "Dialyn", "Lighter", "Lycaon",
            "Astra Yao", "Soukaku", "Nicole", "Anby", "Billy",
        ])
        let top3Rupture = Set(advisor.recommendations(for: ruptureAttack).prefix(3).map(\.agentID))
        let etherVeilEnablers = try Set([id(named: "Lucia"), id(named: "Sunna"), id(named: "Zhao")])
        #expect(!top3Rupture.isDisjoint(with: etherVeilEnablers),
                "Expected an Ether Veil enabler (Lucia, Sunna, or Zhao) in Top 3 for a Ye Shunguang roster")

        let modern = try roster([
            "Sunbringer", "Robin", "Koleda", "Miyabi", "Yuzuha", "Vivian",
            "Yixuan", "Dialyn", "Astra Yao", "Nicole", "Evelyn", "Velina", "Remielle", "Anby", "Billy",
        ])
        let modernPicks = advisor.recommendations(for: modern)
        let yeShunguang = try id(named: "Ye Shunguang")
        let sigrid = try id(named: "Sigrid")
        #expect(modernPicks.first?.agentID != yeShunguang,
                "Ye Shunguang should not rank #1 on an account with zero Ether Veil enablers")
        #expect(!modernPicks.prefix(6).map(\.agentID).contains(sigrid),
                "Overlap-only carry Sigrid should not rank in Top 6 on a deep modern roster")
    }

    // MARK: - Bug #4: PullPlanner.adoptImported guards gapped open streaks >= hardPity

    @Test("adoptImported skips gapped open streak >= hardPity so simulate() and markPulled() never throw")
    func adoptImportedDoesNotBreakSimulationOnGappedHistory() throws {
        // 95 A/B-rank pulls on Exclusive with 0 S-ranks (simulates purged S-rank gap)
        let records: [PullRecord] = (1...95).map { idx in
            let rarity: Rarity = idx % 10 == 0 ? .a : .b
            let seconds = TimeInterval(1_700_000_000) + TimeInterval(idx * 60)
            return PullRecord(id: PullID(rawValue: UInt64(idx)),
                              channel: .exclusive,
                              itemID: 1011,
                              name: "Anby",
                              kind: .agent,
                              rarity: rarity,
                              time: Date(timeIntervalSince1970: seconds))
        }
        let history = PullHistory(records: records)
        let summary = history.summary(of: .exclusive, standardPool: catalog.standardPool.itemIDs)
        #expect(summary.isPityExact == false)
        #expect(summary.pity == 95)
        #expect(summary.verifiedGachaPity == nil)

        var planner = PullPlanner()
        let created = planner.createPlan(name: "Test", goals: [.generic(channel: .exclusive)])
        let goalID = try #require(created.goals.first?.id)
        planner.adoptImported(history, standardPool: catalog.standardPool.itemIDs, at: .now)

        let storedPity = planner.pity(on: .exclusive)
        #expect(storedPity.pulls < PityModel.exclusive.hardPity)
        // Neither simulate() nor markPulled() may throw PullPlanError.pityOutOfRange(.exclusive).
        let report = try planner.simulate(budget: 80)
        #expect(report.summary.rawProbability > 0)
        try planner.markPulled(goalID: goalID, pityAtPull: 40, at: .now)
    }

    // MARK: - Bug #5: Triple-Anomaly diminishing returns prevent raw score inflation

    @Test("Triple-Anomaly diminishing returns keep anti-Anomaly scoring calibrated and order-invariant")
    func tripleAnomalyDiminishingReturnsPreventMiasmaPriestInflation() throws {
        let scorer = TeamScoringEngine(catalog: catalog)
        let allocator = EndgameTeamAllocator(scorer: scorer)

        let priest = try #require(scorer.boss(named: "Miasma Priest"))
        let tripleAntiAnomaly = try [id(named: "Burnice"), AgentID(1261), id(named: "Vivian")]
        let priestBreakdown = scorer.score(tripleAntiAnomaly, against: priest)
        #expect(priestBreakdown.legality == .legal)
        #expect(priestBreakdown.grade == .ok, "Triple Anomaly against anti-Anomaly Miasma Priest should not grade Good")
        #expect(priestBreakdown.score == priestBreakdown.reasons.reduce(0) { $0 + $1.points })

        let neutral = BossMatchupProfile()
        let tripleNeutral = try [id(named: "Vivian"), id(named: "Velina"), id(named: "Remielle")]
        let baseline = scorer.score(tripleNeutral, against: neutral)
        #expect(baseline.score == 143)
        #expect(baseline.score == baseline.reasons.reduce(0) { $0 + $1.points })

        // Verify permutation invariance and parity between evaluate() and allocator evaluateFast().
        let permutations: [[AgentID]] = [
            [tripleNeutral[0], tripleNeutral[1], tripleNeutral[2]],
            [tripleNeutral[0], tripleNeutral[2], tripleNeutral[1]],
            [tripleNeutral[1], tripleNeutral[0], tripleNeutral[2]],
            [tripleNeutral[1], tripleNeutral[2], tripleNeutral[0]],
            [tripleNeutral[2], tripleNeutral[0], tripleNeutral[1]],
            [tripleNeutral[2], tripleNeutral[1], tripleNeutral[0]],
        ]
        for ordering in permutations {
            #expect(scorer.score(ordering, against: neutral).score == baseline.score)
        }
        let allocated = try allocator.allocate(roster: Set(tripleNeutral),
                                               encounters: [.init(id: "neutral", profile: neutral)], limit: 1)
        #expect(allocated.options.first?.score == baseline.score)
    }

    // MARK: - Bug #6: Integrated - Kusarikku combat profile

    @Test("Bundled boss roster includes Integrated - Kusarikku combat profile")
    func integratedKusarikkuHasCombatProfile() throws {
        let scorer = TeamScoringEngine(catalog: catalog)
        let profile = try #require(scorer.boss(named: "Integrated - Kusarikku"))
        #expect(profile.weaknesses.contains(.fire))
        #expect(profile.resistances.contains(.ice))
        #expect(profile.shill[.armorer] == .favors)
        #expect(profile.minimumDefensiveAssists >= 1)

        let iceTeam = try scorer.score([id(named: "Miyabi"), id(named: "Astra Yao"), id(named: "Yuzuha")], against: profile)
        #expect(iceTeam.legality == .disqualified)
        #expect(iceTeam.grade == .weak)

        let fireTeam = try scorer.score([id(named: "Sunbringer"), id(named: "Robin"), id(named: "Koleda")], against: profile)
        #expect(fireTeam.legality == .legal)
    }

    // MARK: - Bug #7: Patch maintenance income equals 600 Polychromes

    @Test("PatchIncomeCalculator credits 600 Polychromes per patch update maintenance")
    func patchMaintenanceCredits600Polychromes() throws {
        let rates = PatchIncomeCalculator.Rates()
        #expect(rates.maintenancePolychromesPerPatch == 600)

        let formatter = ISO8601DateFormatter()
        let now = try #require(formatter.date(from: "2026-12-04T09:41:00-05:00"))
        let target = try #require(formatter.date(from: "2027-01-15T00:00:00-05:00"))
        let schedule = PatchIncomeCalculator.Schedule(
            nextShiyuDefenseReset: try #require(formatter.date(from: "2026-12-11T04:00:00-05:00")),
            nextDeadlyAssaultReset: try #require(formatter.date(from: "2026-12-05T04:00:00-05:00")),
            nextPatchStart: try #require(formatter.date(from: "2027-01-08T04:00:00-05:00"))
        )
        let projection = PatchIncomeCalculator(region: .america).project(.f2p, from: now, until: target, schedule: schedule)
        let maintenance = try #require(projection.lines.first { $0.source == .maintenance })
        #expect(maintenance.count == 1)
        #expect(maintenance.polychromes == 600)
    }

    // MARK: - Bug #8: Bangboo zero cashback, profile-scaled lossTapes, and exact mod-20 signal remainder

    @Test("Bangboo channel yields zero Residual Signal cashback")
    func bangbooChannelHasZeroCashbackModel() {
        let model = ChannelCashbackModel.model(for: .bangboo)
        #expect(model == .none)
        #expect(model.aRankBaseRate == 0)
        #expect(model.aRankAgentShare == 0)
        #expect(PullCashbackProfile.early.lossTapes(on: .bangboo) == 0)
        #expect(PullCashbackProfile.veteran.lossTapes(on: .bangboo) == 0)
    }

    @Test("Cashback scales exclusive lossTapes by roster profile and handles non-multiple-of-4 residual signal")
    func cashbackScalesLossTapesAndHandlesNonMod4ResidualSignal() throws {
        #expect(PullCashbackProfile.early.lossTapes(on: .exclusive) == 0)
        #expect(PullCashbackProfile.mixed.lossTapes(on: .exclusive) == 2)
        #expect(PullCashbackProfile.veteran.lossTapes(on: .exclusive) == 3)
        #expect(PullCashbackProfile.early.lossTapes(on: .wEngine) == 2)

        let engine = PullSimulationEngine()
        let goals: [PullGoal] = [.generic(channel: .exclusive)]
        let early = try engine.solve(goals: goals, pity: [:], budget: 150, cashbackProfile: .early)
        let mixed = try engine.solve(goals: goals, pity: [:], budget: 150, cashbackProfile: .mixed)
        let veteran = try engine.solve(goals: goals, pity: [:], budget: 150, cashbackProfile: .veteran)

        // Early F2P accounts with unowned standard S-ranks earn 0 Signal on 50/50 loss (~97.39% vs old 99.12%).
        #expect(early.summary.cashbackProbability < 0.985)
        #expect(early.summary.cashbackProbability < mixed.summary.cashbackProbability)
        #expect(mixed.summary.cashbackProbability <= veteran.summary.cashbackProbability)

        // Non-multiple-of-4 startingResidualSignal (e.g., 11 vs 19 and 39 vs budget+1 with 19).
        let with11 = try engine.solve(goals: goals, pity: [:], budget: 80, startingResidualSignal: 11, cashbackProfile: .mixed)
        let with19 = try engine.solve(goals: goals, pity: [:], budget: 80, startingResidualSignal: 19, cashbackProfile: .mixed)
        let with39 = try engine.solve(goals: goals, pity: [:], budget: 80, startingResidualSignal: 39, cashbackProfile: .mixed)
        let with19Plus1 = try engine.solve(goals: goals, pity: [:], budget: 81, startingResidualSignal: 19, cashbackProfile: .mixed)
        #expect(with19.summary.cashbackProbability > with11.summary.cashbackProbability)
        #expect(abs(with39.summary.cashbackProbability - with19Plus1.summary.cashbackProbability) < 1e-12)
    }
}
