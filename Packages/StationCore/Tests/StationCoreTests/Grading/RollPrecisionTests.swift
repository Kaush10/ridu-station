import Foundation
import Testing
@testable import StationCore

struct RollPrecisionTests {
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
            (.anomalyProficiency, 9, .exact(-1)), (.atkPercent, 3, .exact(1)),
            (.pen, 9, .exact(1)), (.flatATK, 19, .exact(1)),
        ]))
        #expect(DiscRollSteps.reading(for: inflated, from: .enka) == .ungraded(.impossibleRollTotal))
        #expect(DiscRollSteps.reading(for: negative, from: .enka) == .ungraded(.impossibleRollTotal))
    }
}
