import Foundation

public enum DiscRollSteps {
    public static let tolerance = 0.05

    @inline(__always)
    static func sRankStep(_ stat: StatKind) -> Double? {
        switch stat {
        case .critRate: 2.4
        case .critDMG: 4.8
        case .atkPercent: 3
        case .hpPercent: 3
        case .defPercent: 4.8
        case .anomalyProficiency: 9
        case .pen: 9
        case .flatATK: 19
        case .flatHP: 112
        case .flatDEF: 15
        default: nil
        }
    }

    public static func step(_ stat: StatKind, rarity: Rarity) -> Double? {
        guard rarity != .unknown, let top = sRankStep(stat) else { return nil }
        if rarity == .s { return top }
        let scaled = top * fraction(of: rarity)
        return stat.isPercent ? (scaled * 100).rounded() / 100 : scaled.rounded()
    }

    @inline(__always)
    static func sRankEquivalent(_ stat: StatKind, rarity: Rarity) -> Double {
        if rarity == .s { return sRankStep(stat) != nil ? 1.0 : 0.0 }
        guard let step = step(stat, rarity: rarity), let top = sRankStep(stat) else { return 0 }
        return step / top
    }

    public static func maximumLevel(of rarity: Rarity) -> Int {
        switch rarity {
        case .s: 15
        case .a: 12
        case .b: 9
        case .unknown: 0
        }
    }

    static func isValidEnkaExact(_ disc: DriveDisc) -> Bool {
        guard let rarity = disc.rarity, rarity != .unknown else { return false }
        guard disc.level <= maximumLevel(of: rarity) else { return false }
        let subs = disc.subs
        guard !subs.isEmpty else { return false }
        let upgrades = disc.level / 3
        let base = startingLines(of: rarity)
        let maxPerLine = 1 + max(0, upgrades + base - 3)
        let maxRolls = Double(maxPerLine)
        var exactTotal = 0
        if rarity == .s {
            for sub in subs {
                let value = sub.amount.value
                guard value.isFinite, value > 0, case .exact(let count) = sub.rolls else { return false }
                let stat = sub.amount.stat
                if let top = sRankStep(stat) {
                    if value > top * maxRolls + top * tolerance { return false }
                    let steps = value / top
                    let rounded = steps.rounded()
                    guard abs(steps - rounded) < tolerance, rounded == Double(count) else { return false }
                }
                guard count >= 1 && count <= maxPerLine else { return false }
                exactTotal &+= count
            }
        } else {
            let frac = fraction(of: rarity)
            for sub in subs {
                let value = sub.amount.value
                guard value.isFinite, value > 0, case .exact(let count) = sub.rolls else { return false }
                let stat = sub.amount.stat
                if let step = step(stat, rarity: rarity), let top = sRankStep(stat) {
                    let total = top * frac * maxRolls
                    let ceiling = max(step * maxRolls, stat.isPercent ? total : total.rounded())
                    if value > ceiling + step * tolerance { return false }
                }
                guard count >= 1 && count <= maxPerLine else { return false }
                exactTotal &+= count
            }
        }
        let starting = exactTotal &- upgrades
        return starting >= base && starting <= base + 1 && subs.count == min(4, exactTotal)
    }

    @inline(__always)
    private static func makeExactCounts(_ subs: [DiscSubstat], allUnique: Bool) -> [StatKind: Int] {
        if allUnique {
            switch subs.count {
            case 4:
                if case .exact(let c0) = subs[0].rolls, case .exact(let c1) = subs[1].rolls,
                   case .exact(let c2) = subs[2].rolls, case .exact(let c3) = subs[3].rolls {
                    return [subs[0].amount.stat: c0, subs[1].amount.stat: c1,
                            subs[2].amount.stat: c2, subs[3].amount.stat: c3]
                }
            case 3:
                if case .exact(let c0) = subs[0].rolls, case .exact(let c1) = subs[1].rolls,
                   case .exact(let c2) = subs[2].rolls {
                    return [subs[0].amount.stat: c0, subs[1].amount.stat: c1, subs[2].amount.stat: c2]
                }
            case 2:
                if case .exact(let c0) = subs[0].rolls, case .exact(let c1) = subs[1].rolls {
                    return [subs[0].amount.stat: c0, subs[1].amount.stat: c1]
                }
            case 1:
                if case .exact(let c0) = subs[0].rolls {
                    return [subs[0].amount.stat: c0]
                }
            default:
                break
            }
        }
        var counts = Dictionary<StatKind, Int>(minimumCapacity: subs.count)
        for sub in subs {
            if case .exact(let count) = sub.rolls {
                counts[sub.amount.stat] = count
            }
        }
        return counts
    }

    public static func reading(for disc: DriveDisc, from source: BuildSource) -> Reading {
        guard let rarity = disc.rarity, rarity != .unknown else { return .ungraded(.unknownRarity) }
        guard disc.level <= maximumLevel(of: rarity) else { return .ungraded(.levelAboveRarityMaximum) }
        let subs = disc.subs
        var allExact = !subs.isEmpty
        let upgrades = disc.level / 3
        let base = startingLines(of: rarity)
        // Even the better starting roll must unlock all four lines before upgrading one.
        let maxPerLine = 1 + max(0, upgrades + base - 3)
        let maxRolls = Double(maxPerLine)
        var exactTotal = 0
        var exactValid = allExact
        var seenMask: UInt32 = 0
        var allUnique = true
        let isSRank = rarity == .s
        let isEnka = source == .enka
        let frac = isSRank ? 1.0 : fraction(of: rarity)
        for sub in subs {
            let value = sub.amount.value
            if !value.isFinite || value <= 0 {
                return .ungraded(.offStep(sub.amount.stat))
            }
            let stat = sub.amount.stat
            let bit = stat.bitMask
            if (seenMask & bit) != 0 { allUnique = false }
            seenMask |= bit
            if case .exact(let count) = sub.rolls {
                // Lower ranks may display a rounded total instead of a sum of rounded steps.
                if isSRank {
                    if let top = sRankStep(stat) {
                        if value > top * maxRolls + top * tolerance { return .ungraded(.impossibleRollTotal) }
                        if isEnka {
                            let steps = value / top
                            let rounded = steps.rounded()
                            guard abs(steps - rounded) < tolerance else { return .ungraded(.offStep(stat)) }
                            guard rounded == Double(count) else { return .ungraded(.impossibleRollTotal) }
                        }
                    }
                } else if let step = step(stat, rarity: rarity), let top = sRankStep(stat) {
                    let total = top * frac * maxRolls
                    let ceiling = max(step * maxRolls, stat.isPercent ? total : total.rounded())
                    if value > ceiling + step * tolerance { return .ungraded(.impossibleRollTotal) }
                }
                guard count >= 1 && count <= maxPerLine else {
                    exactValid = false
                    continue
                }
                exactTotal &+= count
            } else {
                allExact = false
                exactValid = false
            }
        }
        if exactValid {
            let starting = exactTotal &- upgrades
            exactValid = starting >= base && starting <= base + 1 && subs.count == min(4, exactTotal)
        }
        if isEnka, allExact {
            guard exactValid else { return .ungraded(.impossibleRollTotal) }
            return .exact(makeExactCounts(subs, allUnique: allUnique))
        }
        let reading = inferred(disc, rarity: rarity)
        if case .ungraded = reading, source == .hoyolab, !isSRank, allExact, exactValid {
            return .inferred(makeExactCounts(subs, allUnique: allUnique))
        }
        return reading
    }

    private static func inferred(_ disc: DriveDisc, rarity: Rarity) -> Reading {
        let upgrades = disc.level / 3
        let fewestStartingLines = startingLines(of: rarity)
        let subs = disc.subs
        guard subs.count >= min(4, fewestStartingLines + upgrades) else { return .ungraded(.missingSubstats) }
        var counts = Dictionary<StatKind, Int>(minimumCapacity: subs.count)
        let maxPerLine = Double(upgrades + 1)
        let isSRank = rarity == .s
        for sub in subs {
            let stat = sub.amount.stat
            guard let step = isSRank ? sRankStep(stat) : step(stat, rarity: rarity) else {
                return .ungraded(.offStep(stat))
            }
            let steps = sub.amount.value / step
            let whole = steps.rounded()
            guard whole >= 1, abs(steps - whole) < tolerance else { return .ungraded(.offStep(stat)) }
            guard whole <= maxPerLine else { return .ungraded(.impossibleRollTotal) }
            counts[stat] = Int(whole)
        }
        guard legalCounts(counts, level: disc.level, rarity: rarity) else { return .ungraded(.impossibleRollTotal) }
        return .inferred(counts)
    }

    private static func legalCounts(_ counts: [StatKind: Int], level: Int, rarity: Rarity) -> Bool {
        let upgrades = level / 3
        let maxPerLine = upgrades + 1
        var total = 0
        for value in counts.values {
            guard value >= 1 && value <= maxPerLine else { return false }
            total &+= value
        }
        let starting = total - upgrades
        let base = startingLines(of: rarity)
        return (base...(base + 1)).contains(starting) && counts.count == min(4, total)
    }

    private static func fraction(of rarity: Rarity) -> Double {
        switch rarity {
        case .s: 1
        case .a: 2.0 / 3
        case .b: 1.0 / 3
        case .unknown: 0
        }
    }

    private static func startingLines(of rarity: Rarity) -> Int {
        switch rarity {
        case .s: 3
        case .a: 2
        case .b: 1
        case .unknown: 0
        }
    }
}

extension DiscRollSteps {
    public enum UngradedReason: Hashable, Sendable {
        case unknownRarity
        case levelAboveRarityMaximum
        case missingSubstats
        case offStep(StatKind)
        case impossibleRollTotal
    }

    public enum Reading: Hashable, Sendable {
        case exact([StatKind: Int])
        case inferred([StatKind: Int])
        case ungraded(UngradedReason)

        public var precision: RollPrecision {
            switch self {
            case .exact: .exactEnka
            case .inferred: .inferredFixedStep
            case .ungraded: .ungradedHoYoLABOnly
            }
        }

        public var rolls: [StatKind: Int] {
            switch self {
            case .exact(let counts), .inferred(let counts): counts
            case .ungraded: [:]
            }
        }
    }
}
