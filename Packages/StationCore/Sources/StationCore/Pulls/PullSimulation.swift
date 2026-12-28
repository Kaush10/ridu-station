import Foundation

public struct PullMilestones: Hashable, Sendable {
    public let p10: Int
    public let p25: Int
    public let p50: Int
    public let p75: Int
    public let p80: Int
    public let p90: Int
    public let p95: Int

    public init(p10: Int, p25: Int, p50: Int, p75: Int, p80: Int, p90: Int, p95: Int) {
        self.p10 = p10
        self.p25 = p25
        self.p50 = p50
        self.p75 = p75
        self.p80 = p80
        self.p90 = p90
        self.p95 = p95
    }

    init(fromCDF cdf: [Double]) {
        self.init(
            p10: Self.pullsNeeded(in: cdf, confidence: 0.10),
            p25: Self.pullsNeeded(in: cdf, confidence: 0.25),
            p50: Self.pullsNeeded(in: cdf, confidence: 0.50),
            p75: Self.pullsNeeded(in: cdf, confidence: 0.75),
            p80: Self.pullsNeeded(in: cdf, confidence: 0.80),
            p90: Self.pullsNeeded(in: cdf, confidence: 0.90),
            p95: Self.pullsNeeded(in: cdf, confidence: 0.95)
        )
    }

    static func pullsNeeded(in cdf: [Double], confidence: Double) -> Int {
        for (pulls, value) in cdf.enumerated() where value >= PullDistribution.threshold(for: confidence) {
            return pulls
        }
        return max(0, cdf.count - 1)
    }
}

public struct PullSimulationSummary: Hashable, Sendable {
    public let budget: Int
    public let rawProbability: Double
    public let cashbackProbability: Double
    public let probabilityDelta: Double
    public let expectedRawPulls: Double
    public let expectedCashbackInitialPulls: Double
    public let hardCapPulls: Int
    public let rawMilestones: PullMilestones
    public let cashbackMilestones: PullMilestones

    public init(budget: Int, rawProbability: Double, cashbackProbability: Double, probabilityDelta: Double,
                expectedRawPulls: Double,
                expectedCashbackInitialPulls: Double, hardCapPulls: Int, rawMilestones: PullMilestones,
                cashbackMilestones: PullMilestones) {
        self.budget = budget
        self.rawProbability = rawProbability
        self.cashbackProbability = cashbackProbability
        self.probabilityDelta = probabilityDelta
        self.expectedRawPulls = expectedRawPulls
        self.expectedCashbackInitialPulls = expectedCashbackInitialPulls
        self.hardCapPulls = hardCapPulls
        self.rawMilestones = rawMilestones
        self.cashbackMilestones = cashbackMilestones
    }
    public func verdict(includeCashback: Bool) -> PullOddsVerdict {
        PullOddsVerdict.evaluate(probability: includeCashback ? cashbackProbability : rawProbability,
                                 atPulls: budget, hardCapPulls: hardCapPulls)
    }
}

public struct PullGoalBreakdown: Hashable, Sendable, Identifiable {
    public let id: Int
    public let goalIndex: Int
    public let goal: PullGoal
    public let rawProbability: Double
    public let cashbackProbability: Double
    public var hardCapPulls: Int { rawCDF.count - 1 }
    public let rawMilestones: PullMilestones
    public let cashbackMilestones: PullMilestones

    private let rawCDF: [Double]
    private let cashbackCDF: [Double]

    public var cashbackQuantiles: PullQuantiles {
        PullQuantiles(fifty: cashbackMilestones.p50, eighty: cashbackMilestones.p80, ninetyFive: cashbackMilestones.p95)
    }

    init(goalIndex: Int, goal: PullGoal, budget: Int, rawCDF: [Double], cashbackCDF: [Double]) {
        id = goalIndex
        self.goalIndex = goalIndex
        self.goal = goal
        self.rawCDF = rawCDF
        self.cashbackCDF = cashbackCDF
        rawProbability = PullSimulationReport.probability(in: rawCDF, within: budget)
        cashbackProbability = PullSimulationReport.probability(in: cashbackCDF, within: budget)
        rawMilestones = PullMilestones(fromCDF: rawCDF)
        cashbackMilestones = PullMilestones(fromCDF: cashbackCDF)
    }

    public func verdict(atPulls pulls: Int, includeCashback: Bool) -> PullOddsVerdict {
        let probability = PullSimulationReport.probability(in: includeCashback ? cashbackCDF : rawCDF, within: pulls)
        return PullOddsVerdict.evaluate(probability: probability, atPulls: pulls, hardCapPulls: hardCapPulls)
    }
}

public struct PullOutcomeStats: Hashable, Sendable {
    /// Pulls executed before finishing the goals or running out of tapes, including any funded by cashback.
    public let expectedPullsSpent: Double
    /// Unused tapes on success, including cashback available before the final hit.
    public let expectedRemainingOnSuccess: Double?
    public let standardDeviation: Double
    /// One standard deviation on each side of the mean, rounded outward and bounded by feasible pull counts.
    public let expectedRange: ClosedRange<Int>
    /// Index k is the probability of stopping with exactly k goals complete.
    public let milestoneStopProbabilities: [Double]

    init(mean: Double, secondMoment: Double, remainingOnSuccess: Double?, maximumPulls: Int,
         milestoneStopProbabilities: [Double]) {
        expectedPullsSpent = mean
        expectedRemainingOnSuccess = remainingOnSuccess
        standardDeviation = sqrt(max(0, secondMoment - mean * mean))
        let maximum = Double(maximumPulls)
        let lower = min(maximum, max(0, mean - standardDeviation))
        let upper = min(maximum, max(0, mean + standardDeviation))
        expectedRange = Int(lower.rounded(.down))...Int(upper.rounded(.up))
        self.milestoneStopProbabilities = milestoneStopProbabilities
    }

    static func raw(cdfs: [[Double]], budget: Int) -> Self {
        let finalCDF = cdfs.last ?? [1]
        let maxPulls = min(budget, finalCDF.count - 1)
        var previous = 0.0
        var successFirst = 0.0
        var successSecond = 0.0
        for pulls in 0...maxPulls {
            let cumulative = finalCDF[pulls]
            let mass = cumulative - previous
            let count = Double(pulls)
            successFirst += mass * count
            successSecond += mass * count * count
            previous = cumulative
        }
        let miss = 1 - previous
        let exhausted = Double(budget)
        let remaining = previous > 0 ? max(0, exhausted - successFirst / previous) : nil

        var reachedPrevious = 1.0
        var stops = cdfs.map { cdf in
            let reached = min(reachedPrevious, PullSimulationReport.probability(in: cdf, within: budget))
            let stop = reachedPrevious - reached
            reachedPrevious = reached
            return stop
        }
        stops.append(reachedPrevious)
        return Self(mean: successFirst + miss * exhausted, secondMoment: successSecond + miss * exhausted * exhausted,
                    remainingOnSuccess: remaining, maximumPulls: maxPulls, milestoneStopProbabilities: stops)
    }
}

public struct PullSimulationReport: Hashable, Sendable {
    public let goals: [PullGoal]
    public let budget: Int
    public let startingResidualSignal: Int
    public let cashbackProfile: PullCashbackProfile
    public let rawDistribution: PullDistribution
    public let rawCDF: [Double]
    public let cashbackCDF: [Double]
    public let refundDistribution: RefundDistribution
    public let rawOutcome: PullOutcomeStats
    public let cashbackOutcome: PullOutcomeStats
    public let summary: PullSimulationSummary
    public let goalBreakdowns: [PullGoalBreakdown]

    public func rawProbability(within pulls: Int) -> Double {
        Self.probability(in: rawCDF, within: pulls)
    }

    public func cashbackProbability(within pulls: Int) -> Double {
        Self.probability(in: cashbackCDF, within: pulls)
    }

    public func verdict(atPulls pulls: Int, includeCashback: Bool) -> PullOddsVerdict {
        let probability = includeCashback ? cashbackProbability(within: pulls) : rawProbability(within: pulls)
        return PullOddsVerdict.evaluate(probability: probability, atPulls: pulls, hardCapPulls: summary.hardCapPulls)
    }

    static func probability(in cdf: [Double], within pulls: Int) -> Double {
        guard pulls >= 0, !cdf.isEmpty else { return 0 }
        guard pulls < cdf.count else { return 1 }
        return cdf[pulls]
    }
}

public struct PullSimulationEngine: Hashable, Sendable {
    public let probabilityEngine: GachaProbabilityEngine

    public init(probabilityEngine: GachaProbabilityEngine = GachaProbabilityEngine()) {
        self.probabilityEngine = probabilityEngine
    }

    public func solve(goals: [PullGoal], pity: [SignalChannel: GachaPity] = [:], budget: Int,
                      startingResidualSignal: Int = 0, cashbackProfile: PullCashbackProfile = .mixed)
        throws(PullPlanError) -> PullSimulationReport {
        let clampedBudget = max(0, budget)
        let clampedSignal = max(0, startingResidualSignal)
        // The dense refund distribution stores two Doubles per upfront tape. Limit
        // zero padding from imported balances to 16 MiB, including on empty plans.
        guard clampedSignal / ResidualSignalPayout.perTape <= 1_048_576 else { throw .residualSignalOutOfRange }
        let channels = goals.map(\.channel)

        let rawCumulativeDistributions = try probabilityEngine.cumulativePulls(forChannels: channels, from: pity)
        let rawDistribution = rawCumulativeDistributions.last ?? .certainNow
        let rawCDFs = rawCumulativeDistributions.map(Self.cdf(from:))
        let rawCDF = rawCDFs.last ?? [1.0]

        let solver = PullCashbackSolver(probabilityEngine: probabilityEngine, cashbackProfile: cashbackProfile)
        let (cashbackCDFs, refundDistribution, cashbackOutcome) = solver.solve(
            goals: goals,
            pity: pity,
            budget: clampedBudget,
            startingResidualSignal: clampedSignal,
            rawHardCaps: rawCumulativeDistributions.map(\.maxPulls)
        )
        let cashbackCDF = cashbackCDFs.last ?? [1.0]

        let rawProbability = PullSimulationReport.probability(in: rawCDF, within: clampedBudget)
        let cashbackProbability = PullSimulationReport.probability(in: cashbackCDF, within: clampedBudget)
        let expectedCashbackInitialPulls = Self.expectedPulls(fromCDF: cashbackCDF)

        let summary = PullSimulationSummary(
            budget: clampedBudget,
            rawProbability: rawProbability,
            cashbackProbability: cashbackProbability,
            probabilityDelta: cashbackProbability - rawProbability,
            expectedRawPulls: rawDistribution.expectedPulls,
            expectedCashbackInitialPulls: expectedCashbackInitialPulls,
            hardCapPulls: rawDistribution.maxPulls,
            rawMilestones: PullMilestones(fromCDF: rawCDF),
            cashbackMilestones: PullMilestones(fromCDF: cashbackCDF)
        )

        let breakdowns = goals.indices.map { index in
            PullGoalBreakdown(goalIndex: index, goal: goals[index], budget: clampedBudget,
                              rawCDF: rawCDFs[index], cashbackCDF: cashbackCDFs[index])
        }

        return PullSimulationReport(
            goals: goals,
            budget: clampedBudget,
            startingResidualSignal: clampedSignal,
            cashbackProfile: cashbackProfile,
            rawDistribution: rawDistribution,
            rawCDF: rawCDF,
            cashbackCDF: cashbackCDF,
            refundDistribution: refundDistribution,
            rawOutcome: .raw(cdfs: rawCDFs, budget: clampedBudget),
            cashbackOutcome: cashbackOutcome,
            summary: summary,
            goalBreakdowns: breakdowns
        )
    }

    private static func cdf(from distribution: PullDistribution) -> [Double] {
        var result: [Double] = []
        result.reserveCapacity(distribution.probabilities.count)
        var running = 0.0
        for p in distribution.probabilities {
            running = min(1, running + p)
            result.append(running)
        }
        if !result.isEmpty {
            result[result.count - 1] = 1
        }
        return result
    }

    private static func expectedPulls(fromCDF cdf: [Double]) -> Double {
        guard cdf.count > 1 else { return 0 }
        var expected = 0.0
        for index in 0..<(cdf.count - 1) {
            expected += max(0, 1 - cdf[index])
        }
        return expected
    }
}
