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

    private struct Total {
        let stat: StatKind
        let family: Int
    }

    private static let totals: [Total] = [
        Total(stat: .hp, family: 111), Total(stat: .atk, family: 121), Total(stat: .impact, family: 122),
        Total(stat: .sheerForce, family: 123), Total(stat: .def, family: 131), Total(stat: .critRate, family: 201),
        Total(stat: .critDMG, family: 211), Total(stat: .penRatio, family: 231), Total(stat: .pen, family: 232),
        Total(stat: .energyRegen, family: 305), Total(stat: .anomalyProficiency, family: 312),
        Total(stat: .anomalyMastery, family: 314), Total(stat: .physicalDMG, family: 315),
        Total(stat: .fireDMG, family: 316), Total(stat: .iceDMG, family: 317), Total(stat: .electricDMG, family: 318),
        Total(stat: .etherDMG, family: 319), Total(stat: .windDMG, family: 323),
    ]

    private static let alwaysShown: Set<StatKind> = [
        .hp, .atk, .def, .impact, .critRate, .critDMG, .penRatio, .pen, .anomalyProficiency, .anomalyMastery,
    ]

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
        var props = Self.agentProps(agent, progression)
        if let engine {
            guard let engineStats = tables.engineStats(engine) else { throw .engine(engine.id) }
            for stat in engineStats {
                props[stat.id] = Self.saturatingAdd(props[stat.id, default: 0], stat.value)
            }
        }
        // Track up to 6 distinct set IDs inline to avoid Dictionary(grouping:) heap allocations.
        var setIDs = (0, 0, 0, 0, 0, 0)
        var setCounts = (0, 0, 0, 0, 0, 0)
        var setUnique = 0
        for disc in discs {
            let mainID = disc.main.stat.discPropertyID
            props[mainID] = Self.saturatingAdd(props[mainID, default: 0], disc.main.stat.raw(disc.main.value))
            for sub in disc.subs {
                let id = sub.amount.stat.discPropertyID
                props[id] = Self.saturatingAdd(props[id, default: 0], sub.amount.stat.raw(sub.amount.value))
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
                props[bonus.id] = Self.saturatingAdd(props[bonus.id, default: 0], bonus.value)
            }
        }

        var raw: [StatKind: Int] = [:]
        raw.reserveCapacity(Self.totals.count)
        for t in Self.totals {
            raw[t.stat] = Self.total(t, props)
        }
        if agentID == Self.benBigger {
            let bonus = Self.saturatingMul(raw[.def, default: 0], Self.benDEFToATKPercent[progression.coreEnhancement]) / 100
            raw[.atk] = Self.saturatingAdd(raw[.atk, default: 0], bonus)
        }
        let isRupture = agent.specialty == .rupture
        if isRupture {
            let fromATK = Self.saturatingMul(raw[.atk, default: 0], 3) / 10
            let fromHP = raw[.hp, default: 0] / 10
            raw[.sheerForce] = Self.saturatingAdd(raw[.sheerForce, default: 0], Self.saturatingAdd(fromATK, fromHP))
        }
        var sheet: StatSheet = [:]
        sheet.reserveCapacity(raw.count)
        for (stat, val) in raw {
            if val != 0 || Self.alwaysShown.contains(stat) || agent.damageStats.contains(stat)
                || (isRupture && stat == .sheerForce) {
                sheet[stat] = stat.value(fromRaw: Double(val))
            }
        }
        return sheet
    }

    private static func agentProps(_ agent: EnkaTables.Agent, _ progression: Progression) -> [Int: Int] {
        let promotion = agent.promotionProps[progression.promotion - 1]
        var props: [Int: Int] = [:]
        props.reserveCapacity(agent.baseProps.count + 16)
        for (id, base) in agent.baseProps {
            let baseScaled = saturatingMul(base, 10_000)
            let growth = saturatingMul(agent.growthProps[id, default: 0], progression.level - 1)
            let grown = saturatingAdd(baseScaled, growth) / 10_000
            props[id] = saturatingAdd(grown, promotion[id, default: 0])
        }
        for (id, value) in agent.coreProps[progression.coreEnhancement] {
            props[id] = saturatingAdd(props[id, default: 0], value)
        }
        return props
    }

    private static func total(_ total: Total, _ props: [Int: Int]) -> Int {
        let base = props[total.family * 100 + 1, default: 0]
        let factor = saturatingAdd(10_000, props[total.family * 100 + 2, default: 0])
        let (scaled, overflow) = base.multipliedReportingOverflow(by: factor)
        let rounded: Int
        if !overflow {
            // In-game panels (HoYoLAB reads, Enka's own calculator) round HP up and every other stat down.
            rounded = total.stat == .hp ? saturatingAdd(scaled, 9_999) / 10_000 : scaled / 10_000
        } else {
            let (q, r) = base.quotientAndRemainder(dividingBy: 10_000)
            let whole = saturatingMul(q, factor)
            let rem = saturatingMul(r, factor)
            let remDiv = total.stat == .hp ? saturatingAdd(rem, 9_999) / 10_000 : rem / 10_000
            rounded = saturatingAdd(whole, remDiv)
        }
        return saturatingAdd(rounded, props[total.family * 100 + 3, default: 0])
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
