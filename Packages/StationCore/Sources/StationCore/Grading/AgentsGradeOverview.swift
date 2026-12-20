public struct AgentsGradeOverview: Sendable {
    public struct TierCount: Hashable, Sendable {
        public let tier: BuildGrade.Tier
        public let count: Int
    }

    public struct Upgrade: Hashable, Sendable {
        public let agentID: AgentID
        public let currentTier: BuildGrade.Tier
        public let rollsToNextTier: Double
        public let weakestSlot: DiscSlot
    }

    public let gradedCount: Int
    public let averageScore: Double?
    public var averageTier: BuildGrade.Tier? { averageScore.map(BuildGrade.Tier.init(score:)) }
    public let averageEffectiveRolls: Double?
    public let histogram: [TierCount]
    public let upgradeNext: [Upgrade]

    public init(grades: [AgentID: BuildGrade]) {
        let reports = grades.sorted { $0.key < $1.key }.compactMap { $0.value.report }
        gradedCount = reports.count
        averageScore = Self.average(reports.map(\.score))
        averageEffectiveRolls = Self.average(reports.map(\.effectiveRolls))

        let countsByTier = Dictionary(grouping: reports, by: \.tier)
        histogram = BuildGrade.Tier.allCases.map { TierCount(tier: $0, count: countsByTier[$0]?.count ?? 0) }
        upgradeNext = BuildGrade.closestUpgrades(in: grades).compactMap { agentID in
            guard let report = grades[agentID]?.report, !report.slots.isEmpty,
                  let rolls = report.rollsToNextTier, rolls.isFinite else { return nil }
            return Upgrade(agentID: agentID, currentTier: report.tier, rollsToNextTier: rolls,
                           weakestSlot: report.weakestSlot.slot)
        }
    }

    private static func average(_ values: [Double]) -> Double? {
        let finite = values.filter(\.isFinite)
        guard !finite.isEmpty else { return nil }
        let result = finite.reduce(0, +) / Double(finite.count)
        return result.isFinite ? result : nil
    }
}
