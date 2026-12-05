import Foundation
import Testing
@testable import StationCore

struct DiscGradingEngineTests {
    static let ceilingFactor = 1 + (4 + 1.0 / 3) / 4
    let profiles = AgentBuildProfiles.standard

    func report(_ build: AgentBuild) throws -> BuildGrade.Report {
        try #require(DiscGradingEngine.grade(build, profile: profiles[build.agentID]).report)
    }

    @Test func critDPSCreditsCRITAndATKAndExcludesEachSlotsMainFromItsCeiling() throws {
        let miyabi = try report(GradingFixtures.build(1091))
        #expect(miyabi.roleClass == .critDPS)
        #expect(miyabi.slots.map(\.effectiveRolls).enumerated().allSatisfy { index, value in
            isClose(value, [3 * 1.0 + 2 * 0.75, 2 * 1.0 + 3 * 0.75 + 2 * 1.0, 4 * 1.0 + 2 * 1.0 + 1 * 0.35,
                            1 * 1.0 + 3 * 0.75, 3 * 1.0, 2 * 0.35 + 3 * 0.75 + 1 * 1.0 + 2 * 1.0][index])
        })
        #expect(isClose(miyabi.effectiveRolls, 29.3))
        #expect(isClose(miyabi.slots[0].theoreticalMaxWeightedRolls, 6 * 1.0 + 1.0 + 0.75 + 0.35))
        #expect(isClose(miyabi.slots[3].theoreticalMaxWeightedRolls, 6 * 1.0 + 0.75 + 0.35 + 0.25))
        #expect(isClose(miyabi.theoreticalMaxWeightedRolls, 5 * (6 * 1.0 + 1.0 + 0.75 + 0.35) + (6 * 1.0 + 0.75 + 0.35 + 0.25)))
        #expect(isClose(miyabi.calibratedCeiling, (5 * (1.0 + 1.0 + 0.75 + 0.35) + (1.0 + 0.75 + 0.35 + 0.25)) * Self.ceilingFactor))
        #expect(isClose(miyabi.score, (29.3 - 0.03 * miyabi.calibratedCeiling) / miyabi.calibratedCeiling))
        #expect(miyabi.tier == .s)
        #expect(miyabi.precision == .exactEnka)
    }

    @Test func anomalyTwoStatCeilingKeepsGreatAnomalyAndGreatCRITBuildsInOneBand() throws {
        let anomaly = try report(GreatBuilds.anomaly())
        let crit = try report(GreatBuilds.crit())
        #expect(isClose(anomaly.calibratedCeiling, (4 * (1.0 + 0.75 + 0.3 + 0.3) + (1.0 + 0.75 + 0.3) + (0.75 + 0.3 + 0.3))
            * Self.ceilingFactor))
        #expect(isClose(crit.calibratedCeiling, (4 * (1.0 + 1.0 + 0.75 + 0.35) + (1.0 + 0.75 + 0.35 + 0.25)
            + (1.0 + 1.0 + 0.35 + 0.25)) * Self.ceilingFactor))
        #expect(isClose(anomaly.effectiveRolls, 3 * (3 + 2 * 0.75 + 0.3) + (3 * 0.75 + 2 * 0.3 + 0.3)
            + (3 + 3 * 0.75 + 0.3) + (2 + 3 * 0.75 + 0.3)))
        #expect(isClose(crit.effectiveRolls, (3 + 3 + 0.75) + (3 + 2 + 2 * 0.75) + (2 + 3 + 2 * 0.75)
            + (4 + 2 * 0.75 + 0.35) + (2 + 3 + 2 * 0.75) + (3 + 3 + 0.35)))
        #expect(anomaly.adjustments.allSatisfy { $0.effectiveRolls == 0 })
        #expect(crit.adjustments.allSatisfy { $0.effectiveRolls == 0 })
        #expect(anomaly.tier == .god)
        #expect(crit.tier == .god)
        #expect(abs(anomaly.score - crit.score) < 0.03)
    }

    @Test func ruptureGivesPENNothingBecauseSheerForceIgnoresDEF() throws {
        let yixuan = try report(GradingFixtures.build(1371))
        #expect(yixuan.roleClass == .rupture)
        #expect(isClose(yixuan.slots[0].effectiveRolls, 3 * 1.0 + 2 * 1.0 + 2 * 0.75 + 2 * 0.0))
        #expect(isClose(yixuan.slots[4].effectiveRolls, 3 * 1.0 + 1 * 0.75 + 3 * 0.25 + 1 * 0.0))
        #expect(isClose(yixuan.effectiveRolls, 35.75))
        #expect(isClose(yixuan.theoreticalMaxWeightedRolls, 4 * (6 * 1.0 + 1.0 + 0.75 + 0.5) + (6 * 1.0 + 0.75 + 0.5 + 0.25)
            + (6 * 1.0 + 1.0 + 0.5 + 0.25)))
        #expect(isClose(yixuan.calibratedCeiling, (4 * (1.0 + 1.0 + 0.75 + 0.5) + (1.0 + 0.75 + 0.5 + 0.25)
            + (1.0 + 1.0 + 0.5 + 0.25)) * Self.ceilingFactor))
        #expect(isClose(yixuan.score, 35.75 / ((4 * 3.25 + 2.5 + 2.75) * Self.ceilingFactor)))
        #expect(yixuan.tier == .sss)
        #expect(yixuan.ceilingLabel == "35.8 / 38 eff. rolls · Rupture ceiling")
    }

    @Test func supportBreakpointCreditsATKUpToTheCapThenDiminishes() throws {
        let astra = try GradingFixtures.build(1311)
        let belowCap = try report(astra)
        #expect(isClose(belowCap.effectiveRolls, (0.25 + 4) + (1 + 0.25 + 0.3) + (2 + 0.2) + (0.5 + 0.5) + (1 + 0.2 + 0.25)
            + (0.2 + 2 + 0.75)))
        #expect(belowCap.badges == [])

        var stats = astra.stats
        stats[.atk] = 3600
        let capped = try report(try #require(GradingFixtures.replacing(astra, with: [], stats: stats)))
        let atkSubPoints = 19.0 + 38 + 0.27 * (3600 - (316 + 19 + 38)) / (1 + (30 + 30 + 27) / 100.0)
        let aboveCapShare = (3600 - 3429) / atkSubPoints
        #expect(isClose(capped.effectiveRolls, 2.9 + (9 * 1.0 + 3 * 0.5) * (1 - aboveCapShare * (1 - 0.25))))
        #expect(capped.badges == ["ATK cap reached"])
        #expect(capped.diagnostics.contains(.breakpointReached(try #require(.init(.atk, cap: 3429)), total: 3600)))
        #expect(isClose(capped.calibratedCeiling, belowCap.calibratedCeiling))
    }

    @Test func critRateOverOneHundredWarnsAndStopsCreditingDeadRolls() throws {
        let evelyn = try GradingFixtures.build(1321)
        let base = try report(evelyn)
        #expect(isClose(base.effectiveRolls, (2 + 3 + 0.75) + (1 + 2 + 3 * 0.75) + (2 + 4 + 0.75) + (2 * 0.25 + 4 + 0.35)
            + (0.75 + 2) + (3 + 2)))
        #expect(!base.diagnostics.contains { if case .overcapped = $0 { true } else { false } })

        var stats = evelyn.stats
        stats[.critRate] = 104.8
        let overcapped = try report(try #require(GradingFixtures.replacing(evelyn, with: [], stats: stats)))
        let deadRolls = (104.8 - 100) / 2.4
        #expect(isClose(overcapped.effectiveRolls, 30.35 - deadRolls * 1.0))
        #expect(overcapped.diagnostics.contains { diagnostic in
            guard case .overcapped(.critRate, let total, let limit, let dead) = diagnostic else { return false }
            return total == 104.8 && limit == 100 && isClose(dead, 2.0)
        })
    }

    @Test func precisionFollowsTheWeakestDisc() throws {
        #expect(try report(GradingFixtures.build(1261)).precision == .exactEnka)
        #expect(try report(GradingFixtures.build(1331)).precision == .inferredFixedStep)

        let stripped = try #require(GradingFixtures.withoutRollCounts(GradingFixtures.build(1261)))
        let inferred = try report(stripped)
        #expect(inferred.precision == .inferredFixedStep)
        #expect(isClose(inferred.effectiveRolls, 23.0))

        let ratThiren = try GradingFixtures.build(1261)
        let three = try #require(ratThiren.disc(in: .three))
        let unknownRarity = try #require(DriveDisc(slot: .three, setID: three.setID, rarity: nil, level: 15,
                                                   main: three.main,
                                                   subs: three.subs.map { DiscSubstat($0.amount, rolls: .unknown) }))
        let grade = DiscGradingEngine.grade(try #require(GradingFixtures.replacing(ratThiren, with: [unknownRarity])),
                                            profile: profiles[ratThiren.agentID])
        guard case .ungraded(let readings) = grade else {
            Issue.record("expected an ungraded build, got \(grade)")
            return
        }
        #expect(readings[.three] == .ungraded(.unknownRarity))
        #expect(readings[.three]?.rolls == [:])
        #expect(readings[.one]?.precision == .exactEnka)
    }

    @Test func weakestSlotIsTheOneWithTheMostRealisticHeadroom() throws {
        let yixuan = try report(GradingFixtures.build(1371))
        #expect(yixuan.weakestSlot.slot == .five)
        #expect(isClose(yixuan.weakestSlot.headroom, (1.0 + 1.0 + 0.75 + 0.5) * Self.ceilingFactor - 4.5))
        let miyabi = try report(GradingFixtures.build(1091))
        #expect(miyabi.weakestSlot.slot == .five)
        #expect(isClose(miyabi.weakestSlot.headroom, (1.0 + 1.0 + 0.75 + 0.35) * Self.ceilingFactor - 3.0))
    }

    @Test func mainStatAndSetChoicesAreExplicitLineItems() throws {
        let miyabi = try report(GradingFixtures.build(1091))
        let ceiling = (5 * 3.1 + 2.35) * Self.ceilingFactor
        #expect(matches(miyabi.adjustments, [
            (.mainStat(.four, .critDMG, .optimal), 0), (.mainStat(.five, .iceDMG, .optimal), 0),
            (.mainStat(.six, .anomalyMasteryPercent, .allowed), -0.03 * ceiling),
            (.fourPiece(setID: 32700, .preferred), 0), (.twoPiece(setID: 31000, .preferred), 0),
        ]))

        let ratThiren = try GradingFixtures.build(1261)
        let critFour = try #require(GradingFixtures.disc(.four, set: 33000, main: .critRate, mainValue: 24, [
            (.flatHP, 224, .exact(2)), (.atkPercent, 9, .exact(3)), (.flatDEF, 30, .exact(2)), (.pen, 9, .exact(1)),
        ]))
        let offRole = try report(try #require(GradingFixtures.replacing(ratThiren, with: [critFour])))
        let ceilingWithProficiencyFreedOnFour = (5 * (1.0 + 0.75 + 0.3 + 0.3) + (1.0 + 0.75 + 0.3)) * Self.ceilingFactor
        #expect(offRole.diagnostics.contains(.offRoleMainStat(.four, .critRate, optimal: [.anomalyProficiency])))
        #expect(isClose(offRole.calibratedCeiling, ceilingWithProficiencyFreedOnFour))
        #expect(matches(Array(offRole.adjustments.prefix(1)),
                        [(.mainStat(.four, .critRate, .offRole), -0.10 * ceilingWithProficiencyFreedOnFour)]))
    }

    @Test func rainbowSetsLoseTheFourPieceAndTwoPieceLines() throws {
        let yixuan = try GradingFixtures.build(1371)
        let rainbow = try #require(GradingFixtures.replacing(yixuan, with: yixuan.discs.compactMap { disc in
            DriveDisc(slot: disc.slot, setID: [31000, 31000, 32700, 32700, 33100, 33100][disc.slot.rawValue - 1],
                      rarity: disc.rarity, level: disc.level, main: disc.main, subs: disc.subs)
        }))
        let graded = try report(rainbow)
        let ceiling = (4 * 3.25 + 2.5 + 2.75) * Self.ceilingFactor
        #expect(matches(Array(graded.adjustments.suffix(2)), [
            (.fourPiece(setID: nil, .missing), -0.06 * ceiling), (.twoPiece(setID: 31000, .preferred), 0),
        ]))
        #expect(isClose(graded.score, (35.75 - 0.06 * ceiling) / ceiling))
    }

    @Test func unbuiltAndProfilelessBuildsSayWhyInsteadOfGrading() throws {
        #expect(DiscGradingEngine.grade(try GradingFixtures.build(1131), profile: profiles[AgentID(1131)])
            == .unbuilt(discCount: 4, agentLevel: 55))
        let yixuan = try GradingFixtures.build(1371)
        let levelOne = try #require(AgentBuild(agentID: yixuan.agentID, source: yixuan.source, level: 1, mindscape: 0,
                                               engine: yixuan.engine, discs: yixuan.discs, skills: yixuan.skills,
                                               stats: yixuan.stats))
        #expect(DiscGradingEngine.grade(levelOne, profile: profiles[yixuan.agentID])
            == .unbuilt(discCount: 6, agentLevel: 1))
        #expect(DiscGradingEngine.grade(yixuan, profile: nil) == .noProfile)
    }
}

enum GreatBuilds {
    typealias Sub = (StatKind, Double, SubstatRolls)

    static func sub(_ stat: StatKind, _ rolls: Int) -> Sub {
        (stat, DiscRollSteps.sRank[stat]! * Double(rolls), .exact(rolls))
    }

    static func anomaly() throws -> AgentBuild {
        let discs = [
            GradingFixtures.disc(.one, set: 32600, main: .flatHP, mainValue: 2200,
                                 [sub(.anomalyProficiency, 3), sub(.atkPercent, 2), sub(.flatATK, 1), sub(.critRate, 2)]),
            GradingFixtures.disc(.two, set: 32600, main: .flatATK, mainValue: 316,
                                 [sub(.anomalyProficiency, 3), sub(.atkPercent, 2), sub(.pen, 1), sub(.critDMG, 2)]),
            GradingFixtures.disc(.three, set: 32600, main: .flatDEF, mainValue: 184,
                                 [sub(.anomalyProficiency, 3), sub(.atkPercent, 2), sub(.pen, 1), sub(.flatHP, 2)]),
            GradingFixtures.disc(.four, set: 31300, main: .anomalyProficiency, mainValue: 92,
                                 [sub(.atkPercent, 3), sub(.flatATK, 2), sub(.pen, 1), sub(.critRate, 2)]),
            GradingFixtures.disc(.five, set: 32600, main: .physicalDMG, mainValue: 30,
                                 [sub(.anomalyProficiency, 3), sub(.atkPercent, 3), sub(.flatATK, 1), sub(.flatDEF, 1)]),
            GradingFixtures.disc(.six, set: 31300, main: .anomalyMasteryPercent, mainValue: 30,
                                 [sub(.anomalyProficiency, 2), sub(.atkPercent, 3), sub(.pen, 1), sub(.critDMG, 2)]),
        ].compactMap { $0 }
        return try #require(AgentBuild(agentID: AgentID(1261), source: .enka, level: 60, mindscape: 0, engine: nil,
                                       discs: discs, skills: [:], stats: [.critRate: 12, .atk: 2600]))
    }

    static func crit() throws -> AgentBuild {
        let discs = [
            GradingFixtures.disc(.one, set: 32500, main: .flatHP, mainValue: 2200,
                                 [sub(.critRate, 3), sub(.critDMG, 3), sub(.atkPercent, 1), sub(.flatDEF, 1)]),
            GradingFixtures.disc(.two, set: 32500, main: .flatATK, mainValue: 316,
                                 [sub(.critRate, 3), sub(.critDMG, 2), sub(.atkPercent, 2), sub(.flatDEF, 1)]),
            GradingFixtures.disc(.three, set: 32500, main: .flatDEF, mainValue: 184,
                                 [sub(.critRate, 2), sub(.critDMG, 3), sub(.atkPercent, 2), sub(.hpPercent, 1)]),
            GradingFixtures.disc(.four, set: 31000, main: .critDMG, mainValue: 48,
                                 [sub(.critRate, 4), sub(.atkPercent, 2), sub(.pen, 1), sub(.flatHP, 1)]),
            GradingFixtures.disc(.five, set: 32500, main: .iceDMG, mainValue: 30,
                                 [sub(.critRate, 2), sub(.critDMG, 3), sub(.atkPercent, 2), sub(.defPercent, 1)]),
            GradingFixtures.disc(.six, set: 31000, main: .atkPercent, mainValue: 30,
                                 [sub(.critRate, 3), sub(.critDMG, 3), sub(.pen, 1), sub(.flatHP, 1)]),
        ].compactMap { $0 }
        return try #require(AgentBuild(agentID: AgentID(1191), source: .enka, level: 60, mindscape: 0, engine: nil,
                                       discs: discs, skills: [:], stats: [.critRate: 80, .atk: 3000]))
    }
}
