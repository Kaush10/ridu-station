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

    public var tierDelta: Int? {
        guard let before = baseline.numbers, let after = current.numbers else { return nil }
        return after.tier.rank - before.tier.rank
    }

    public var effectiveRollsDelta: Double? {
        guard let before = baseline.numbers, let after = current.numbers else { return nil }
        let change = after.effectiveRolls - before.effectiveRolls
        return change.isFinite ? change : nil
    }

    public var effectiveRollsDeltaLabel: String? { effectiveRollsDelta.map(GradingFormat.signedOneDecimal) }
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
            guard let after = effectiveRollsAfter, let earlier = before == nil ? 0 : effectiveRollsBefore
            else { return nil }
            let change = after - earlier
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
        let beforeDiscs = before.discs
        let afterDiscs = after.discs
        let beforeIdx = Self.discIndicesBySlot(beforeDiscs)
        let afterIdx = Self.discIndicesBySlot(afterDiscs)
        var changed: [(slot: DiscSlot, kind: SlotChange.Kind, oldIdx: Int, newIdx: Int)] = []
        changed.reserveCapacity(DiscSlot.allCases.count)
        var changedMask: UInt8 = 0
        for slot in DiscSlot.allCases {
            let oldIdx = Self.index(for: slot, in: beforeIdx)
            let newIdx = Self.index(for: slot, in: afterIdx)
            let kind: SlotChange.Kind
            if oldIdx < 0 && newIdx < 0 {
                continue
            } else if oldIdx < 0 {
                kind = .equipped
            } else if newIdx < 0 {
                kind = .removed
            } else {
                let old = beforeDiscs[oldIdx]
                let new = afterDiscs[newIdx]
                guard !BuildSnapshot.hasSameCanonicalDisc(old, new) else { continue }
                kind = new.isUpgrade(of: old) ? .leveled : .swapped
            }
            changedMask |= 1 &<< slot.rawValue
            changed.append((slot, kind, oldIdx, newIdx))
        }
        guard !changed.isEmpty else { return [] }
        let oldSlots = Self.slotRolls(before, profile: profile, slotMask: changedMask)
        let newSlots = Self.slotRolls(after, profile: profile, slotMask: changedMask)
        return changed.map { item in
            SlotChange(slot: item.slot, kind: item.kind,
                       before: item.oldIdx >= 0 ? beforeDiscs[item.oldIdx] : nil,
                       after: item.newIdx >= 0 ? afterDiscs[item.newIdx] : nil,
                       effectiveRollsBefore: Self.roll(for: item.slot, in: oldSlots),
                       effectiveRollsAfter: Self.roll(for: item.slot, in: newSlots))
        }
    }

    @inline(__always)
    private static func discIndicesBySlot(_ discs: [DriveDisc]) -> (Int, Int, Int, Int, Int, Int) {
        var out = (-1, -1, -1, -1, -1, -1)
        for i in discs.indices {
            switch discs[i].slot {
            case .one: if out.0 < 0 { out.0 = i }
            case .two: if out.1 < 0 { out.1 = i }
            case .three: if out.2 < 0 { out.2 = i }
            case .four: if out.3 < 0 { out.3 = i }
            case .five: if out.4 < 0 { out.4 = i }
            case .six: if out.5 < 0 { out.5 = i }
            }
        }
        return out
    }

    @inline(__always)
    private static func index(for slot: DiscSlot, in indices: (Int, Int, Int, Int, Int, Int)) -> Int {
        switch slot {
        case .one: indices.0
        case .two: indices.1
        case .three: indices.2
        case .four: indices.3
        case .five: indices.4
        case .six: indices.5
        }
    }

    @inline(__always)
    private static func roll(for slot: DiscSlot, in rolls: (Double?, Double?, Double?, Double?, Double?, Double?)) -> Double? {
        switch slot {
        case .one: rolls.0
        case .two: rolls.1
        case .three: rolls.2
        case .four: rolls.3
        case .five: rolls.4
        case .six: rolls.5
        }
    }

    private static func slotRolls(_ build: AgentBuild, profile: AgentBuildProfile?,
                                  slotMask: UInt8) -> (Double?, Double?, Double?, Double?, Double?, Double?) {
        DiscGradingEngine.slotEffectiveRolls(build, profile: profile, slotMask: slotMask)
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
    @inline(__always)
    var order: Int { bitIndex }
}

extension DriveDisc {
    func isUpgrade(of earlier: DriveDisc) -> Bool {
        guard setID == earlier.setID, rarity == earlier.rarity, main.stat == earlier.main.stat, level > earlier.level
        else { return false }
        return earlier.subs.allSatisfy { line in
            // Duplicate stats cannot occur on a valid disc; scan from the end to match last-wins dictionary semantics.
            for sub in subs.reversed() where sub.amount.stat == line.amount.stat {
                return sub.amount.value >= line.amount.value
            }
            return false
        }
    }
}
