import Foundation

public struct BuildDiff: Hashable, Sendable {
    public let baseline: BuildSnapshot
    public let current: BuildSnapshot

    public init?(baseline: BuildSnapshot, current: BuildSnapshot) {
        guard baseline.agentID == current.agentID else { return nil }
        self.baseline = baseline
        self.current = current
    }

    public var buildChanged: Bool { baseline.contentHash != current.contentHash }

    public var effectiveRollsDelta: Double? { delta(\.effectiveRolls) }

    public var scoreDelta: Double? { delta(\.score) }

    public var tierDelta: Int? {
        guard let before = baseline.numbers, let after = current.numbers else { return nil }
        return after.tier.rank - before.tier.rank
    }

    public var effectiveRollsDeltaLabel: String? { effectiveRollsDelta.map(GradingFormat.signedOneDecimal) }

    private func delta(_ value: KeyPath<BuildSnapshot.Numbers, Double>) -> Double? {
        guard let before = baseline.numbers, let after = current.numbers else { return nil }
        let change = after[keyPath: value] - before[keyPath: value]
        return change.isFinite ? change : nil
    }
}

extension BuildDiff {
    public struct StatChange: Hashable, Sendable {
        public let stat: StatKind
        public let before: Double
        public let after: Double

        public var delta: Double { after - before }
    }

    public struct SlotChange: Hashable, Sendable {
        public enum Kind: Hashable, Sendable {
            case equipped
            case removed
            case swapped
            case leveled
        }

        public let slot: DiscSlot
        public let kind: Kind
        public let before: DriveDisc?
        public let after: DriveDisc?
        public let effectiveRollsBefore: Double?
        public let effectiveRollsAfter: Double?

        public var effectiveRollsDelta: Double? {
            guard let after = effectiveRollsAfter else { return nil }
            let change = after - (effectiveRollsBefore ?? 0)
            return change.isFinite ? change : nil
        }
    }

    /// The profile's valued stats that moved, most valued first. Empty when either snapshot predates stored builds.
    public func statChanges(profile: AgentBuildProfile) -> [StatChange] {
        guard let before = baseline.build, let after = current.build else { return [] }
        return profile.substatWeights.filter { $0.value.isFinite && $0.value > 0 }
            .sorted { ($1.value, $0.key.order) < ($0.value, $1.key.order) }
            .compactMap { stat, _ in
                guard let old = before.valuedTotal(stat), let new = after.valuedTotal(stat),
                      old.isFinite, new.isFinite else { return nil }
                let change = new - old
                guard change.isFinite, abs(change) >= 0.05 else { return nil }
                return StatChange(stat: stat, before: old, after: new)
            }
    }

    public func slotChanges(profile: AgentBuildProfile?) -> [SlotChange] {
        guard let before = baseline.build, let after = current.build else { return [] }
        let oldSlots = Self.slotRolls(before, profile: profile), newSlots = Self.slotRolls(after, profile: profile)
        return DiscSlot.allCases.compactMap { slot in
            let old = before.disc(in: slot), new = after.disc(in: slot)
            let kind: SlotChange.Kind
            switch (old, new) {
            case (nil, nil): return nil
            case (nil, _?): kind = .equipped
            case (_?, nil): kind = .removed
            case (let old?, let new?):
                guard old != new else { return nil }
                kind = new.isUpgrade(of: old) ? .leveled : .swapped
            }
            return SlotChange(slot: slot, kind: kind, before: old, after: new, effectiveRollsBefore: oldSlots[slot],
                              effectiveRollsAfter: newSlots[slot])
        }
    }

    private static func slotRolls(_ build: AgentBuild, profile: AgentBuildProfile?) -> [DiscSlot: Double] {
        guard let report = DiscGradingEngine.grade(build, profile: profile).report else { return [:] }
        return Dictionary(report.slots.map { ($0.slot, $0.effectiveRolls) }, uniquingKeysWith: { _, latest in latest })
    }
}

extension AgentBuild {
    /// A valued substat as the player reads it: the agent's total for stats the sheet carries, the sum of disc lines
    /// for the percent lines it does not (ATK%, HP%, DEF%). Flat lines have no reading of their own.
    public func valuedTotal(_ stat: StatKind) -> Double? {
        switch stat {
        case .atkPercent, .hpPercent, .defPercent:
            var total: Double = 0
            for disc in discs {
                if disc.main.stat == stat {
                    guard disc.main.value.isFinite else { return nil }
                    total += disc.main.value
                }
                for substat in disc.subs where substat.amount.stat == stat {
                    guard substat.amount.value.isFinite else { return nil }
                    total += substat.amount.value
                }
            }
            return total.isFinite ? total : nil
        case .flatATK, .flatHP, .flatDEF:
            return nil
        default:
            guard let value = stats[stat], value.isFinite else { return nil }
            return value
        }
    }
}

extension StatKind {
    var order: Int { Self.allCases.firstIndex(of: self) ?? 0 }
}

extension DriveDisc {
    func isUpgrade(of earlier: DriveDisc) -> Bool {
        guard setID == earlier.setID, rarity == earlier.rarity, main.stat == earlier.main.stat, level >= earlier.level
        else { return false }
        let values = Dictionary(subs.map { ($0.amount.stat, $0.amount.value) }, uniquingKeysWith: { _, latest in latest })
        return earlier.subs.allSatisfy { line in values[line.amount.stat].map { $0 >= line.amount.value } ?? false }
    }
}
