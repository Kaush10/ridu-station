import Foundation
import Testing
@testable import StationCore

struct DiscGradingEngineTests {
    let profiles = AgentBuildProfiles.standard

    func report(_ build: AgentBuild) throws -> BuildGrade.Report {
        try #require(DiscGradingEngine.grade(build, profile: profiles[build.agentID]).report)
    }

    @Test func miyabiCreditsHybridRollsAndExcludesTheMainFromTheCeiling() throws {
        let miyabi = try report(GradingFixtures.build(1091))
        #expect(miyabi.roleClass == .critDPS)
        #expect(isClose(miyabi.effectiveRolls, 29.4))
        // Five upgrades can hit the highest-weight line. The three other starting lines count once.
        let ordinary = 6 * 1.0 + 0.9 + 0.75 + 0.6
        let critDMGMain = 6 * 1.0 + 0.75 + 0.6 + 0.35
        #expect(isClose(miyabi.slots[0].calibratedCeiling, ordinary))
        #expect(isClose(miyabi.slots[3].calibratedCeiling, critDMGMain))
        #expect(isClose(miyabi.calibratedCeiling, 5 * ordinary + critDMGMain))
        #expect(isClose(miyabi.score, 29.4 / 48.95 - 0.03))
        #expect(miyabi.tier == .s)
        #expect(miyabi.coreStats == [.critRate, .critDMG, .anomalyProficiency, .atk])
        #expect(miyabi.kitTargets.count == 1)
        #expect(miyabi.kitTargets[0].stat == .critRate)
        #expect(miyabi.kitTargets[0].target == 80)
        #expect(miyabi.kitTargets[0].current == 73)
        #expect(!miyabi.kitTargets[0].isMet)
    }

    @Test func remielleReachesGODAtMaxedEndgameAndZEROAtNearMaxNineRollConcentration() throws {
        let build = try GradingFixtures.build(1581)
        let live = try report(build)
        #expect(live.ceilingLabel == "26.0 / 40.3 eff. rolls · Anomaly ceiling")
        #expect(isClose(live.score, 25.95 / 40.25))
        #expect(live.tier == .ss)
        #expect(live.adjustments.allSatisfy { $0.effectiveRolls == 0 })

        let ideal = try build.discs.map { disc in
            let substats: [(StatKind, Int)] = switch disc.slot {
            case .one: [(.anomalyProficiency, 5), (.atkPercent, 1), (.pen, 1), (.flatATK, 1)]
            case .two: [(.anomalyProficiency, 6), (.atkPercent, 1), (.pen, 1), (.flatHP, 1)]
            case .three: [(.anomalyProficiency, 6), (.atkPercent, 1), (.pen, 1), (.flatATK, 1)]
            case .four: [(.atkPercent, 5), (.pen, 2), (.flatATK, 1), (.flatHP, 1)]
            case .five, .six: [(.anomalyProficiency, 6), (.pen, 1), (.flatATK, 1), (.flatHP, 1)]
            }
            let rolls = try substats.map { stat, count in
                (stat, try #require(DiscRollSteps.step(stat, rarity: .s)) * Double(count), SubstatRolls.exact(count))
            }
            return try #require(GradingFixtures.disc(disc.slot, set: disc.setID, main: disc.main.stat,
                                                     mainValue: disc.main.value, rolls))
        }
        let nearPerfect = try report(try #require(GradingFixtures.replacing(build, with: ideal)))
        // Slot one started with three lines. Slot four put one upgrade into PEN instead of ATK%.
        #expect(isClose(nearPerfect.effectiveRolls, 40.25 - 1 - (0.8 - 0.3)))
        #expect(isClose(nearPerfect.calibratedCeiling, 40.25))
        #expect(nearPerfect.score <= 1.0)
        #expect(nearPerfect.tier == .zero)
        #expect(nearPerfect.slots.allSatisfy { $0.headroom >= -1e-9 })

        // Replacing three near-perfect slots with live endgame discs drops into GOD (~80%–87%).
        let maxedEndgame = try #require(GradingFixtures.replacing(build, with: Array(ideal.dropFirst(3))))
        let godReport = try report(maxedEndgame)
        #expect(godReport.score >= 0.80 && godReport.score < 0.88)
        #expect(godReport.tier == .god)
    }

    @Test func ruptureGivesPENNothingBecauseSheerDamageIgnoresDEF() throws {
        let yixuan = try report(GradingFixtures.build(1371))
        #expect(yixuan.roleClass == .rupture)
        #expect(isClose(yixuan.slots[0].effectiveRolls, 3 + 2 + 2 * 0.85))
        #expect(isClose(yixuan.slots[4].effectiveRolls, 3 + 0.85 + 3 * 0.28))
        #expect(isClose(yixuan.effectiveRolls, 35.73))
        #expect(isClose(yixuan.calibratedCeiling, 47.91))
        #expect(isClose(yixuan.score, 35.73 / 47.91))
        #expect(yixuan.tier == .sss)
        #expect(yixuan.ceilingLabel == "35.7 / 47.9 eff. rolls · Rupture ceiling")
    }

    @Test func cappedSupportsGetAHealthyFloorWhileHighTiersStillNeedStrongDiscRolls() throws {
        let astra = try GradingFixtures.build(1311)
        let belowCap = try report(astra)
        #expect(isClose(belowCap.effectiveRolls, 12.89))
        #expect(belowCap.badges == [])
        #expect(belowCap.tier == .b)
        #expect(!belowCap.kitFloorApplied)

        var stats = astra.stats
        stats[.atk] = 3600
        let capped = try report(try #require(GradingFixtures.replacing(astra, with: [], stats: stats)))
        let atkSubPoints = 19.0 + 38 + 0.27 * (3600 - (316 + 19 + 38)) / (1 + (30 + 30 + 27) / 100.0)
        let aboveCapShare = (3600 - 3429) / atkSubPoints
        #expect(isClose(capped.effectiveRolls, 2.9 + (9 + 3 * 0.33) * (1 - aboveCapShare * (1 - 0.25))))
        #expect(capped.badges == ["ATK cap reached"])
        let requirement = try #require(profiles[astra.agentID]?.kitRequirements.first)
        #expect(capped.diagnostics.contains(.kitRequirementMet(requirement, total: 3600)))
        #expect(isClose(capped.calibratedCeiling, belowCap.calibratedCeiling))
        #expect(capped.allKitTargetsMet)
        #expect(capped.kitFloorApplied)
        #expect(capped.tier == .a) // Capped Astra never lands in B, and doesn't jump to S without strong rolls.

        // Even a capped Nicole with very modest substats never drops below A.
        let nicole = try GradingFixtures.build(1031)
        let modestDiscs = try nicole.discs.map { disc in
            let subs: [(StatKind, Int)] = switch disc.main.stat {
            case .flatHP: [(.flatDEF, 4), (.defPercent, 2), (.hpPercent, 2), (.critDMG, 1)]
            case .flatDEF: [(.flatHP, 4), (.defPercent, 2), (.hpPercent, 2), (.critDMG, 1)]
            default: [(.flatHP, 4), (.defPercent, 2), (.hpPercent, 2), (.flatDEF, 1)]
            }
            let built = try subs.map { stat, count in
                (stat, try #require(DiscRollSteps.step(stat, rarity: .s)) * Double(count), SubstatRolls.exact(count))
            }
            return try #require(GradingFixtures.disc(disc.slot, set: disc.setID, main: disc.main.stat,
                                                     mainValue: disc.main.value, built))
        }
        let cappedModestNicole = try report(try #require(GradingFixtures.replacing(nicole, with: modestDiscs)))
        #expect(cappedModestNicole.discScore < 0.10)
        #expect(cappedModestNicole.allKitTargetsMet)
        #expect(cappedModestNicole.kitFloorApplied)
        #expect(cappedModestNicole.tier == .a)
        #expect(cappedModestNicole.kitTargets.count == 2)
        #expect(cappedModestNicole.kitTargets.map(\.stat) == [.anomalyMastery, .energyRegen])
        #expect(cappedModestNicole.kitTargets.allSatisfy { $0.isMet && isClose($0.progress, 1.0) && !$0.reason.isEmpty })

        // Strong rolls on a capped support still climb into S+.
        let strongAstraDiscs = try astra.discs.map { disc in
            let subs: [(StatKind, Int)] = switch disc.main.stat {
            case .atkPercent: [(.flatATK, 5), (.critRate, 2), (.critDMG, 1), (.pen, 1)]
            case .flatATK: [(.atkPercent, 5), (.critRate, 2), (.critDMG, 1), (.pen, 1)]
            default: [(.atkPercent, 5), (.flatATK, 2), (.critRate, 1), (.critDMG, 1)]
            }
            let built = try subs.map { stat, count in
                (stat, try #require(DiscRollSteps.step(stat, rarity: .s)) * Double(count), SubstatRolls.exact(count))
            }
            return try #require(GradingFixtures.disc(disc.slot, set: disc.setID, main: disc.main.stat,
                                                     mainValue: disc.main.value, built))
        }
        var exactCapStats = astra.stats
        exactCapStats[.atk] = 3429
        let strongCappedAstra = try report(try #require(GradingFixtures.replacing(astra, with: strongAstraDiscs, stats: exactCapStats)))
        #expect(strongCappedAstra.allKitTargetsMet)
        #expect(!strongCappedAstra.kitFloorApplied)
        #expect(strongCappedAstra.tier >= .god)
    }

    @Test func offSetGodDiscStillGradesGODOrZEROForTheWearingAgent() throws {
        let miyabiProfile = try #require(profiles[AgentID(1091)])
        // Soul Rock (31500, DEF +16%) is completely off-set for Miyabi.
        let offSetGod = try #require(GradingFixtures.disc(.one, set: 31500, main: .flatHP, mainValue: 2200, [
            (.critRate, 12.0, .exact(5)), (.critDMG, 4.8, .exact(1)),
            (.atkPercent, 3.0, .exact(1)), (.flatDEF, 30.0, .exact(2)),
        ]))
        let godSlot = try #require(DiscGradingEngine.gradeDisc(offSetGod, from: .enka, profile: miyabiProfile))
        // 5*1.0 + 1*0.9 + 1*0.75 = 6.65 / 8.25 = 80.6% -> GOD!
        #expect(isClose(godSlot.discEffectiveRolls, 6.65))
        #expect(isClose(godSlot.theoreticalMaxWeightedRolls, 8.25))
        #expect(godSlot.tier == .god)

        let offSetZero = try #require(GradingFixtures.disc(.one, set: 31500, main: .flatHP, mainValue: 2200, [
            (.critRate, 14.4, .exact(6)), (.critDMG, 4.8, .exact(1)),
            (.atkPercent, 3.0, .exact(1)), (.anomalyProficiency, 9.0, .exact(1)),
        ]))
        let zeroSlot = try #require(DiscGradingEngine.gradeDisc(offSetZero, from: .enka, profile: miyabiProfile))
        #expect(isClose(zeroSlot.score, 1.0))
        #expect(zeroSlot.tier == .zero)

        // Even when equipped on a rainbow build that docks the agent grade to A, the off-set disc keeps ZERO.
        let miyabi = try GradingFixtures.build(1091)
        let rainbowDiscs = miyabi.discs.compactMap { disc -> DriveDisc? in
            if disc.slot == .one { return offSetZero }
            return DriveDisc(slot: disc.slot, setID: [31500, 31500, 31000, 31000, 32700, 32700][disc.slot.rawValue - 1],
                             rarity: disc.rarity, level: disc.level, main: disc.main, subs: disc.subs)
        }
        let dockedReport = try report(try #require(GradingFixtures.replacing(miyabi, with: rainbowDiscs)))
        #expect(dockedReport.fourPieceDocked)
        #expect(dockedReport.tier == .a)
        let slotOne = try #require(dockedReport.slots.first { $0.slot == .one })
        #expect(slotOne.tier == .zero)
        #expect(isClose(slotOne.score, 1.0))
    }

    @Test func critRateOverOneHundredWarnsAndStopsCreditingDeadRolls() throws {
        let evelyn = try GradingFixtures.build(1321)
        let base = try report(evelyn)
        #expect(isClose(base.effectiveRolls, 28.25))
        #expect(!base.diagnostics.contains { if case .overcapped = $0 { true } else { false } })

        var stats = evelyn.stats
        stats[.critRate] = 104.8
        let overcapped = try report(try #require(GradingFixtures.replacing(evelyn, with: [], stats: stats)))
        let deadRolls = (104.8 - 100) / 2.4
        #expect(isClose(overcapped.effectiveRolls, 28.25 - deadRolls * 0.85))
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
        #expect(isClose(inferred.effectiveRolls, 23.6))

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

    @Test func weakestSlotLeavesTheMostWeightedRollsOnTheTable() throws {
        let yixuan = try report(GradingFixtures.build(1371))
        #expect(yixuan.weakestSlot.slot == .five)
        #expect(isClose(yixuan.weakestSlot.headroom, 8.2 - 4.69))
        let miyabi = try report(GradingFixtures.build(1091))
        #expect(miyabi.weakestSlot.slot == .five)
        #expect(isClose(miyabi.weakestSlot.headroom, 8.25 - 3.0))
    }

    @Test func mainStatAndSetChoicesAreExplicitLineItems() throws {
        let miyabi = try report(GradingFixtures.build(1091))
        let ceiling = 48.95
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
        let ceilingWithProficiencyFreedOnFour = 5 * 7.35 + 7.1
        #expect(offRole.diagnostics.contains(.offRoleMainStat(.four, .critRate, optimal: [.anomalyProficiency])))
        #expect(isClose(offRole.calibratedCeiling, ceilingWithProficiencyFreedOnFour))
        #expect(matches(Array(offRole.adjustments.prefix(1)),
                        [(.mainStat(.four, .critRate, .offRole), -0.10 * ceilingWithProficiencyFreedOnFour)]))
    }

    @Test func missingOrInvalidFourPieceDocksOverallAgentGradeWithoutAffectingDiscGrades() throws {
        // SSS Yixuan missing 4pc -> capped at A, while individual discs keep GOD/SSS grades.
        let yixuan = try GradingFixtures.build(1371)
        let rainbow = try #require(GradingFixtures.replacing(yixuan, with: yixuan.discs.compactMap { disc in
            DriveDisc(slot: disc.slot, setID: [31000, 31000, 32700, 32700, 33100, 33100][disc.slot.rawValue - 1],
                      rarity: disc.rarity, level: disc.level, main: disc.main, subs: disc.subs)
        }))
        let graded = try report(rainbow)
        #expect(graded.fourPieceFit == .missing)
        #expect(graded.fourPieceDocked)
        #expect(graded.undockedTier == .sss)
        #expect(graded.tier == .a)
        #expect(BuildGrade.Tier(score: graded.score) == .a)
        #expect(graded.slots[0].tier == .god)
        #expect(graded.slots[2].tier == .god)
        #expect(graded.diagnostics.contains(.fourPieceDocked(
            equippedSetID: nil, fit: .missing, preferred: [33100], undockedTier: .sss, dockedTier: .a)))
        #expect(matches(Array(graded.adjustments.suffix(2)), [
            (.fourPiece(setID: nil, .missing), 0), (.twoPiece(setID: 31000, .preferred), 0),
        ]))

        // Off-profile 4pc on SS Remielle -> capped at A.
        let remielle = try GradingFixtures.build(1581)
        let wrongFour = try #require(GradingFixtures.replacing(remielle, with: remielle.discs.compactMap { disc in
            DriveDisc(slot: disc.slot, setID: disc.setID == 34100 ? 31500 : disc.setID,
                      rarity: disc.rarity, level: disc.level, main: disc.main, subs: disc.subs)
        }))
        let offProfileReport = try report(wrongFour)
        #expect(offProfileReport.fourPieceFit == .offProfile)
        #expect(offProfileReport.fourPieceDocked)
        #expect(offProfileReport.undockedTier == .ss)
        #expect(offProfileReport.tier == .a)

        // Missing 4pc on an A-tier build (Lucia) -> drops to B.
        let lucia = try GradingFixtures.build(1451)
        #expect(try report(lucia).tier == .a)
        let rainbowLucia = try #require(GradingFixtures.replacing(lucia, with: lucia.discs.compactMap { disc in
            DriveDisc(slot: disc.slot, setID: [33100, 33100, 33400, 33400, 31600, 31600][disc.slot.rawValue - 1],
                      rarity: disc.rarity, level: disc.level, main: disc.main, subs: disc.subs)
        }))
        let dockedLucia = try report(rainbowLucia)
        #expect(dockedLucia.fourPieceDocked)
        #expect(dockedLucia.undockedTier == .a)
        #expect(dockedLucia.tier == .b)
        #expect(BuildGrade.Tier(score: dockedLucia.score) == .b)
    }

    @Test func twoPieceSetsHaveZeroArbitraryPenaltyAndScoreByRealStatDiff() throws {
        // Rat Thiren (Anomaly): AP 2pc (31300) vs AM 2pc (33000) -> 0.0 diff; ATK% 2pc (31400, weight 0.80) -> -0.667 rolls;
        // CRIT Rate 2pc (31000, weight 0.0) -> -3.333 rolls.
        let ratThiren = try GradingFixtures.build(1261)
        func swapRatThirenTwoPiece(to setID: Int) throws -> BuildGrade.Report {
            let swapped = ratThiren.discs.compactMap { disc in
                DriveDisc(slot: disc.slot, setID: disc.setID == 33000 ? setID : disc.setID,
                          rarity: disc.rarity, level: disc.level, main: disc.main, subs: disc.subs)
            }
            return try report(try #require(GradingFixtures.replacing(ratThiren, with: swapped)))
        }
        let withAM = try report(ratThiren)
        let withAP = try swapRatThirenTwoPiece(to: 31300)
        let withATK = try swapRatThirenTwoPiece(to: 31400)
        let withCrit = try swapRatThirenTwoPiece(to: 31000)
        #expect(isClose(withAM.adjustments.last?.effectiveRolls, 0))
        #expect(isClose(withAP.adjustments.last?.effectiveRolls, 0))
        #expect(isClose(withAM.score, withAP.score))
        #expect(isClose(withATK.adjustments.last?.effectiveRolls, (0.8 - 1.0) * (10.0 / 3.0)))
        #expect(isClose(withCrit.adjustments.last?.effectiveRolls, -10.0 / 3.0))
        #expect(withAP.score > withATK.score && withATK.score > withCrit.score)

        // Yixuan (Rupture): CD 2pc (32700) vs CR 2pc (31000) -> 0.0 diff; HP% 2pc (33700, weight 0.85) -> -0.50 rolls;
        // ATK% 2pc (31400, weight 0.35) -> -2.167 rolls; DEF% 2pc (31500, weight 0.0) -> -3.333 rolls.
        let yixuan = try GradingFixtures.build(1371)
        func swapYixuanTwoPiece(to setID: Int) throws -> BuildGrade.Report {
            let swapped = yixuan.discs.compactMap { disc in
                DriveDisc(slot: disc.slot, setID: disc.setID == 32700 ? setID : disc.setID,
                          rarity: disc.rarity, level: disc.level, main: disc.main, subs: disc.subs)
            }
            return try report(try #require(GradingFixtures.replacing(yixuan, with: swapped)))
        }
        #expect(isClose(try swapYixuanTwoPiece(to: 31000).adjustments.last?.effectiveRolls, 0))
        #expect(isClose(try swapYixuanTwoPiece(to: 33700).adjustments.last?.effectiveRolls, (0.85 - 1.0) * (10.0 / 3.0)))
        #expect(isClose(try swapYixuanTwoPiece(to: 31400).adjustments.last?.effectiveRolls, (0.35 - 1.0) * (10.0 / 3.0)))
        #expect(isClose(try swapYixuanTwoPiece(to: 31500).adjustments.last?.effectiveRolls, -10.0 / 3.0))

        // Nicole (Support): ER 2pc (31600) vs AM 2pc (33000) vs AP 2pc (31300) -> all 0.0 diff!
        let nicole = try GradingFixtures.build(1031)
        func swapNicoleTwoPiece(to setID: Int) throws -> BuildGrade.Report {
            let swapped = nicole.discs.compactMap { disc in
                DriveDisc(slot: disc.slot, setID: disc.setID == 31600 ? setID : disc.setID,
                          rarity: disc.rarity, level: disc.level, main: disc.main, subs: disc.subs)
            }
            return try report(try #require(GradingFixtures.replacing(nicole, with: swapped)))
        }
        #expect(isClose(try report(nicole).adjustments.last?.effectiveRolls, 0))
        #expect(isClose(try swapNicoleTwoPiece(to: 33000).adjustments.last?.effectiveRolls, 0))
        #expect(isClose(try swapNicoleTwoPiece(to: 31300).adjustments.last?.effectiveRolls, 0))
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

    @Test func gradingFormatGuardsNonFiniteAndOutOfRangeValues() {
        #expect(GradingFormat.whole(.nan) == "0")
        #expect(GradingFormat.whole(.infinity) == "0")
        #expect(GradingFormat.whole(-.infinity) == "0")
        #expect(GradingFormat.whole(1e20) == String(Int.max))
        #expect(GradingFormat.whole(-1e20) == String(Int.min))
        #expect(GradingFormat.whole(Double(Int.max)) == String(Int.max))
        #expect(GradingFormat.whole(19.5) == "20")
        #expect(GradingFormat.whole(-19.5) == "-20")

        #expect(GradingFormat.oneDecimal(.nan) == "0.0")
        #expect(GradingFormat.oneDecimal(.infinity) == "0.0")
        #expect(GradingFormat.oneDecimal(-.infinity) == "0.0")
        #expect(GradingFormat.oneDecimal(-0.0) == "0.0")
        #expect(GradingFormat.oneDecimal(29.4) == "29.4")

        #expect(GradingFormat.signedOneDecimal(.nan) == "0.0")
        #expect(GradingFormat.signedOneDecimal(.infinity) == "0.0")
        #expect(GradingFormat.signedOneDecimal(-.infinity) == "0.0")
        #expect(GradingFormat.signedOneDecimal(1.25) == "+1.3")
        #expect(GradingFormat.signedOneDecimal(-1.25) == "-1.3")
    }

    @Test func gradingCreditGuardsZeroNegativeAndNonFiniteBreakpointDenominators() throws {
        let astraProfile = try #require(profiles[AgentID(1311)])
        for badPercent in [-100.0, -150.0, .nan, .infinity, -.infinity] {
            let disc = try #require(DriveDisc(
                slot: .four, setID: 31400, rarity: .s, level: 15,
                main: StatAmount(.atkPercent, badPercent),
                subs: [DiscSubstat(StatAmount(.flatATK, 19), rolls: .exact(1))]
            ))
            let build = try #require(AgentBuild(
                agentID: AgentID(1311), source: .enka, level: 60, mindscape: 0,
                engine: nil, discs: [disc], skills: [:], stats: [.atk: 3600]
            ))
            let credit = GradingCredit(build: build, profile: astraProfile, readings: [])
            #expect(credit.multiplier(for: .flatATK) == 1)
            #expect(credit.multiplier(for: .atkPercent) == 1)
        }
    }

    @Test func emptySlotsReportWeakestSlotFallsBackSafely() {
        let empty = BuildGrade.Report(roleClass: .critDPS, slots: [], adjustments: [], diagnostics: [])
        #expect(empty.slots.isEmpty)
        #expect(empty.score == 0)
        #expect(empty.weakestSlot.slot == .one)
        #expect(empty.weakestSlot.effectiveRolls == 0)
        #expect(empty.weakestSlot.headroom == 0)
        #expect(empty.weakestSlot.score == 0)
    }

    @Test func exactReadingsCoverOneThroughFourSubstatsAndLowerRarities() throws {
        let twoLine = try #require(DriveDisc(
            slot: .one, setID: 31000, rarity: .b, level: 0,
            main: StatAmount(.flatHP, 400),
            subs: [
                DiscSubstat(StatAmount(.critRate, 0.8), rolls: .exact(1)),
                DiscSubstat(StatAmount(.critDMG, 1.6), rolls: .exact(1)),
            ]
        ))
        #expect(DiscRollSteps.reading(for: twoLine, from: .enka) == .exact([.critRate: 1, .critDMG: 1]))

        let threeLine = try #require(DriveDisc(
            slot: .one, setID: 31000, rarity: .s, level: 0,
            main: StatAmount(.flatHP, 2200),
            subs: [
                DiscSubstat(StatAmount(.critRate, 2.4), rolls: .exact(1)),
                DiscSubstat(StatAmount(.critDMG, 4.8), rolls: .exact(1)),
                DiscSubstat(StatAmount(.atkPercent, 3.0), rolls: .exact(1)),
            ]
        ))
        #expect(DiscRollSteps.reading(for: threeLine, from: .enka) == .exact([.critRate: 1, .critDMG: 1, .atkPercent: 1]))

        let fourLine = try #require(DriveDisc(
            slot: .one, setID: 31000, rarity: .s, level: 15,
            main: StatAmount(.flatHP, 2200),
            subs: [
                DiscSubstat(StatAmount(.critRate, 7.2), rolls: .exact(3)),
                DiscSubstat(StatAmount(.critDMG, 14.4), rolls: .exact(3)),
                DiscSubstat(StatAmount(.atkPercent, 6.0), rolls: .exact(2)),
                DiscSubstat(StatAmount(.flatATK, 19), rolls: .exact(1)),
            ]
        ))
        #expect(DiscRollSteps.reading(for: fourLine, from: .enka)
                == .exact([.critRate: 3, .critDMG: 3, .atkPercent: 2, .flatATK: 1]))
    }
}
