import Foundation

public struct StatCalculator: Sendable {
    public struct Progression: Hashable, Sendable {
        static let levels = 1...60
        static let promotions = 1...6
        static let coreEnhancements = 0...6

        public let level: Int
        public let promotion: Int
        public let coreEnhancement: Int

        public init?(level: Int, promotion: Int, coreEnhancement: Int) {
            guard Self.levels.contains(level), Self.promotions.contains(promotion),
                  Self.coreEnhancements.contains(coreEnhancement)
            else { return nil }
            self.level = level
            self.promotion = promotion
            self.coreEnhancement = coreEnhancement
        }
    }

    public enum MissingData: Error, Hashable, Sendable {
        case agent(AgentID)
        case engine(Int)
        case discSet(Int)
    }

    private static let totalStats: [StatKind] = [
        .hp, .atk, .impact, .sheerForce, .def, .critRate, .critDMG, .penRatio, .pen,
        .energyRegen, .anomalyProficiency, .anomalyMastery,
        .physicalDMG, .fireDMG, .iceDMG, .electricDMG, .etherDMG, .windDMG,
    ]

    private static let alwaysShownMask: UInt32 =
        StatKind.hp.bitMask | StatKind.atk.bitMask | StatKind.def.bitMask | StatKind.impact.bitMask
        | StatKind.critRate.bitMask | StatKind.critDMG.bitMask | StatKind.penRatio.bitMask | StatKind.pen.bitMask
        | StatKind.anomalyProficiency.bitMask | StatKind.anomalyMastery.bitMask

    @inline(__always)
    private static func propSlot(for propertyID: Int) -> Int? {
        let kind = propertyID % 100
        guard kind >= 1 && kind <= 3 else { return nil }
        let family = propertyID / 100
        let familyIdx: Int
        switch family {
        case 111: familyIdx = 0
        case 121: familyIdx = 1
        case 122: familyIdx = 2
        case 123: familyIdx = 3
        case 131: familyIdx = 4
        case 201: familyIdx = 5
        case 211: familyIdx = 6
        case 231: familyIdx = 7
        case 232: familyIdx = 8
        case 305: familyIdx = 9
        case 312: familyIdx = 10
        case 314: familyIdx = 11
        case 315: familyIdx = 12
        case 316: familyIdx = 13
        case 317: familyIdx = 14
        case 318: familyIdx = 15
        case 319: familyIdx = 16
        case 323: familyIdx = 17
        default: return nil
        }
        return familyIdx &* 3 &+ (kind &- 1)
    }

    private static let benBigger = AgentID(1121)
    // Ben_UniqueSkill_01…07_Desc: "He gains 40%/46%/52%/60%/66%/72%/80% of his initial DEF as ATK".
    private static let benDEFToATKPercent = [40, 46, 52, 60, 66, 72, 80]

    public let tables: EnkaTables

    public init(tables: EnkaTables) {
        self.tables = tables
    }

    public func stats(for agentID: AgentID, progression: Progression, engine: EquippedEngine?,
                      discs: [DriveDisc]) throws(MissingData) -> StatSheet {
        guard let agent = tables.agents[agentID] else { throw .agent(agentID) }
        let enginePair: (main: EnkaProperty, secondary: EnkaProperty)?
        if let engine {
            guard let pair = tables.engineStatPair(engine) else { throw .engine(engine.id) }
            enginePair = pair
        } else {
            enginePair = nil
        }

        return try withUnsafeTemporaryAllocation(of: Int.self, capacity: 54) { props throws(MissingData) in
            props.initialize(repeating: 0)
            defer { props.deinitialize() }

            @inline(__always)
            func addProp(_ id: Int, _ value: Int) {
                guard let slot = Self.propSlot(for: id) else { return }
                props[slot] = Self.saturatingAdd(props[slot], value)
            }

            let promotion = agent.promotionProps[progression.promotion - 1]
            let levelDelta = progression.level - 1
            for (id, base) in agent.baseProps {
                let baseScaled = Self.saturatingMul(base, 10_000)
                let growth = Self.saturatingMul(agent.growthProps[id, default: 0], levelDelta)
                let grown = Self.saturatingAdd(baseScaled, growth) / 10_000
                let total = Self.saturatingAdd(grown, promotion[id, default: 0])
                if let slot = Self.propSlot(for: id) {
                    props[slot] = total
                }
            }
            for (id, value) in agent.coreProps[progression.coreEnhancement] {
                addProp(id, value)
            }
            if let enginePair {
                addProp(enginePair.main.id, enginePair.main.value)
                addProp(enginePair.secondary.id, enginePair.secondary.value)
            }

            // Track up to 6 distinct set IDs inline to avoid Dictionary(grouping:) heap allocations.
            var setIDs = (0, 0, 0, 0, 0, 0)
            var setCounts = (0, 0, 0, 0, 0, 0)
            var setUnique = 0
            for disc in discs {
                addProp(disc.main.stat.discPropertyID, disc.main.stat.raw(disc.main.value))
                for sub in disc.subs {
                    addProp(sub.amount.stat.discPropertyID, sub.amount.stat.raw(sub.amount.value))
                }
                let sid = disc.setID
                if setUnique > 0 && setIDs.0 == sid { setCounts.0 &+= 1 }
                else if setUnique > 1 && setIDs.1 == sid { setCounts.1 &+= 1 }
                else if setUnique > 2 && setIDs.2 == sid { setCounts.2 &+= 1 }
                else if setUnique > 3 && setIDs.3 == sid { setCounts.3 &+= 1 }
                else if setUnique > 4 && setIDs.4 == sid { setCounts.4 &+= 1 }
                else if setUnique > 5 && setIDs.5 == sid { setCounts.5 &+= 1 }
                else {
                    switch setUnique {
                    case 0: setIDs.0 = sid; setCounts.0 = 1
                    case 1: setIDs.1 = sid; setCounts.1 = 1
                    case 2: setIDs.2 = sid; setCounts.2 = 1
                    case 3: setIDs.3 = sid; setCounts.3 = 1
                    case 4: setIDs.4 = sid; setCounts.4 = 1
                    default: setIDs.5 = sid; setCounts.5 = 1
                    }
                    setUnique &+= 1
                }
            }
            for idx in 0..<setUnique {
                let sid: Int
                let cnt: Int
                switch idx {
                case 0: sid = setIDs.0; cnt = setCounts.0
                case 1: sid = setIDs.1; cnt = setCounts.1
                case 2: sid = setIDs.2; cnt = setCounts.2
                case 3: sid = setIDs.3; cnt = setCounts.3
                case 4: sid = setIDs.4; cnt = setCounts.4
                default: sid = setIDs.5; cnt = setCounts.5
                }
                guard cnt >= 2 else { continue }
                guard let set = tables.discSets[sid] else { throw .discSet(sid) }
                for bonus in set.bonus {
                    addProp(bonus.id, bonus.value)
                }
            }

            return withUnsafeTemporaryAllocation(of: Int.self, capacity: 18) { raw in
                raw.initialize(repeating: 0)
                defer { raw.deinitialize() }
                for idx in 0..<18 {
                    let baseSlot = idx &* 3
                    raw[idx] = Self.computeTotal(
                        isHP: idx == 0,
                        base: props[baseSlot],
                        pct: props[baseSlot &+ 1],
                        flat: props[baseSlot &+ 2]
                    )
                }
                if agentID == Self.benBigger {
                    // idx 4 = .def, idx 1 = .atk
                    let bonus = Self.saturatingMul(raw[4], Self.benDEFToATKPercent[progression.coreEnhancement]) / 100
                    raw[1] = Self.saturatingAdd(raw[1], bonus)
                }
                let isRupture = agent.specialty == .rupture
                if isRupture {
                    // idx 1 = .atk, idx 0 = .hp, idx 3 = .sheerForce
                    let fromATK = Self.saturatingMul(raw[1], 3) / 10
                    let fromHP = raw[0] / 10
                    raw[3] = Self.saturatingAdd(raw[3], Self.saturatingAdd(fromATK, fromHP))
                }
                var showMask = Self.alwaysShownMask
                for stat in agent.damageStats { showMask |= stat.bitMask }
                if isRupture { showMask |= StatKind.sheerForce.bitMask }

                var sheet: StatSheet = [:]
                sheet.reserveCapacity(18)
                for idx in 0..<18 {
                    let val = raw[idx]
                    let stat = Self.totalStats[idx]
                    if val != 0 || (showMask & stat.bitMask) != 0 {
                        sheet[stat] = stat.value(fromRaw: Double(val))
                    }
                }
                return sheet
            }
        }
    }

    @inline(__always)
    private static func computeTotal(isHP: Bool, base: Int, pct: Int, flat: Int) -> Int {
        let factor = saturatingAdd(10_000, pct)
        let (scaled, overflow) = base.multipliedReportingOverflow(by: factor)
        let rounded: Int
        if !overflow {
            // In-game panels (HoYoLAB reads, Enka's own calculator) round HP up and every other stat down.
            rounded = isHP ? saturatingAdd(scaled, 9_999) / 10_000 : scaled / 10_000
        } else {
            let (q, r) = base.quotientAndRemainder(dividingBy: 10_000)
            let whole = saturatingMul(q, factor)
            let rem = saturatingMul(r, factor)
            let remDiv = isHP ? saturatingAdd(rem, 9_999) / 10_000 : rem / 10_000
            rounded = saturatingAdd(whole, remDiv)
        }
        return saturatingAdd(rounded, flat)
    }

    private static func saturatingAdd(_ lhs: Int, _ rhs: Int) -> Int {
        let (sum, overflow) = lhs.addingReportingOverflow(rhs)
        return overflow ? (rhs >= 0 ? .max : .min) : sum
    }

    private static func saturatingMul(_ lhs: Int, _ rhs: Int) -> Int {
        let (product, overflow) = lhs.multipliedReportingOverflow(by: rhs)
        return overflow ? ((lhs < 0) == (rhs < 0) ? .max : .min) : product
    }
}

private extension StatKind {
    var discPropertyID: Int {
        switch self {
        case .hp: 11101
        case .hpPercent: 11102
        case .flatHP: 11103
        case .atk: 12101
        case .atkPercent: 12102
        case .flatATK: 12103
        case .def: 13101
        case .defPercent: 13102
        case .flatDEF: 13103
        case .impact: 12201
        case .impactPercent: 12202
        case .critRate: 20103
        case .critDMG: 21103
        case .penRatio: 23103
        case .pen: 23203
        case .energyRegen: 30503
        case .energyRegenPercent: 30502
        case .anomalyProficiency: 31203
        case .anomalyMastery: 31403
        case .anomalyMasteryPercent: 31402
        case .physicalDMG: 31503
        case .fireDMG: 31603
        case .iceDMG: 31703
        case .electricDMG: 31803
        case .etherDMG: 31903
        case .sheerForce: 12303
        case .windDMG: 32303
        }
    }

    func raw(_ value: Double) -> Int {
        guard value.isFinite else { return 0 }
        let scaled = (isPercent || self == .energyRegen ? value * 100 : value).rounded()
        guard scaled.isFinite else { return 0 }
        if let exact = Int(exactly: scaled) { return exact }
        return scaled > 0 ? .max : .min
    }
}
