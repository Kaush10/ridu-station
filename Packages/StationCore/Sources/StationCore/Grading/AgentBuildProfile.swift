import Foundation

public struct AgentBuildProfile: Hashable, Sendable {
    private struct SubstatWeightTable: Sendable {
        let flatHP: Double
        let hpPercent: Double
        let flatATK: Double
        let atkPercent: Double
        let flatDEF: Double
        let defPercent: Double
        let critRate: Double
        let critDMG: Double
        let pen: Double
        let anomalyProficiency: Double

        init(_ weights: [StatKind: Double]) {
            flatHP = weights[.flatHP] ?? 0
            hpPercent = weights[.hpPercent] ?? 0
            flatATK = weights[.flatATK] ?? 0
            atkPercent = weights[.atkPercent] ?? 0
            flatDEF = weights[.flatDEF] ?? 0
            defPercent = weights[.defPercent] ?? 0
            critRate = weights[.critRate] ?? 0
            critDMG = weights[.critDMG] ?? 0
            pen = weights[.pen] ?? 0
            anomalyProficiency = weights[.anomalyProficiency] ?? 0
        }

        @inline(__always)
        func weight(of stat: StatKind) -> Double {
            switch stat {
            case .flatHP: flatHP
            case .hpPercent: hpPercent
            case .flatATK: flatATK
            case .atkPercent: atkPercent
            case .flatDEF: flatDEF
            case .defPercent: defPercent
            case .critRate: critRate
            case .critDMG: critDMG
            case .pen: pen
            case .anomalyProficiency: anomalyProficiency
            default: 0
            }
        }
    }

    public let roleClass: RoleClass
    public let substatWeights: [StatKind: Double]
    public let slotFour: MainStatRule
    public let slotFive: MainStatRule
    public let slotSix: MainStatRule
    public internal(set) var preferredFourPiece: Set<Int>
    public internal(set) var preferredTwoPiece: Set<Int>
    public let coreStats: [StatKind]
    public let kitRequirements: [KitRequirement]
    public let overcaps: [Overcap]

    private let weightTable: SubstatWeightTable
    let slotCeilingTable: GradingCalibration.SlotCeilingTable
    let idealTwoPieceWeight: Double
    let optimalMainMask: UInt32
    let allowedMainMask: UInt32
    let coreOrKitMainMask: UInt32

    public init?(roleClass: RoleClass, substatWeights: [StatKind: Double], slotFour: MainStatRule,
                 slotFive: MainStatRule, slotSix: MainStatRule, preferredFourPiece: Set<Int> = [],
                 preferredTwoPiece: Set<Int> = [], coreStats: [StatKind] = [],
                 kitRequirements: [KitRequirement] = [], overcaps: [Overcap] = []) {
        var hasPositiveWeight = false
        for (stat, w) in substatWeights {
            guard DiscSlot.isSubstat(stat), (0...1).contains(w) else { return nil }
            if w > 0 { hasPositiveWeight = true }
        }
        guard hasPositiveWeight,
              slotFour.fits(.four), slotFive.fits(.five), slotSix.fits(.six),
              preferredFourPiece.allSatisfy({ $0 > 0 }), preferredTwoPiece.allSatisfy({ $0 > 0 })
        else { return nil }
        var seenCoreMask: UInt32 = 0
        for stat in coreStats {
            let bit = stat.bitMask
            guard (seenCoreMask & bit) == 0 else { return nil }
            seenCoreMask |= bit
        }
        self.roleClass = roleClass
        self.substatWeights = substatWeights
        self.slotFour = slotFour
        self.slotFive = slotFive
        self.slotSix = slotSix
        self.preferredFourPiece = preferredFourPiece
        self.preferredTwoPiece = preferredTwoPiece
        self.coreStats = coreStats
        self.kitRequirements = kitRequirements
        self.overcaps = overcaps

        self.weightTable = SubstatWeightTable(substatWeights)
        self.slotCeilingTable = GradingCalibration.SlotCeilingTable(substatWeights: substatWeights)
        let optMask = slotFour.optimalMask | slotFive.optimalMask | slotSix.optimalMask
        let allowMask = slotFour.allowedMask | slotFive.allowedMask | slotSix.allowedMask
        var ckMask: UInt32 = 0
        for stat in coreStats {
            if let eq = GradingCalibration.sheetStatToMainTwoPiece(stat) { ckMask |= eq.bitMask }
        }
        for req in kitRequirements {
            if let eq = GradingCalibration.sheetStatToMainTwoPiece(req.stat) { ckMask |= eq.bitMask }
        }
        self.optimalMainMask = optMask
        self.allowedMainMask = allowMask
        self.coreOrKitMainMask = ckMask
        self.idealTwoPieceWeight = GradingCalibration.computeIdealTwoPieceWeight(
            substatWeights: substatWeights, optimalMainMask: optMask, coreOrKitMainMask: ckMask)
    }

    public static func == (lhs: AgentBuildProfile, rhs: AgentBuildProfile) -> Bool {
        lhs.roleClass == rhs.roleClass
            && lhs.substatWeights == rhs.substatWeights
            && lhs.slotFour == rhs.slotFour
            && lhs.slotFive == rhs.slotFive
            && lhs.slotSix == rhs.slotSix
            && lhs.preferredFourPiece == rhs.preferredFourPiece
            && lhs.preferredTwoPiece == rhs.preferredTwoPiece
            && lhs.coreStats == rhs.coreStats
            && lhs.kitRequirements == rhs.kitRequirements
            && lhs.overcaps == rhs.overcaps
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(roleClass)
        hasher.combine(substatWeights)
        hasher.combine(slotFour)
        hasher.combine(slotFive)
        hasher.combine(slotSix)
        hasher.combine(preferredFourPiece)
        hasher.combine(preferredTwoPiece)
        hasher.combine(coreStats)
        hasher.combine(kitRequirements)
        hasher.combine(overcaps)
    }

    @inline(__always)
    public func weight(of stat: StatKind) -> Double { weightTable.weight(of: stat) }

    @inline(__always)
    public func mainStatRule(for slot: DiscSlot) -> MainStatRule? {
        switch slot {
        case .four: slotFour
        case .five: slotFive
        case .six: slotSix
        case .one, .two, .three: nil
        }
    }
}

extension AgentBuildProfile {
    public enum MainStatFit: String, Codable, Sendable {
        case optimal
        case allowed
        case offRole
    }

    public struct MainStatRule: Hashable, Codable, Sendable {
        public let optimal: Set<StatKind>
        public let allowed: Set<StatKind>
        let optimalMask: UInt32
        let allowedMask: UInt32

        public init?(optimal: Set<StatKind>, allowed: Set<StatKind> = []) {
            guard !optimal.isEmpty else { return nil }
            let cleanAllowed = allowed.subtracting(optimal)
            self.optimal = optimal
            self.allowed = cleanAllowed
            var optM: UInt32 = 0
            for s in optimal { optM |= s.bitMask }
            var allowM: UInt32 = 0
            for s in cleanAllowed { allowM |= s.bitMask }
            self.optimalMask = optM
            self.allowedMask = allowM
        }

        public static func == (lhs: MainStatRule, rhs: MainStatRule) -> Bool {
            lhs.optimalMask == rhs.optimalMask && lhs.allowedMask == rhs.allowedMask
        }

        public func hash(into hasher: inout Hasher) {
            hasher.combine(optimalMask)
            hasher.combine(allowedMask)
        }

        @inline(__always)
        public func fit(_ stat: StatKind) -> MainStatFit {
            let bit = stat.bitMask
            if (optimalMask & bit) != 0 { return .optimal }
            if (allowedMask & bit) != 0 { return .allowed }
            return .offRole
        }

        func fits(_ slot: DiscSlot) -> Bool {
            let combined = optimalMask | allowedMask
            return (combined & ~slot.allowedMainStatMask) == 0
        }

        private enum CodingKeys: String, CodingKey { case optimal, allowed }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            guard let rule = MainStatRule(optimal: try c.decode(Set<StatKind>.self, forKey: .optimal),
                                          allowed: try c.decodeIfPresent(Set<StatKind>.self, forKey: .allowed) ?? [])
            else {
                throw DecodingError.dataCorruptedError(forKey: .optimal, in: c, debugDescription: "Missing optimal main stats")
            }
            self = rule
        }

        public func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(optimal, forKey: .optimal)
            try c.encode(allowed, forKey: .allowed)
        }
    }

    public struct Overcap: Hashable, Sendable {
        public let stat: StatKind
        public let limit: Double

        public init?(_ stat: StatKind, limit: Double) {
            guard DiscRollSteps.sRankStep(stat) != nil, limit > 0 else { return nil }
            self.init(checked: stat, limit: limit)
        }

        private init(checked stat: StatKind, limit: Double) {
            self.stat = stat
            self.limit = limit
        }

        public static let critRate = Overcap(checked: .critRate, limit: 100)
    }
}
