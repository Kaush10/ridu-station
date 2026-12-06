import Foundation
import Testing
@testable import StationCore

private struct SplitMix64 {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func nextUInt64() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    mutating func nextUnitDouble() -> Double {
        Double(nextUInt64() >> 11) * (1.0 / Double(UInt64(1) << 53))
    }
}

private struct IndependentMonteCarloOracle {
    struct Result {
        let rawWinRate: Double
        let cashbackWinRate: Double
        let meanRefundedPulls: Double
        let medianRefundedPulls: Int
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

    static func simulate(channels: [SignalChannel], pity: [SignalChannel: GachaPity], budget: Int,
                         startingResidualSignal: Int, m6ARankShare: Double, trials: Int = 200_000,
                         seed: UInt64 = 0x5A5A_5A31_3633_4D4F) -> Result {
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
            var exclusiveWins = 0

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
                            if exclusiveWins > 0 { signal += 40 }
                            exclusiveWins += 1
                            exGuar = false
                            goalIndex += 1
                        } else {
                            signal += 40
                            exGuar = true
                        }
                    } else {
                        wePity = 0
                        weAPity = 0
                        signal += 40
                        let won = weGuar || rng.nextUnitDouble() < 0.75
                        if won {
                            weGuar = false
                            goalIndex += 1
                        } else {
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
            medianRefundedPulls: median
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

        #expect(throws: PullPlanError.unsupportedChannel(.stable)) {
            try engine.solve(goals: [.generic(channel: .stable, label: nil)], budget: 50)
        }
        #expect(throws: PullPlanError.pityOutOfRange(.exclusive)) {
            try engine.solve(goals: [.generic(channel: .exclusive, label: nil)],
                             pity: [.exclusive: GachaPity(pulls: 90, guaranteed: false)], budget: 50)
        }
    }

    @Test func matchesIndependentMonteCarloOracleOnSingleAgentScenarios() throws {
        let goals: [PullGoal] = [.generic(channel: .exclusive, label: nil)]

        let fiftyFifty = try engine.solve(goals: goals, pity: [:], budget: 80, cashbackProfile: .mixed)
        let mcFifty = IndependentMonteCarloOracle.simulate(channels: [.exclusive], pity: [:], budget: 80,
                                                           startingResidualSignal: 0, m6ARankShare: 0.5)
        #expect(abs(fiftyFifty.summary.rawProbability - mcFifty.rawWinRate) < 0.005)
        #expect(abs(fiftyFifty.summary.cashbackProbability - mcFifty.cashbackWinRate) < 0.005)
        #expect(abs(fiftyFifty.refundDistribution.expectedRefundedPulls - mcFifty.meanRefundedPulls) < 0.25)

        let guaranteedPity: [SignalChannel: GachaPity] = [.exclusive: GachaPity(pulls: 0, guaranteed: true)]
        let guaranteed = try engine.solve(goals: goals, pity: guaranteedPity, budget: 72, cashbackProfile: .veteran)
        let mcGuaranteed = IndependentMonteCarloOracle.simulate(channels: [.exclusive], pity: guaranteedPity,
                                                                budget: 72, startingResidualSignal: 0,
                                                                m6ARankShare: 0.9, seed: 0x1111_2222_3333_4444)
        #expect(abs(guaranteed.summary.rawProbability - mcGuaranteed.rawWinRate) < 0.005)
        #expect(abs(guaranteed.summary.cashbackProbability - mcGuaranteed.cashbackWinRate) < 0.005)
        #expect(abs(guaranteed.refundDistribution.expectedRefundedPulls - mcGuaranteed.meanRefundedPulls) < 0.25)
    }

    @Test func matchesIndependentMonteCarloOracleOnSingleWEngineScenario() throws {
        let goals: [PullGoal] = [.generic(channel: .wEngine, label: nil)]
        let report = try engine.solve(goals: goals, pity: [:], budget: 68, cashbackProfile: .mixed)
        let mc = IndependentMonteCarloOracle.simulate(channels: [.wEngine], pity: [:], budget: 68,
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

        let mcEarly = IndependentMonteCarloOracle.simulate(channels: [.exclusive, .wEngine], pity: pity, budget: 105,
                                                           startingResidualSignal: 0, m6ARankShare: 0.0,
                                                           seed: 0xA1B2_C3D4_E5F6_0101)
        let mcMixed = IndependentMonteCarloOracle.simulate(channels: [.exclusive, .wEngine], pity: pity, budget: 105,
                                                           startingResidualSignal: 0, m6ARankShare: 0.5,
                                                           seed: 0xA1B2_C3D4_E5F6_0202)
        let mcVeteran = IndependentMonteCarloOracle.simulate(channels: [.exclusive, .wEngine], pity: pity, budget: 105,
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
        let goals: [PullGoal] = [
            .generic(channel: .exclusive, label: "M0"),
            .generic(channel: .exclusive, label: "M1"),
            .generic(channel: .exclusive, label: "M2"),
            .generic(channel: .wEngine, label: "W1"),
        ]
        let report = try engine.solve(goals: goals, pity: [:], budget: 300, startingResidualSignal: 12,
                                      cashbackProfile: .mixed)
        let mc = IndependentMonteCarloOracle.simulate(channels: [.exclusive, .exclusive, .exclusive, .wEngine],
                                                      pity: [:], budget: 300, startingResidualSignal: 12,
                                                      m6ARankShare: 0.5, seed: 0xDEAD_BEEF_CAFE_0201)
        #expect(abs(report.summary.rawProbability - mc.rawWinRate) < 0.005)
        #expect(abs(report.summary.cashbackProbability - mc.cashbackWinRate) < 0.005)
        #expect(abs(report.refundDistribution.expectedRefundedPulls - mc.meanRefundedPulls) < 0.4)
        #expect(abs(report.refundDistribution.medianRefundedPulls - mc.medianRefundedPulls) <= 1)
    }

    @Test func solvesFourGoalM2W1WithinPerformanceBudget() throws {
        let goals: [PullGoal] = [
            .generic(channel: .exclusive, label: "M0"),
            .generic(channel: .exclusive, label: "M1"),
            .generic(channel: .exclusive, label: "M2"),
            .generic(channel: .wEngine, label: "W1"),
        ]
        _ = try engine.solve(goals: goals, pity: [:], budget: 300, cashbackProfile: .mixed)

        let clock = ContinuousClock()
        let runs = 5
        var fastest = Duration.seconds(10)
        for _ in 0..<runs {
            let elapsed = try clock.measure {
                _ = try engine.solve(goals: goals, pity: [:], budget: 300, cashbackProfile: .mixed)
            }
            if elapsed < fastest { fastest = elapsed }
        }
        let milliseconds = Double(fastest.components.seconds) * 1000
            + Double(fastest.components.attoseconds) / 1e15
        #expect(milliseconds < 20.0, "M2W1 solve took \(milliseconds) ms")
    }
}
