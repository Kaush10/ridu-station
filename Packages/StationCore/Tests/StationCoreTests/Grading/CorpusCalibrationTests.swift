import Testing
@testable import StationCore

struct CorpusCalibrationTests {
    @Test func everyCapturedBuildGradesOrSaysWhyNot() throws {
        let builds = try GradingFixtures.corpus()
        let grades = builds.map { DiscGradingEngine.grade($0, profile: AgentBuildProfiles.standard[$0.agentID]) }
        let reports = grades.compactMap(\.report)
        #expect(builds.count == 36)
        #expect(reports.count == 19)
        #expect(grades.filter { if case .unbuilt = $0 { true } else { false } }.count == 17)
        for report in reports {
            #expect(report.slots.count == 6)
            #expect(report.slots.allSatisfy { $0.effectiveRolls <= $0.calibratedCeiling + 1e-9 })
            #expect(report.slots.allSatisfy { $0.discEffectiveRolls <= $0.theoreticalMaxWeightedRolls + 1e-9 })
            #expect(report.slots.allSatisfy { (0...1).contains($0.score) })
            #expect((0...1).contains(report.score))
            #expect(BuildGrade.Tier(score: report.score) == report.tier)
            #expect(!report.coreStats.isEmpty)
            #expect(report.tier < .god)
        }
    }

    @Test func strongEndgameCorpusBuildsSpanSToSSSWithoutOverflow() throws {
        let expected: [(Int, BuildGrade.Tier)] = [
            (1371, .sss), // Yixuan: 35.7 / 47.9 eff rolls (74.6%)
            (1431, .ss),  // Ye Shunguang: 31.4 / 46.4 eff rolls (67.6%, CRIT Rate capped at 50%)
            (1581, .ss),  // Remielle: 26.0 / 40.3 eff rolls (64.5%)
            (1481, .ss),  // Dialyn: 27.1 / 43.1 eff rolls (62.9%)
            (1611, .ss),  // Claret: 31.0 / 47.4 eff rolls (65.3% after 2pc CR diff)
            (1321, .s),   // Evelyn: 28.3 / 45.7 eff rolls (61.8%)
            (1391, .s),   // Ju Fufu: 26.1 / 42.5 eff rolls (61.4%)
            (1091, .s),   // Miyabi: 29.4 / 49.0 eff rolls (57.1% after allowed D6 AM%)
            (1261, .s),   // Rat Thiren: 23.6 / 41.9 eff rolls (56.4%)
            (1561, .s),   // Velina: 23.4 / 41.9 eff rolls (55.9%)
            (1331, .s),   // Vivian: 20.5 / 38.8 eff rolls (52.8%)
            (1341, .a),   // Zhao: 14.7 / 29.3 eff rolls (50.3%, HP cap met)
            (1451, .a),   // Lucia: 13.8 / 27.6 eff rolls (50.0%, HP cap met)
            (1031, .a),   // Nicole: 16.3 / 39.4 eff rolls (41.4%, AM & ER caps met -> 44.0% floor)
            (1411, .a),   // Yuzuha: 13.7 / 32.3 eff rolls (42.4%, ATK cap met)
            (1311, .b),   // Astra Yao: 12.9 / 32.3 eff rolls (40.0% uncapped 3211/3429 ATK)
            (1141, .b),   // Lycaon: 12.1 / 38.4 eff rolls (31.5%)
            (1181, .b),   // Grace: lv30, 13.1 / 41.9 eff rolls (31.3%)
            (1421, .b),   // Pan Yinhu: lv50, 9.9 / 32.3 eff rolls (30.6% uncapped)
        ]
        for (id, tier) in expected {
            let build = try GradingFixtures.build(id)
            let report = try #require(DiscGradingEngine.grade(build, profile: AgentBuildProfiles.standard[build.agentID]).report)
            #expect(report.tier == tier, "Agent \(id) expected \(tier), got \(report.tier) (score \(report.score))")
        }
    }

    @Test func prydwenMetaMainStatsOnKaushsYeShunguangAndClaretGradeAsOptimal() throws {
        for (id, slot, stat) in [(1431, DiscSlot.four, StatKind.atkPercent), (1431, .five, .atkPercent), (1611, .five, .penRatio)] {
            let profile = try #require(AgentBuildProfiles.standard[AgentID(id)])
            #expect(profile.mainStatRule(for: slot)?.fit(stat) == .optimal, "\(id) \(slot)")
        }
        let ye = try GradingFixtures.build(1431)
        let report = try #require(DiscGradingEngine.grade(ye, profile: AgentBuildProfiles.standard[ye.agentID]).report)
        let mains = report.adjustments.compactMap { adjustment -> AgentBuildProfile.MainStatFit? in
            if case let .mainStat(_, _, fit) = adjustment.reason { fit } else { nil }
        }
        #expect(mains == [.optimal, .optimal, .optimal])
        // Her kit supplies the CRIT Rate past 50% on the stat screen.
        #expect(report.diagnostics.contains { diagnostic in
            if case let .overcapped(.critRate, total, limit, _) = diagnostic { total == 50.6 && limit == 50 } else { false }
        })
    }

    @Test func tierFloorsCoverBThroughZEROInclusively() {
        #expect(BuildGrade.Tier.allCases == [.b, .a, .s, .ss, .sss, .god, .zero])
        #expect(BuildGrade.Tier(score: 0.88) == .zero)
        #expect(BuildGrade.Tier(score: 0.88.nextDown) == .god)
        #expect(BuildGrade.Tier(score: 0.80) == .god)
        #expect(BuildGrade.Tier(score: 0.80.nextDown) == .sss)
        #expect(BuildGrade.Tier(score: 0.71) == .sss)
        #expect(BuildGrade.Tier(score: 0.71.nextDown) == .ss)
        #expect(BuildGrade.Tier(score: 0.62) == .ss)
        #expect(BuildGrade.Tier(score: 0.62.nextDown) == .s)
        #expect(BuildGrade.Tier(score: 0.52) == .s)
        #expect(BuildGrade.Tier(score: 0.52.nextDown) == .a)
        #expect(BuildGrade.Tier(score: 0.40) == .a)
        #expect(BuildGrade.Tier(score: 0.40.nextDown) == .b)
    }
}
