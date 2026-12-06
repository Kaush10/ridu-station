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
        for (pulls, value) in cdf.enumerated() where value >= confidence - PullDistribution.tolerance {
            return pulls
        }
        return max(0, cdf.count - 1)
    }
}

public struct PullSimulationSummary: Hashable, Sendable {
    public let rawProbability: Double
    public let cashbackProbability: Double
    public let probabilityDelta: Double
    public let expectedRawPulls: Double
    public let expectedCashbackInitialPulls: Double
    public let hardCapPulls: Int
    public let rawMilestones: PullMilestones
    public let cashbackMilestones: PullMilestones

    public init(rawProbability: Double, cashbackProbability: Double, probabilityDelta: Double, expectedRawPulls: Double,
                expectedCashbackInitialPulls: Double, hardCapPulls: Int, rawMilestones: PullMilestones,
                cashbackMilestones: PullMilestones) {
        self.rawProbability = rawProbability
        self.cashbackProbability = cashbackProbability
        self.probabilityDelta = probabilityDelta
        self.expectedRawPulls = expectedRawPulls
        self.expectedCashbackInitialPulls = expectedCashbackInitialPulls
        self.hardCapPulls = hardCapPulls
        self.rawMilestones = rawMilestones
        self.cashbackMilestones = cashbackMilestones
    }
}

public struct PullGoalBreakdown: Hashable, Sendable, Identifiable {
    public let id: Int
    public let goalIndex: Int
    public let goal: PullGoal
    public let rawProbability: Double
    public let cashbackProbability: Double
    public let rawQuantiles: PullQuantiles
    public let cashbackQuantiles: PullQuantiles

    public init(goalIndex: Int, goal: PullGoal, rawProbability: Double, cashbackProbability: Double,
                rawQuantiles: PullQuantiles, cashbackQuantiles: PullQuantiles) {
        id = goalIndex
        self.goalIndex = goalIndex
        self.goal = goal
        self.rawProbability = rawProbability
        self.cashbackProbability = cashbackProbability
        self.rawQuantiles = rawQuantiles
        self.cashbackQuantiles = cashbackQuantiles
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
    public let summary: PullSimulationSummary
    public let goalBreakdowns: [PullGoalBreakdown]

    public func rawProbability(within pulls: Int) -> Double {
        Self.probability(in: rawCDF, within: pulls)
    }

    public func cashbackProbability(within pulls: Int) -> Double {
        Self.probability(in: cashbackCDF, within: pulls)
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
        for goal in goals where !goal.isSupported {
            throw .unsupportedChannel(goal.channel)
        }
        let clampedBudget = max(0, budget)
        let clampedSignal = max(0, startingResidualSignal)
        let channels = goals.map(\.channel)

        let rawCumulativeDistributions = try probabilityEngine.cumulativePulls(forChannels: channels, from: pity)
        let rawDistribution = rawCumulativeDistributions.last ?? .certainNow
        let rawCDFs = rawCumulativeDistributions.map(Self.cdf(from:))
        let rawCDF = rawCDFs.last ?? [1.0]

        let solver = PullCashbackSolver(probabilityEngine: probabilityEngine, cashbackProfile: cashbackProfile)
        let (cashbackCDFs, refundDistribution) = solver.solve(
            channels: channels,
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
            rawProbability: rawProbability,
            cashbackProbability: cashbackProbability,
            probabilityDelta: cashbackProbability - rawProbability,
            expectedRawPulls: rawDistribution.expectedPulls,
            expectedCashbackInitialPulls: expectedCashbackInitialPulls,
            hardCapPulls: rawDistribution.maxPulls,
            rawMilestones: PullMilestones(fromCDF: rawCDF),
            cashbackMilestones: PullMilestones(fromCDF: cashbackCDF)
        )

        var breakdowns: [PullGoalBreakdown] = []
        breakdowns.reserveCapacity(goals.count)
        for index in goals.indices {
            let goalRawCDF = rawCDFs[index]
            let goalCashbackCDF = cashbackCDFs[index]
            let rawQuantiles = PullQuantiles { PullMilestones.pullsNeeded(in: goalRawCDF, confidence: $0) }
            let cashbackQuantiles = PullQuantiles { PullMilestones.pullsNeeded(in: goalCashbackCDF, confidence: $0) }
            breakdowns.append(PullGoalBreakdown(
                goalIndex: index,
                goal: goals[index],
                rawProbability: PullSimulationReport.probability(in: goalRawCDF, within: clampedBudget),
                cashbackProbability: PullSimulationReport.probability(in: goalCashbackCDF, within: clampedBudget),
                rawQuantiles: rawQuantiles,
                cashbackQuantiles: cashbackQuantiles
            ))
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
