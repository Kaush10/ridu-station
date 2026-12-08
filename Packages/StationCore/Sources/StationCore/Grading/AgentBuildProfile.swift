import Foundation

public struct AgentBuildProfile: Hashable, Sendable {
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

    public init?(roleClass: RoleClass, substatWeights: [StatKind: Double], slotFour: MainStatRule,
                 slotFive: MainStatRule, slotSix: MainStatRule, preferredFourPiece: Set<Int> = [],
                 preferredTwoPiece: Set<Int> = [], coreStats: [StatKind] = [],
                 kitRequirements: [KitRequirement] = [], overcaps: [Overcap] = []) {
        guard substatWeights.keys.allSatisfy(DiscSlot.substatPool.contains),
              substatWeights.values.allSatisfy((0...1).contains),
              substatWeights.values.contains(where: { $0 > 0 }),
              slotFour.fits(.four), slotFive.fits(.five), slotSix.fits(.six),
              preferredFourPiece.allSatisfy({ $0 > 0 }), preferredTwoPiece.allSatisfy({ $0 > 0 }),
              Set(coreStats).count == coreStats.count
        else { return nil }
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
    }

    public func weight(of stat: StatKind) -> Double { substatWeights[stat] ?? 0 }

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

        public init?(optimal: Set<StatKind>, allowed: Set<StatKind> = []) {
            guard !optimal.isEmpty else { return nil }
            self.optimal = optimal
            self.allowed = allowed.subtracting(optimal)
        }

        public func fit(_ stat: StatKind) -> MainStatFit {
            optimal.contains(stat) ? .optimal : allowed.contains(stat) ? .allowed : .offRole
        }

        func fits(_ slot: DiscSlot) -> Bool {
            optimal.union(allowed).isSubset(of: slot.allowedMainStats)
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
    }

    public struct Overcap: Hashable, Sendable {
        public let stat: StatKind
        public let limit: Double

        public init?(_ stat: StatKind, limit: Double) {
            guard DiscRollSteps.sRank[stat] != nil, limit > 0 else { return nil }
            self.init(checked: stat, limit: limit)
        }

        private init(checked stat: StatKind, limit: Double) {
            self.stat = stat
            self.limit = limit
        }

        public static let critRate = Overcap(checked: .critRate, limit: 100)
    }
}
