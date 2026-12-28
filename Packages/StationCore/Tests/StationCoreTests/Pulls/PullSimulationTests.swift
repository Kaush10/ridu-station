import Foundation
import Testing
@testable import StationCore

private struct IndependentMonteCarloOracle {
    struct Outcomes {
        var totalSpent = 0.0
        var squaredSpent = 0.0
        var remainingOnSuccess = 0
        var milestoneCounts: [Int]

        init(goalCount: Int) {
            milestoneCounts = [Int](repeating: 0, count: goalCount + 1)
        }

        mutating func record(spent: Int, remaining: Int, reached: Int) {
            totalSpent += Double(spent)
            squaredSpent += Double(spent) * Double(spent)
            milestoneCounts[reached] += 1
            if reached == milestoneCounts.count - 1 { remainingOnSuccess += remaining }
        }

        var trials: Double { Double(milestoneCounts.reduce(0, +)) }
        var mean: Double { totalSpent / trials }
        var standardDeviation: Double { sqrt(max(0, squaredSpent / trials - mean * mean)) }
        var meanRemainingOnSuccess: Double? {
            guard let successes = milestoneCounts.last, successes > 0 else { return nil }
            return Double(remainingOnSuccess) / Double(successes)
        }
        var probabilities: [Double] { milestoneCounts.map { Double($0) / trials } }
    }

    struct Result {
        let rawWinRate: Double
        let cashbackWinRate: Double
        let meanRefundedPulls: Double
        let medianRefundedPulls: Int
        let rawOutcomes: Outcomes
        let cashbackOutcomes: Outcomes
    }

    static func sRate(channel: SignalChannel, pull: Int) -> Double {
        switch channel {
        case .exclusive, .stable:
            if pull >= 90 { return 1.0 }
            return min(1.0, 0.006 + 0.06 * Double(max(0, pull - 74 + 1)))
        case .wEngine, .bangboo:
            if pull >= 80 { return 1.0 }
            return min(1.0, 0.01 + ((1.0 - 0.01) / 16.0) * Double(max(0, pull - 65 + 1)))
        }
    }

    static func simulate(goals: [PullGoal], pity: [SignalChannel: GachaPity], budget: Int,
                         startingResidualSignal: Int, m6ARankShare: Double, trials: Int = 200_000,
                         seed: UInt64 = 0x5A5A_5A31_3633_4D4F) -> Result {
        let channels = goals.map(\.channel)
        let featuredPayouts = goals.map { goal in
            switch goal.kind {
            case .named(let target):
                return target.copy == .mindscape(0) ? 0 : 40
            case .generic(.exclusive, _, let isDuplicate):
                return isDuplicate ? 40 : 0
            case .generic(.wEngine, _, _):
                return 40
            }
        }
        var rng = SplitMix64(seed: seed)
        let startExPity = pity[.exclusive]?.pulls ?? 0
        let startExGuar = pity[.exclusive]?.guaranteed ?? false
        let startWePity = pity[.wEngine]?.pulls ?? 0
        let startWeGuar = pity[.wEngine]?.guaranteed ?? false
        let startTapes = startingResidualSignal / 20
        let startRemSignal = startingResidualSignal % 20

        var rawWins = 0
        var cashbackWins = 0
        var refundSum = 0
        var refundCounts = [Int](repeating: 0, count: max(64, budget + startTapes + 64))
        var rawOutcomes = Outcomes(goalCount: channels.count)
        var cashbackOutcomes = Outcomes(goalCount: channels.count)

        for _ in 0..<trials {
            var goalIndex = 0
            var exPity = startExPity
            var exGuar = startExGuar
            var exAPity = 0
            var wePity = startWePity
            var weGuar = startWeGuar
            var weAPity = 0

            var rawGoalIndex = 0
            var pullsSpent = 0
            var pullsLeft = budget + startTapes
            var signal = startRemSignal
            var totalRefunded = startTapes

            while pullsLeft > 0 && goalIndex < channels.count {
                pullsLeft -= 1
                pullsSpent += 1
                let channel = channels[goalIndex]
                let isExclusive = channel == .exclusive

                let ps: Double
                let aPityNow: Int
                if isExclusive {
                    exPity += 1
                    exAPity += 1
                    ps = sRate(channel: .exclusive, pull: exPity)
                    aPityNow = exAPity
                } else {
                    wePity += 1
                    weAPity += 1
                    ps = sRate(channel: .wEngine, pull: wePity)
                    aPityNow = weAPity
                }

                let paBase = isExclusive ? 0.094 : 0.15
                let pa = aPityNow >= 10 ? (1.0 - ps) : min(1.0 - ps, paBase)
                let roll = rng.nextUnitDouble()

                if roll < ps {
                    if isExclusive {
                        exPity = 0
                        exAPity = 0
                        let won = exGuar || rng.nextUnitDouble() < 0.5
                        if won {
                            signal += featuredPayouts[goalIndex]
                            exGuar = false
                            goalIndex += 1
                        } else {
                            signal += PullCashbackProfile.custom(m6ARankShare: m6ARankShare).lossTapes(on: .exclusive)
                                * ResidualSignalPayout.perTape
                            exGuar = true
                        }
                    } else {
                        wePity = 0
                        weAPity = 0
                        let won = weGuar || rng.nextUnitDouble() < 0.75
                        if won {
                            signal += featuredPayouts[goalIndex]
                            weGuar = false
                            goalIndex += 1
                        } else {
                            signal += 40
                            weGuar = true
                        }
                    }
                } else if roll < ps + pa {
                    if isExclusive {
                        exAPity = 0
                    } else {
                        weAPity = 0
                    }
                    let agentShare = isExclusive ? 0.75 : 0.25
                    if rng.nextUnitDouble() < agentShare && rng.nextUnitDouble() < m6ARankShare {
                        signal += 20
                    } else {
                        signal += 8
                    }
                }

                if pullsSpent <= budget {
                    rawGoalIndex = goalIndex
                }
                if signal >= 20 && goalIndex < channels.count {
                    let extra = signal / 20
                    signal %= 20
                    pullsLeft += extra
                    totalRefunded += extra
                }
            }

            if rawGoalIndex == channels.count {
                rawWins += 1
            }
            if goalIndex == channels.count {
                cashbackWins += 1
            }
            let rawSpent = min(pullsSpent, budget)
            rawOutcomes.record(spent: rawSpent, remaining: budget - rawSpent, reached: rawGoalIndex)
            cashbackOutcomes.record(spent: pullsSpent, remaining: pullsLeft, reached: goalIndex)
            refundSum += totalRefunded
            if totalRefunded >= refundCounts.count {
                refundCounts.append(contentsOf: repeatElement(0, count: totalRefunded - refundCounts.count + 16))
            }
            refundCounts[totalRefunded] += 1
        }

        let half = (trials + 1) / 2
        var running = 0
        var median = 0
        for (k, count) in refundCounts.enumerated() {
            running += count
            if running >= half {
                median = k
                break
            }
        }

        return Result(
            rawWinRate: Double(rawWins) / Double(trials),
            cashbackWinRate: Double(cashbackWins) / Double(trials),
            meanRefundedPulls: Double(refundSum) / Double(trials),
            medianRefundedPulls: median,
            rawOutcomes: rawOutcomes,
            cashbackOutcomes: cashbackOutcomes
        )
    }
}

struct PullSimulationTests {
    let engine = PullSimulationEngine()

    @Test func cashbackProfileClampsCustomSharesAndComputesFromRoster() throws {
        #expect(PullCashbackProfile.early.m6ARankShare == 0.0)
        #expect(PullCashbackProfile.mixed.m6ARankShare == 0.5)
        #expect(PullCashbackProfile.veteran.m6ARankShare == 0.9)
        #expect(PullCashbackProfile.custom(m6ARankShare: -0.4).m6ARankShare == 0.0)
        #expect(PullCashbackProfile.custom(m6ARankShare: 1.8).m6ARankShare == 1.0)
        #expect(PullCashbackProfile.custom(m6ARankShare: .nan).m6ARankShare == 0.0)

        #expect(PullCashbackProfile.fromRoster([]) == .mixed)

        let roster = [
            HoYoLABAgentSummary(id: AgentID(1011), name: "Anby", level: 60, mindscape: 6, rarity: .a,
                                attribute: .electric, specialty: .stun),
            HoYoLABAgentSummary(id: AgentID(1021), name: "Nicole", level: 60, mindscape: 6, rarity: .a,
                                attribute: .ether, specialty: .support),
            HoYoLABAgentSummary(id: AgentID(1031), name: "Billy", level: 50, mindscape: 3, rarity: .a,
                                attribute: .physical, specialty: .attack),
            HoYoLABAgentSummary(id: AgentID(1041), name: "Soukaku", level: 60, mindscape: 6, rarity: .a,
                                attribute: .ice, specialty: .support),
            HoYoLABAgentSummary(id: AgentID(1091), name: "Miyabi", level: 60, mindscape: 2, rarity: .s,
                                attribute: .ice, specialty: .anomaly),
        ]
        let computed = PullCashbackProfile.fromRoster(roster)
        #expect(computed == .custom(m6ARankShare: 0.75))
        #expect(abs(computed.m6ARankShare - 0.75) < 1e-12)

        for profile in [PullCashbackProfile.early, .mixed, .veteran, .custom(m6ARankShare: 0.35)] {
            let encoded = try JSONEncoder().encode(profile)
            #expect(try JSONDecoder().decode(PullCashbackProfile.self, from: encoded) == profile)
        }
    }

    @Test func structuralInvariantsHoldAcrossProfilesAndResidualSignal() throws {
        let m0 = try #require(PullTarget(agent: AgentID(1161), copy: .mindscape(0)))
        let w1 = try #require(PullTarget(agent: AgentID(1161), copy: .wEngine(refinement: 1)))
        let namedGoals: [PullGoal] = [.named(m0), .named(w1)]
        let genericGoals: [PullGoal] = [.generic(channel: .exclusive, label: nil), .generic(channel: .wEngine, label: nil)]
        let pity: [SignalChannel: GachaPity] = [
            .exclusive: GachaPity(pulls: 8, guaranteed: false),
            .wEngine: GachaPity(pulls: 32, guaranteed: false),
        ]

        let early = try engine.solve(goals: namedGoals, pity: pity, budget: 105, cashbackProfile: .early)
        let mixed = try engine.solve(goals: namedGoals, pity: pity, budget: 105, cashbackProfile: .mixed)
        let veteran = try engine.solve(goals: namedGoals, pity: pity, budget: 105, cashbackProfile: .veteran)
        let genericMixed = try engine.solve(goals: genericGoals, pity: pity, budget: 105, cashbackProfile: .mixed)

        #expect(mixed.rawCDF == genericMixed.rawCDF)
        #expect(mixed.cashbackCDF == genericMixed.cashbackCDF)
        #expect(mixed.summary == genericMixed.summary)
        #expect(mixed.refundDistribution == genericMixed.refundDistribution)
        #expect(mixed.rawOutcome == genericMixed.rawOutcome)
        #expect(mixed.cashbackOutcome == genericMixed.cashbackOutcome)

        #expect(mixed.rawCDF.count == mixed.summary.hardCapPulls + 1)
        #expect(mixed.cashbackCDF.count == mixed.rawCDF.count)
        #expect(mixed.rawCDF.last == 1.0)
        #expect(mixed.cashbackCDF.last == 1.0)
        #expect(mixed.refundDistribution.cumulative.last == 1.0)
        #expect(abs(mixed.refundDistribution.probabilities.reduce(0, +) - 1.0) < 1e-9)

        for n in mixed.rawCDF.indices {
            if n > 0 {
                #expect(mixed.rawCDF[n] >= mixed.rawCDF[n - 1] - 1e-12)
                #expect(mixed.cashbackCDF[n] >= mixed.cashbackCDF[n - 1] - 1e-12)
            }
            #expect(early.cashbackCDF[n] >= early.rawCDF[n] - 1e-12)
            #expect(mixed.cashbackCDF[n] >= early.cashbackCDF[n] - 1e-12)
            #expect(veteran.cashbackCDF[n] >= mixed.cashbackCDF[n] - 1e-12)
        }

        for k in 1..<mixed.refundDistribution.cumulative.count {
            #expect(mixed.refundDistribution.cumulative[k] >= mixed.refundDistribution.cumulative[k - 1] - 1e-12)
        }

        let with20Signal = try engine.solve(goals: namedGoals, pity: pity, budget: 105, startingResidualSignal: 20,
                                            cashbackProfile: .mixed)
        let withPlusOnePull = try engine.solve(goals: namedGoals, pity: pity, budget: 106, startingResidualSignal: 0,
                                               cashbackProfile: .mixed)
        #expect(abs(with20Signal.summary.cashbackProbability - withPlusOnePull.summary.cashbackProbability) < 1e-12)
        for n in 0..<(mixed.cashbackCDF.count - 1) {
            #expect(abs(with20Signal.cashbackCDF[n] - withPlusOnePull.cashbackCDF[n + 1]) < 1e-12)
        }
        #expect(abs(with20Signal.refundDistribution.effectiveBudget - withPlusOnePull.refundDistribution.effectiveBudget) < 1e-9)

        #expect(mixed.goalBreakdowns.count == 2)
        #expect(mixed.goalBreakdowns[0].rawProbability >= mixed.goalBreakdowns[1].rawProbability)
        #expect(mixed.goalBreakdowns[0].cashbackProbability >= mixed.goalBreakdowns[1].cashbackProbability)
        #expect(abs(mixed.goalBreakdowns[1].cashbackProbability - mixed.summary.cashbackProbability) < 1e-12)
        #expect(mixed.goalBreakdowns[1].cashbackQuantiles.fifty == mixed.summary.cashbackMilestones.p50)
        #expect(mixed.goalBreakdowns[1].cashbackQuantiles.eighty == mixed.summary.cashbackMilestones.p80)
        #expect(mixed.goalBreakdowns[1].cashbackQuantiles.ninetyFive == mixed.summary.cashbackMilestones.p95)
    }

    @Test func handlesEmptyGoalsZeroBudgetAndValidationErrors() throws {
        let empty = try engine.solve(goals: [], pity: [:], budget: 40, startingResidualSignal: 25)
        #expect(empty.rawCDF == [1.0])
        #expect(empty.cashbackCDF == [1.0])
        #expect(empty.summary.rawProbability == 1.0)
        #expect(empty.summary.cashbackProbability == 1.0)
        #expect(empty.refundDistribution.expectedRefundedPulls == 1.0)
        #expect(empty.refundDistribution.effectiveBudget == 41.0)
        #expect(empty.goalBreakdowns.isEmpty)

        let zero = try engine.solve(goals: [.generic(channel: .exclusive, label: nil)], pity: [:], budget: 0)
        #expect(zero.summary.rawProbability == 0.0)
        #expect(zero.summary.cashbackProbability == 0.0)
        #expect(zero.refundDistribution.expectedRefundedPulls == 0.0)
        #expect(zero.refundDistribution.medianRefundedPulls == 0)

        #expect(throws: PullPlanError.pityOutOfRange(.exclusive)) {
            try engine.solve(goals: [.generic(channel: .exclusive, label: nil)],
                             pity: [.exclusive: GachaPity(pulls: 90, guaranteed: false)], budget: 50)
        }
    }

    @Test func forcedAgentHitPreservesResidualSignalForTheNextChannel() throws {
        let weapon = try #require(PityModel(baseRate: 0.5, softPityStart: 2, softPityStep: 0, hardPity: 2, featuredRate: 1))
        let simulator = PullSimulationEngine(probabilityEngine: GachaProbabilityEngine(wEngine: weapon))
        let goals: [PullGoal] = [.generic(channel: .exclusive), .generic(channel: .wEngine)]
        let pity: [SignalChannel: GachaPity] = [.exclusive: .init(pulls: 89, guaranteed: true)]
        let report = try simulator.solve(goals: goals, pity: pity, budget: 2,
                                         startingResidualSignal: 12, cashbackProfile: .early)
        #expect(abs(report.summary.cashbackProbability - 0.65) < 1e-12)
        #expect(abs(report.refundDistribution.expectedRefundedPulls - 0.15) < 1e-12)
    }

    @Test func forcedLossPreservesResidualSignalForTheGuaranteedCycle() throws {
        let weapon = try #require(PityModel(baseRate: 0.5, softPityStart: 3, softPityStep: 0, hardPity: 3, featuredRate: 0.75))
        let simulator = PullSimulationEngine(probabilityEngine: GachaProbabilityEngine(wEngine: weapon))
        let goals: [PullGoal] = [.generic(channel: .wEngine)]
        let pity: [SignalChannel: GachaPity] = [.wEngine: .init(pulls: 2, guaranteed: false)]
        let report = try simulator.solve(goals: goals, pity: pity, budget: 1,
                                         startingResidualSignal: 16, cashbackProfile: .early)
        #expect(abs(report.summary.cashbackProbability - 0.969375) < 1e-12)
        #expect(abs(report.refundDistribution.expectedRefundedPulls - 0.550625) < 1e-12)
    }

    @Test func cashbackStopsAtCertaintyEvenWithDistantHardPity() throws {
        let model = try #require(PityModel(baseRate: 0.5, softPityStart: 2, softPityStep: 0.5,
                                           hardPity: .max, featuredRate: 0.5))
        let simulator = PullSimulationEngine(probabilityEngine: GachaProbabilityEngine(exclusive: model))
        let short = try #require(PityModel(baseRate: 0.5, softPityStart: 2, softPityStep: 0.5,
                                           hardPity: 2, featuredRate: 0.5))
        let reference = PullSimulationEngine(probabilityEngine: GachaProbabilityEngine(exclusive: short))
        let goals: [PullGoal] = [.generic(channel: .exclusive), .generic(channel: .exclusive)]
        let report = try simulator.solve(goals: goals, budget: 4)
        #expect(report.summary.hardCapPulls == 8)
        #expect(try report == reference.solve(goals: goals, budget: 4))
    }

    @Test func usesTheLastPossiblePullAsTheHardCapForCustomModels() throws {
        let model = try #require(PityModel(baseRate: 1, softPityStart: 5, softPityStep: 0, hardPity: 5, featuredRate: 1))
        let simulator = PullSimulationEngine(probabilityEngine: GachaProbabilityEngine(exclusive: model))
        let report = try simulator.solve(goals: [.generic(channel: .exclusive)], budget: 1)
        #expect(report.summary.hardCapPulls == 1)
        #expect(report.goalBreakdowns[0].hardCapPulls == 1)
        #expect(report.summary.verdict(includeCashback: false).headline == "Guaranteed — even at worst luck.")
    }

    @Test func oversizedSignalDoesNotAllocateOneBinPerTape() throws {
        for goals in [[], [PullGoal.generic(channel: .exclusive)]] {
            #expect(throws: PullPlanError.residualSignalOutOfRange) {
                try engine.solve(goals: goals, budget: 0, startingResidualSignal: .max)
            }
        }
    }

    @Test func acceptsTheLargestBudgetWithAnUpfrontRefund() throws {
        let report = try engine.solve(goals: [.generic(channel: .exclusive)], budget: Int.max, startingResidualSignal: 20)
        #expect(report.summary.cashbackProbability == 1)
        #expect(report.refundDistribution.expectedRefundedPulls > 1)
        let empty = try engine.solve(goals: [], budget: Int.max, startingResidualSignal: 20)
        #expect(empty.refundDistribution.expectedRefundedPulls == 1)
        #expect(empty.refundDistribution.effectiveBudget == Double(Int.max))
    }

    @Test func featuredCashbackDependsOnTheCopyBeingPulled() throws {
        let model = try #require(PityModel(baseRate: 1, softPityStart: 1, softPityStep: 0, hardPity: 1, featuredRate: 1))
        let simulator = PullSimulationEngine(probabilityEngine: GachaProbabilityEngine(exclusive: model))
        let miyabi = AgentID(1091)
        let sunbringer = AgentID(1601)
        let m0 = try #require(PullTarget(agent: miyabi, copy: .mindscape(0)))
        let otherM0 = try #require(PullTarget(agent: sunbringer, copy: .mindscape(0)))
        let m1 = try #require(PullTarget(agent: miyabi, copy: .mindscape(1)))
        let m2 = try #require(PullTarget(agent: miyabi, copy: .mindscape(2)))

        let newAgents = try simulator.solve(goals: [.named(m0), .named(otherM0), .named(m1)], budget: 2)
        #expect(newAgents.summary.cashbackProbability == 0)
        #expect(newAgents.refundDistribution.expectedRefundedPulls == 0)

        let duplicates = try simulator.solve(goals: [.named(m1), .named(m2)], budget: 1)
        #expect(duplicates.summary.cashbackProbability == 1)
        #expect(duplicates.refundDistribution.expectedRefundedPulls == 2)

        let generic = try simulator.solve(goals: [.generic(channel: .exclusive, isDuplicate: true),
                                                 .generic(channel: .exclusive, isDuplicate: true)], budget: 1)
        #expect(generic.cashbackCDF == duplicates.cashbackCDF)
        #expect(generic.refundDistribution == duplicates.refundDistribution)
    }

    @Test func fourEarlyWeaponSRanksCanFundASixPullCycle() throws {
        let weapon = try #require(PityModel(baseRate: 1, softPityStart: 1, softPityStep: 0, hardPity: 1, featuredRate: 0.5))
        let agent = try #require(PityModel(baseRate: 1e-6, softPityStart: 6, softPityStep: 0, hardPity: 6, featuredRate: 1))
        let simulator = PullSimulationEngine(probabilityEngine: GachaProbabilityEngine(exclusive: agent, wEngine: weapon))
        let report = try simulator.solve(goals: [.generic(channel: .wEngine), .generic(channel: .wEngine),
                                                 .generic(channel: .exclusive)], budget: 2)
        #expect(report.summary.cashbackProbability >= 0.25)
    }

    @Test func matchesIndependentMonteCarloOracleOnSingleAgentScenarios() throws {
        let goals: [PullGoal] = [.generic(channel: .exclusive, label: nil)]

        let fiftyFifty = try engine.solve(goals: goals, pity: [:], budget: 80, cashbackProfile: .mixed)
        let mcFifty = IndependentMonteCarloOracle.simulate(goals: goals, pity: [:], budget: 80,
                                                           startingResidualSignal: 0, m6ARankShare: 0.5)
        #expect(abs(fiftyFifty.summary.rawProbability - mcFifty.rawWinRate) < 0.005)
        #expect(abs(fiftyFifty.summary.cashbackProbability - mcFifty.cashbackWinRate) < 0.005)
        #expect(abs(fiftyFifty.refundDistribution.expectedRefundedPulls - mcFifty.meanRefundedPulls) < 0.25)

        let guaranteedPity: [SignalChannel: GachaPity] = [.exclusive: GachaPity(pulls: 0, guaranteed: true)]
        let guaranteed = try engine.solve(goals: goals, pity: guaranteedPity, budget: 72, cashbackProfile: .veteran)
        let mcGuaranteed = IndependentMonteCarloOracle.simulate(goals: goals, pity: guaranteedPity,
                                                                budget: 72, startingResidualSignal: 0,
                                                                m6ARankShare: 0.9, seed: 0x1111_2222_3333_4444)
        #expect(abs(guaranteed.summary.rawProbability - mcGuaranteed.rawWinRate) < 0.005)
        #expect(abs(guaranteed.summary.cashbackProbability - mcGuaranteed.cashbackWinRate) < 0.005)
        #expect(abs(guaranteed.refundDistribution.expectedRefundedPulls - mcGuaranteed.meanRefundedPulls) < 0.25)
    }

    @Test func matchesIndependentMonteCarloOracleOnSingleWEngineScenario() throws {
        let goals: [PullGoal] = [.generic(channel: .wEngine, label: nil)]
        let report = try engine.solve(goals: goals, pity: [:], budget: 68, cashbackProfile: .mixed)
        let mc = IndependentMonteCarloOracle.simulate(goals: goals, pity: [:], budget: 68,
                                                      startingResidualSignal: 0, m6ARankShare: 0.5,
                                                      seed: 0x7777_8888_9999_AAAA)
        #expect(abs(report.summary.rawProbability - mc.rawWinRate) < 0.005)
        #expect(abs(report.summary.cashbackProbability - mc.cashbackWinRate) < 0.005)
        #expect(abs(report.refundDistribution.expectedRefundedPulls - mc.meanRefundedPulls) < 0.25)
    }

    @Test func matchesIndependentMonteCarloOracleOn163MoeReferenceScenario() throws {
        let goals: [PullGoal] = [
            .generic(channel: .exclusive, label: "Featured Agent"),
            .generic(channel: .wEngine, label: "Featured W-Engine"),
        ]
        let pity: [SignalChannel: GachaPity] = [
            .exclusive: GachaPity(pulls: 8, guaranteed: false),
            .wEngine: GachaPity(pulls: 32, guaranteed: false),
        ]

        let early = try engine.solve(goals: goals, pity: pity, budget: 105, startingResidualSignal: 0,
                                     cashbackProfile: .early)
        let mixed = try engine.solve(goals: goals, pity: pity, budget: 105, startingResidualSignal: 0,
                                     cashbackProfile: .mixed)
        let veteran = try engine.solve(goals: goals, pity: pity, budget: 105, startingResidualSignal: 0,
                                       cashbackProfile: .veteran)

        #expect(abs(early.summary.rawProbability - 0.331605) < 1e-4)
        #expect(early.summary.cashbackProbability > early.summary.rawProbability + 0.10)
        #expect(early.refundDistribution.medianRefundedPulls >= 5)

        let mcEarly = IndependentMonteCarloOracle.simulate(goals: goals, pity: pity, budget: 105,
                                                           startingResidualSignal: 0, m6ARankShare: 0.0,
                                                           seed: 0xA1B2_C3D4_E5F6_0101)
        let mcMixed = IndependentMonteCarloOracle.simulate(goals: goals, pity: pity, budget: 105,
                                                           startingResidualSignal: 0, m6ARankShare: 0.5,
                                                           seed: 0xA1B2_C3D4_E5F6_0202)
        let mcVeteran = IndependentMonteCarloOracle.simulate(goals: goals, pity: pity, budget: 105,
                                                             startingResidualSignal: 0, m6ARankShare: 0.9,
                                                             seed: 0xA1B2_C3D4_E5F6_0303)

        #expect(abs(early.summary.rawProbability - mcEarly.rawWinRate) < 0.005)
        #expect(abs(early.summary.cashbackProbability - mcEarly.cashbackWinRate) < 0.005)
        #expect(abs(early.refundDistribution.expectedRefundedPulls - mcEarly.meanRefundedPulls) < 0.25)
        #expect(abs(early.refundDistribution.medianRefundedPulls - mcEarly.medianRefundedPulls) <= 1)

        #expect(abs(mixed.summary.cashbackProbability - mcMixed.cashbackWinRate) < 0.005)
        #expect(abs(mixed.refundDistribution.expectedRefundedPulls - mcMixed.meanRefundedPulls) < 0.25)
        #expect(abs(mixed.refundDistribution.medianRefundedPulls - mcMixed.medianRefundedPulls) <= 1)

        #expect(abs(veteran.summary.cashbackProbability - mcVeteran.cashbackWinRate) < 0.005)
        #expect(abs(veteran.refundDistribution.expectedRefundedPulls - mcVeteran.meanRefundedPulls) < 0.25)
        #expect(abs(veteran.refundDistribution.medianRefundedPulls - mcVeteran.medianRefundedPulls) <= 1)
    }

    @Test func matchesIndependentMonteCarloOracleOnM2W1MultiCopyPlan() throws {
        let plan = try #require(TargetPlan(agent: AgentID(1091), "M2W1"))
        let goals = plan.targets.map { PullGoal.named($0) }
        let report = try engine.solve(goals: goals, pity: [:], budget: 300, startingResidualSignal: 12,
                                      cashbackProfile: .mixed)
        let mc = IndependentMonteCarloOracle.simulate(goals: goals,
                                                      pity: [:], budget: 300, startingResidualSignal: 12,
                                                      m6ARankShare: 0.5, seed: 0xDEAD_BEEF_CAFE_0201)
        checkMonteCarlo(report, against: mc, scenario: "M2W1", rawTolerance: 0.005)
        try checkOutcomes(report.rawOutcome, against: mc.rawOutcomes, mode: "raw")
        try checkOutcomes(report.cashbackOutcome, against: mc.cashbackOutcomes, mode: "cashback")
    }

    @Test func outcomeStatsCountRefundFundedPullsAndUnusedTapes() throws {
        let goals: [PullGoal] = [.generic(channel: .wEngine), .generic(channel: .exclusive)]
        let pity: [SignalChannel: GachaPity] = [
            .wEngine: .init(pulls: 79, guaranteed: true),
            .exclusive: .init(pulls: 89, guaranteed: true),
        ]
        let report = try engine.solve(goals: goals, pity: pity, budget: 1)
        #expect(report.rawOutcome.expectedPullsSpent == 1)
        #expect(report.rawOutcome.expectedRemainingOnSuccess == nil)
        #expect(report.rawOutcome.standardDeviation == 0)
        #expect(report.rawOutcome.expectedRange == 1...1)
        #expect(report.rawOutcome.milestoneStopProbabilities == [0, 1, 0])
        #expect(report.cashbackOutcome.expectedPullsSpent == 2)
        #expect(report.cashbackOutcome.expectedRemainingOnSuccess == 1)
        #expect(report.cashbackOutcome.standardDeviation == 0)
        #expect(report.cashbackOutcome.expectedRange == 2...2)
        #expect(report.cashbackOutcome.milestoneStopProbabilities == [0, 0, 1])

        let empty = try engine.solve(goals: [], budget: 10, startingResidualSignal: 40)
        #expect(empty.rawOutcome.expectedRemainingOnSuccess == 10)
        #expect(empty.cashbackOutcome.expectedRemainingOnSuccess == 12)
        #expect(empty.cashbackOutcome.expectedRange == 0...0)
        #expect(empty.cashbackOutcome.milestoneStopProbabilities == [1])

        let zero = try engine.solve(goals: goals, pity: pity, budget: 0)
        #expect(zero.cashbackOutcome.expectedPullsSpent == 0)
        #expect(zero.cashbackOutcome.expectedRemainingOnSuccess == nil)
        #expect(zero.cashbackOutcome.milestoneStopProbabilities == [1, 0, 0])

        let funded = try engine.solve(goals: goals, pity: pity, budget: 10)
        #expect(funded.rawOutcome.expectedRemainingOnSuccess == 8)
        #expect(funded.cashbackOutcome.expectedRemainingOnSuccess == 10)
    }

    private func checkOutcomes(_ stats: PullOutcomeStats, against oracle: IndependentMonteCarloOracle.Outcomes,
                               mode: String) throws {
        let spentDelta = stats.expectedPullsSpent - oracle.mean
        let remaining = try #require(stats.expectedRemainingOnSuccess)
        let oracleRemaining = try #require(oracle.meanRemainingOnSuccess)
        let remainingDelta = remaining - oracleRemaining
        let deviationDelta = stats.standardDeviation - oracle.standardDeviation
        let probabilities = stats.milestoneStopProbabilities
        let deltas = zip(probabilities, oracle.probabilities).map { $0 - $1 }
        print("Outcome oracle 200000 trials, \(mode): spent \(spentDelta), remaining \(remainingDelta), "
              + "standard deviation \(deviationDelta), milestones \(deltas)")
        #expect(abs(spentDelta) < 0.5)
        #expect(abs(remainingDelta) < 0.5)
        #expect(abs(deviationDelta) < 0.5)
        #expect(probabilities.count == oracle.milestoneCounts.count)
        #expect(abs(probabilities.reduce(0, +) - 1) < 1e-9)
        #expect(probabilities.allSatisfy { 0...1 ~= $0 })
        #expect(deltas.allSatisfy { abs($0) < 0.003 })
    }

    @Test(arguments: [false, true])
    func matchesIndependentMonteCarloOracleOnTwoNamedAgents(duplicates: Bool) throws {
        let first = try #require(PullTarget(agent: AgentID(1091), copy: .mindscape(duplicates ? 1 : 0)))
        let second = try #require(PullTarget(agent: AgentID(duplicates ? 1091 : 1601), copy: .mindscape(duplicates ? 2 : 0)))
        let goals: [PullGoal] = [.named(first), .named(second)]
        let report = try engine.solve(goals: goals, budget: 148)
        let mc = IndependentMonteCarloOracle.simulate(goals: goals, pity: [:], budget: 148, startingResidualSignal: 0,
                                                      m6ARankShare: 0.5)
        checkMonteCarlo(report, against: mc, scenario: duplicates ? "Miyabi M1 + M2" : "Miyabi M0 + Sunbringer M0")
    }

    @Test(arguments: [12, 16], [false, true])
    func matchesIndependentMonteCarloOracleWithResidualRemainders(signal: Int, twoGoals: Bool) throws {
        var goals: [PullGoal] = [.generic(channel: .exclusive)]
        if twoGoals { goals.append(.generic(channel: .wEngine)) }
        let budget = twoGoals ? 105 : 80
        let pity: [SignalChannel: GachaPity] = [
            .exclusive: GachaPity(pulls: 8, guaranteed: false),
            .wEngine: GachaPity(pulls: 32, guaranteed: false),
        ]
        let report = try engine.solve(goals: goals, pity: pity, budget: budget, startingResidualSignal: signal)
        let mc = IndependentMonteCarloOracle.simulate(goals: goals, pity: pity, budget: budget, startingResidualSignal: signal,
                                                      m6ARankShare: 0.5, seed: 0xA1B2_C3D4_E5F6_0202)
        checkMonteCarlo(report, against: mc, scenario: "\(goals.count) goals, \(signal) Residual Signal")
    }

    private func checkMonteCarlo(_ report: PullSimulationReport, against oracle: IndependentMonteCarloOracle.Result,
                                 scenario: String, rawTolerance: Double = 0.0035) {
        let rawDelta = report.summary.rawProbability - oracle.rawWinRate
        let cashbackDelta = report.summary.cashbackProbability - oracle.cashbackWinRate
        let refundDelta = report.refundDistribution.expectedRefundedPulls - oracle.meanRefundedPulls
        print("Oracle 200000 trials, \(scenario): raw delta \(rawDelta), cashback delta \(cashbackDelta), refund delta \(refundDelta)")
        #expect(abs(rawDelta) < rawTolerance)
        #expect(abs(cashbackDelta) < 0.0035)
        #expect(abs(refundDelta) < 0.25)
        #expect(abs(report.refundDistribution.medianRefundedPulls - oracle.medianRefundedPulls) <= 1)
    }

    @Test func solvesFourGoalM2W1WithinPerformanceBudget() throws {
        let plan = try #require(TargetPlan(agent: AgentID(1091), "M2W1"))
        let goals = plan.targets.map { PullGoal.named($0) }
        let reference = try engine.solve(goals: goals, budget: 300, startingResidualSignal: 12)

        #expect(reference.goalBreakdowns.count == 4)
#if !DEBUG
        let clock = ContinuousClock()
        var samples: [Double] = []
        for _ in 0..<11 {
            let start = clock.now
            let report = try engine.solve(goals: goals, budget: 300, startingResidualSignal: 12)
            let elapsed = start.duration(to: clock.now)
            samples.append(Double(elapsed.components.seconds) * 1000 + Double(elapsed.components.attoseconds) / 1e15)
            #expect(report.summary == reference.summary)
            #expect(report.refundDistribution == reference.refundDistribution)
            #expect(report.rawOutcome == reference.rawOutcome)
            #expect(report.cashbackOutcome == reference.cashbackOutcome)
            #expect(report.goalBreakdowns.count == 4)
        }
        let sorted = samples.sorted()
        let median = sorted[sorted.count / 2]
        print("M2W1 solve ms, 1 warmup, 11 timed runs, 0 solve errors: \(samples)")
        print("M2W1 median ms: \(median), range: \(sorted[0])...\(sorted[sorted.count - 1])")
        #expect(median < 2.0)
#endif
    }
}
