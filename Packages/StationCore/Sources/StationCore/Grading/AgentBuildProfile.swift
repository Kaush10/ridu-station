import Foundation

public struct AgentBuildProfile: Hashable, Sendable {
    public let roleClass: RoleClass
    public let substatWeights: [StatKind: Double]
    public let slotFour: MainStatRule
    public let slotFive: MainStatRule
    public let slotSix: MainStatRule
    public internal(set) var preferredFourPiece: Set<Int>
    public internal(set) var preferredTwoPiece: Set<Int>
    public let breakpoints: [Breakpoint]
    public let overcaps: [Overcap]

    public init?(roleClass: RoleClass, substatWeights: [StatKind: Double], slotFour: MainStatRule,
                 slotFive: MainStatRule, slotSix: MainStatRule, preferredFourPiece: Set<Int> = [],
                 preferredTwoPiece: Set<Int> = [], breakpoints: [Breakpoint] = [], overcaps: [Overcap] = []) {
        guard substatWeights.keys.allSatisfy(DiscSlot.substatPool.contains),
              substatWeights.values.allSatisfy((0...1).contains),
              substatWeights.values.contains(where: { $0 > 0 }),
              slotFour.fits(.four), slotFive.fits(.five), slotSix.fits(.six)
        else { return nil }
        self.roleClass = roleClass
        self.substatWeights = substatWeights
        self.slotFour = slotFour
        self.slotFive = slotFive
        self.slotSix = slotSix
        self.preferredFourPiece = preferredFourPiece
        self.preferredTwoPiece = preferredTwoPiece
        self.breakpoints = breakpoints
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

    public struct MainStatRule: Hashable, Sendable {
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
    }

    public struct Breakpoint: Hashable, Sendable {
        public enum Stat: String, Hashable, Codable, Sendable {
            case atk, hp, def

            public var total: StatKind {
                switch self {
                case .atk: .atk
                case .hp: .hp
                case .def: .def
                }
            }

            public var percentSubstat: StatKind {
                switch self {
                case .atk: .atkPercent
                case .hp: .hpPercent
                case .def: .defPercent
                }
            }

            public var flatSubstat: StatKind {
                switch self {
                case .atk: .flatATK
                case .hp: .flatHP
                case .def: .flatDEF
                }
            }

            public var label: String { rawValue.uppercased() }
        }

        public let stat: Stat
        public let cap: Double
        public let aboveCapCredit: Double

        public init?(_ stat: Stat, cap: Double, aboveCapCredit: Double = 0.25) {
            guard cap > 0, (0..<1).contains(aboveCapCredit) else { return nil }
            self.stat = stat
            self.cap = cap
            self.aboveCapCredit = aboveCapCredit
        }

        public var badge: String { "\(stat.label) cap reached" }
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
