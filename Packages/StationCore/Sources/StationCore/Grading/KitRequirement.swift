import Foundation

/// A build-sheet target for a specific kit effect. Percentage stats use percentage points.
/// Targets assume maxed skills unless the label specifies a rank or condition.
public struct KitRequirement: Hashable, Codable, Sendable {
    public struct Evaluation: Hashable, Sendable {
        public let total: Double
        public let target: Double
        public let remaining: Double
        public var progress: Double {
            guard total.isFinite, target.isFinite, target > 0 else { return 0 }
            return min(1, max(0, total / target))
        }
        public var isMet: Bool { remaining == 0 }
    }

    public let stat: StatKind
    public let target: Double
    public let label: String
    public let minimumMindscape: Int
    public let aboveTargetCredit: Double?

    public init?(_ stat: StatKind, target: Double, label: String, minimumMindscape: Int = 0,
                 aboveTargetCredit: Double? = nil) {
        guard Self.sheetStats.contains(stat), target.isFinite, target > 0,
              !label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              (0...6).contains(minimumMindscape),
              aboveTargetCredit.map({ Self.scalingStats[stat] != nil && (0..<1).contains($0) }) ?? true
        else { return nil }
        self.stat = stat
        self.target = target
        self.label = label
        self.minimumMindscape = minimumMindscape
        self.aboveTargetCredit = aboveTargetCredit
    }

    public func evaluate(_ build: AgentBuild) -> Evaluation? {
        guard build.mindscape >= minimumMindscape, let total = build.stats[stat], total.isFinite else { return nil }
        return Evaluation(total: total, target: target, remaining: max(0, target - total))
    }

    private static let sheetStats: Set<StatKind> = [
        .atk, .hp, .def, .critRate, .critDMG, .penRatio, .impact, .energyRegen,
        .anomalyMastery, .anomalyProficiency, .sheerForce,
    ]

    static let scalingStats: [StatKind: (flat: StatKind, percent: StatKind)] = [
        .atk: (.flatATK, .atkPercent), .hp: (.flatHP, .hpPercent), .def: (.flatDEF, .defPercent),
    ]

    private enum CodingKeys: String, CodingKey { case stat, target, label, minimumMindscape, aboveTargetCredit }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let requirement = KitRequirement(
            try c.decode(StatKind.self, forKey: .stat),
            target: try c.decode(Double.self, forKey: .target),
            label: try c.decode(String.self, forKey: .label),
            minimumMindscape: try c.decodeIfPresent(Int.self, forKey: .minimumMindscape) ?? 0,
            aboveTargetCredit: try c.decodeIfPresent(Double.self, forKey: .aboveTargetCredit)
        ) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Invalid kit requirement"))
        }
        self = requirement
    }
}
