import Foundation

public enum DiscRollSteps {
    public static let tolerance = 0.05

    // S-rank fixed substat roll steps, zero variance (game substat table, as Enka reports PropertyValue).
    static let sRank: [StatKind: Double] = [
        .critRate: 2.4, .critDMG: 4.8, .atkPercent: 3, .hpPercent: 3, .defPercent: 4.8,
        .anomalyProficiency: 9, .pen: 9, .flatATK: 19, .flatHP: 112, .flatDEF: 15,
    ]

    public static func step(_ stat: StatKind, rarity: Rarity) -> Double? {
        guard rarity != .unknown, let top = sRank[stat] else { return nil }
        let scaled = top * fraction(of: rarity)
        return stat.isPercent ? (scaled * 100).rounded() / 100 : scaled.rounded()
    }

    static func sRankEquivalent(_ stat: StatKind, rarity: Rarity) -> Double {
        guard let step = step(stat, rarity: rarity), let top = sRank[stat] else { return 0 }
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

    public static func reading(for disc: DriveDisc, from source: BuildSource) -> Reading {
        guard let rarity = disc.rarity, rarity != .unknown else { return .ungraded(.unknownRarity) }
        guard disc.level <= maximumLevel(of: rarity) else { return .ungraded(.levelAboveRarityMaximum) }
        if let invalid = disc.subs.first(where: { !$0.amount.value.isFinite || $0.amount.value <= 0 }) {
            return .ungraded(.offStep(invalid.amount.stat))
        }
        let exact = disc.subs.compactMap { sub -> (StatKind, Int)? in
            guard case .exact(let count) = sub.rolls else { return nil }
            return (sub.amount.stat, count)
        }
        if source == .enka, !disc.subs.isEmpty, exact.count == disc.subs.count {
            let counts = Dictionary(exact, uniquingKeysWith: { _, latest in latest })
            guard legalCounts(counts, level: disc.level, rarity: rarity) else { return .ungraded(.impossibleRollTotal) }
            return .exact(counts)
        }
        let reading = inferred(disc, rarity: rarity)
        if case .ungraded = reading, source == .hoyolab, !disc.subs.isEmpty, exact.count == disc.subs.count {
            let counts = Dictionary(exact, uniquingKeysWith: { _, latest in latest })
            if legalCounts(counts, level: disc.level, rarity: rarity) {
                return .inferred(counts)
            }
        }
        return reading
    }

    private static func inferred(_ disc: DriveDisc, rarity: Rarity) -> Reading {
        let upgrades = disc.level / 3
        let fewestStartingLines = startingLines(of: rarity)
        guard disc.subs.count >= min(4, fewestStartingLines + upgrades) else { return .ungraded(.missingSubstats) }
        var counts: [StatKind: Int] = [:]
        for sub in disc.subs {
            guard let step = step(sub.amount.stat, rarity: rarity) else { return .ungraded(.offStep(sub.amount.stat)) }
            let steps = sub.amount.value / step
            let whole = steps.rounded()
            guard whole >= 1, abs(steps - whole) < tolerance else { return .ungraded(.offStep(sub.amount.stat)) }
            guard whole <= Double(upgrades + 1) else { return .ungraded(.impossibleRollTotal) }
            counts[sub.amount.stat] = Int(whole)
        }
        guard legalCounts(counts, level: disc.level, rarity: rarity) else { return .ungraded(.impossibleRollTotal) }
        return .inferred(counts)
    }

    private static func legalCounts(_ counts: [StatKind: Int], level: Int, rarity: Rarity) -> Bool {
        let upgrades = level / 3
        guard counts.values.allSatisfy((1...(upgrades + 1)).contains) else { return false }
        let total = counts.values.reduce(0, +)
        let starting = total - upgrades
        return (startingLines(of: rarity)...startingLines(of: rarity) + 1).contains(starting)
            && counts.count == min(4, total)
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
