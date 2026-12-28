import Foundation
import Testing
@testable import StationCore

struct RollPrecisionTests {
    @Test(arguments: [BuildSource.enka, .hoyolab])
    func impossibleSRankAmountsCannotEarnExactCredit(source: BuildSource) throws {
        let disc = try #require(GradingFixtures.disc(.one, rarity: .s, level: 15, main: .flatHP, [
            (.critRate, 1.2, .exact(5)), (.critDMG, 4.8, .exact(1)), (.atkPercent, 3, .exact(1)), (.pen, 9, .exact(1)),
        ]))
        #expect(DiscRollSteps.reading(for: disc, from: source) == .ungraded(.offStep(.critRate)))
    }

    @Test func oneFixedStepCannotEarnFiveEnkaRolls() throws {
        let disc = try #require(GradingFixtures.disc(.one, rarity: .s, level: 15, main: .flatHP, [
            (.critRate, 2.4, .exact(5)), (.critDMG, 4.8, .exact(1)), (.atkPercent, 3, .exact(1)), (.pen, 9, .exact(1)),
        ]))
        #expect(DiscRollSteps.reading(for: disc, from: .enka) == .ungraded(.impossibleRollTotal))
    }

    @Test func enkaDiscsReadExactRollCounts() throws {
        let ratThiren = try GradingFixtures.build(1261)
        let readings = ratThiren.discs.map { DiscRollSteps.reading(for: $0, from: .enka) }
        #expect(readings.map(\.precision) == Array(repeating: .exactEnka, count: 6))
        #expect(readings[2] == .exact([.atkPercent: 1, .flatHP: 1, .defPercent: 3, .anomalyProficiency: 4]))
    }

    @Test func hoyolabRollCountsStayFixedStepInferredNotEnkaExact() throws {
        let enka = try GradingFixtures.build(1261)
        let hoyolab = try #require(AgentBuild(agentID: enka.agentID, source: .hoyolab, level: enka.level,
                                              mindscape: enka.mindscape, engine: enka.engine, discs: enka.discs,
                                              skills: enka.skills, stats: enka.stats))
        let readings = hoyolab.discs.map { DiscRollSteps.reading(for: $0, from: hoyolab.source) }
        #expect(readings.map(\.precision) == Array(repeating: .inferredFixedStep, count: 6))
        #expect(readings[2] == .inferred([.atkPercent: 1, .flatHP: 1, .defPercent: 3, .anomalyProficiency: 4]))
        guard case .graded(let report) = DiscGradingEngine.grade(hoyolab, profile: AgentBuildProfiles.standard[hoyolab.agentID])
        else { Issue.record("\u{4a}ane read from HoYoLAB did not grade"); return }
        #expect(report.precision == .inferredFixedStep)
    }

    @Test(arguments: GradingFixtures.enkaAgents)
    func fixedStepInferenceRecoversEveryEnkaRollCount(agent: Int) throws {
        let enka = try GradingFixtures.build(agent)
        let stripped = try #require(GradingFixtures.withoutRollCounts(enka))
        for (exact, unknown) in zip(enka.discs, stripped.discs) {
            guard case .exact(let counts) = DiscRollSteps.reading(for: exact, from: .enka) else {
                Issue.record("Enka disc \(exact.slot) did not read as exact")
                continue
            }
            #expect(DiscRollSteps.reading(for: unknown, from: .hoyolab) == .inferred(counts), "slot \(exact.slot)")
        }
    }

    @Test func aRankHoYoLABDiscsInferFromTheTwoThirdsRow() throws {
        let pulchra = try GradingFixtures.build(1351)
        #expect(DiscRollSteps.reading(for: try #require(pulchra.disc(in: .one)), from: .hoyolab)
            == .inferred([.critDMG: 1, .critRate: 1, .defPercent: 3, .pen: 1]))
        #expect(DiscRollSteps.reading(for: try #require(pulchra.disc(in: .three)), from: .hoyolab)
            == .inferred([.critDMG: 1, .flatATK: 2, .critRate: 1, .defPercent: 2]))
        let lycaon = try GradingFixtures.build(1141)
        #expect(DiscRollSteps.reading(for: try #require(lycaon.disc(in: .two)), from: .hoyolab)
            == .inferred([.critDMG: 1, .anomalyProficiency: 1, .flatDEF: 1]))
    }

    @Test func bRankDiscInfersFromTheOneThirdRow() throws {
        let disc = try #require(GradingFixtures.disc(.four, rarity: .b, level: 9, main: .critDMG, [
            (.flatATK, 12, .unknown), (.flatHP, 37, .unknown), (.critRate, 0.8, .unknown), (.flatDEF, 5, .unknown),
        ]))
        #expect(DiscRollSteps.reading(for: disc, from: .hoyolab) == .inferred([.flatATK: 2, .flatHP: 1, .critRate: 1, .flatDEF: 1]))
    }

    @Test func discsThatCannotBeReadHonestlyStayUngraded() throws {
        let subs: [(StatKind, Double, SubstatRolls)] = [
            (.critRate, 7.2, .unknown), (.critDMG, 9.6, .unknown), (.atkPercent, 6, .unknown), (.pen, 9, .unknown),
        ]
        let unknownRarity = try #require(GradingFixtures.disc(.one, rarity: nil, main: .flatHP, subs))
        #expect(DiscRollSteps.reading(for: unknownRarity, from: .hoyolab) == .ungraded(.unknownRarity))
        #expect(DiscRollSteps.reading(for: unknownRarity, from: .hoyolab).rolls == [:])

        let offStep = try #require(GradingFixtures.disc(.one, main: .flatHP, [
            (.critRate, 5.0, .unknown), (.critDMG, 9.6, .unknown), (.atkPercent, 6, .unknown), (.pen, 9, .unknown),
        ]))
        #expect(DiscRollSteps.reading(for: offStep, from: .hoyolab) == .ungraded(.offStep(.critRate)))

        let missingSub = try #require(GradingFixtures.disc(.one, main: .flatHP, Array(subs.prefix(3))))
        #expect(DiscRollSteps.reading(for: missingSub, from: .hoyolab) == .ungraded(.missingSubstats))

        let tooManyRolls = try #require(GradingFixtures.disc(.one, main: .flatHP, [
            (.critRate, 7.2, .unknown), (.critDMG, 19.2, .unknown), (.atkPercent, 9, .unknown), (.pen, 9, .unknown),
        ]))
        #expect(DiscRollSteps.reading(for: tooManyRolls, from: .hoyolab) == .ungraded(.impossibleRollTotal))

        let readable = try #require(GradingFixtures.disc(.one, main: .flatHP, subs))
        #expect(DiscRollSteps.reading(for: readable, from: .hoyolab) == .inferred([.critRate: 3, .critDMG: 2, .atkPercent: 2, .pen: 1]))
    }

    @Test func impossibleExactEnkaCountsCannotExceedTheMaximum() throws {
        let inflated = try #require(GradingFixtures.disc(.one, main: .flatHP, [
            (.anomalyProficiency, 63, .exact(7)), (.atkPercent, 3, .exact(1)),
            (.pen, 9, .exact(1)), (.flatATK, 19, .exact(1)),
        ]))
        let negative = try #require(GradingFixtures.disc(.one, main: .flatHP, [
            (.anomalyProficiency, 9, .exact(Int.min)), (.atkPercent, 3, .exact(1)),
            (.pen, 9, .exact(1)), (.flatATK, 19, .exact(1)),
        ]))
        #expect(DiscRollSteps.reading(for: inflated, from: .enka) == .ungraded(.impossibleRollTotal))
        #expect(DiscRollSteps.reading(for: negative, from: .enka) == .ungraded(.impossibleRollTotal))
    }

    @Test(arguments: [BuildSource.hoyolab, .enka])
    func invalidSubstatValueCannotEarnExactRollCredit(source: BuildSource) throws {
        let disc = try #require(GradingFixtures.disc(.one, main: .flatHP, [
            (.critRate, -2.4, .exact(1)), (.critDMG, 9.6, .exact(2)),
            (.atkPercent, 9, .exact(3)), (.pen, 18, .exact(2)),
        ]))
        #expect(DiscRollSteps.reading(for: disc, from: source) == .ungraded(.offStep(.critRate)))
    }

    @Test(arguments: [BuildSource.hoyolab, .enka], [Rarity.s, .a, .b])
    func exactCountsCannotExcuseAnImpossibleFixedStepValue(source: BuildSource, rarity: Rarity) throws {
        let level = DiscRollSteps.maximumLevel(of: rarity)
        let rolls = level / 3 - 2
        let subs = try [StatKind.critDMG, .atkPercent, .pen].map { stat -> (StatKind, Double, SubstatRolls) in
            let count = stat == .critDMG ? 1 : rolls
            let step = try #require(DiscRollSteps.step(stat, rarity: rarity))
            return (stat, step * Double(count), .exact(count))
        }
        let disc = try #require(GradingFixtures.disc(.one, rarity: rarity, level: level, main: .flatHP,
                                                     [(.critRate, 240, .exact(1))] + subs))
        #expect(DiscRollSteps.reading(for: disc, from: source) == .ungraded(.impossibleRollTotal))
    }

    @Test func hoyolabExactRollLevelsGradeWhenDisplayedValueRoundsOffStep() throws {
        // A-rank flatATK is 2/3 of 19 (~12.67); 2 rolls can display as 25, which is 1.923 steps of 13 (> 0.05 tolerance).
        let roundedARank = try #require(GradingFixtures.disc(.one, rarity: .a, level: 12, main: .flatHP, [
            (.flatATK, 25, .exact(2)), (.critRate, 3.2, .exact(2)), (.critDMG, 3.2, .exact(1)), (.atkPercent, 2.0, .exact(1)),
        ]))
        #expect(DiscRollSteps.reading(for: roundedARank, from: .hoyolab)
            == .inferred([.flatATK: 2, .critRate: 2, .critDMG: 1, .atkPercent: 1]))
        #expect(DiscRollSteps.reading(for: roundedARank, from: .hoyolab).precision == .inferredFixedStep)

        // Impossible exact roll totals still stay ungraded.
        let impossible = try #require(GradingFixtures.disc(.one, rarity: .s, level: 15, main: .flatHP, [
            (.critRate, 5.0, .exact(5)), (.critDMG, 9.6, .exact(4)), (.atkPercent, 6, .exact(3)), (.pen, 9, .exact(2)),
        ]))
        #expect(DiscRollSteps.reading(for: impossible, from: .hoyolab) == .ungraded(.offStep(.critRate)))

        // End-to-end HoYoLAB build with a rounded A-rank disc still grades instead of returning .ungraded.
        let base = try GradingFixtures.build(1261)
        let hoyolabDiscs = base.discs.map { disc -> DriveDisc in
            if disc.slot == .one { return roundedARank }
            return disc
        }
        let build = try #require(AgentBuild(agentID: base.agentID, source: .hoyolab, level: base.level,
                                            mindscape: base.mindscape, engine: base.engine, discs: hoyolabDiscs,
                                            skills: base.skills, stats: base.stats))
        guard case .graded(let report) = DiscGradingEngine.grade(build, profile: AgentBuildProfiles.standard[build.agentID]) else {
            Issue.record("HoYoLAB build with valid exact roll levels did not grade")
            return
        }
        #expect(report.precision == .inferredFixedStep)
    }
}
