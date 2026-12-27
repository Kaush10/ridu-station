import Foundation

public enum DiscSlot: Int, Codable, CaseIterable, Comparable, CodingKeyRepresentable, Sendable {
    case one = 1, two, three, four, five, six

    public static func < (lhs: DiscSlot, rhs: DiscSlot) -> Bool { lhs.rawValue < rhs.rawValue }

    private static let slotOneMains: Set<StatKind> = [.flatHP]
    private static let slotTwoMains: Set<StatKind> = [.flatATK]
    private static let slotThreeMains: Set<StatKind> = [.flatDEF]
    private static let slotFourMains: Set<StatKind> = [.hpPercent, .atkPercent, .defPercent, .critRate, .critDMG, .anomalyProficiency]
    private static let slotFiveMains: Set<StatKind> = [
        .hpPercent, .atkPercent, .defPercent, .penRatio,
        .physicalDMG, .fireDMG, .iceDMG, .electricDMG, .etherDMG, .windDMG,
    ]
    private static let slotSixMains: Set<StatKind> = [
        .hpPercent, .atkPercent, .defPercent, .anomalyMasteryPercent, .impactPercent, .energyRegenPercent,
    ]

    public var allowedMainStats: Set<StatKind> {
        switch self {
        case .one: Self.slotOneMains
        case .two: Self.slotTwoMains
        case .three: Self.slotThreeMains
        case .four: Self.slotFourMains
        case .five: Self.slotFiveMains
        case .six: Self.slotSixMains
        }
    }

    @inline(__always)
    var allowedMainStatMask: UInt32 {
        switch self {
        case .one: StatKind.flatHP.bitMask
        case .two: StatKind.flatATK.bitMask
        case .three: StatKind.flatDEF.bitMask
        case .four:
            StatKind.hpPercent.bitMask | StatKind.atkPercent.bitMask | StatKind.defPercent.bitMask
                | StatKind.critRate.bitMask | StatKind.critDMG.bitMask | StatKind.anomalyProficiency.bitMask
        case .five:
            StatKind.hpPercent.bitMask | StatKind.atkPercent.bitMask | StatKind.defPercent.bitMask
                | StatKind.penRatio.bitMask | StatKind.physicalDMG.bitMask | StatKind.fireDMG.bitMask
                | StatKind.iceDMG.bitMask | StatKind.electricDMG.bitMask | StatKind.etherDMG.bitMask
                | StatKind.windDMG.bitMask
        case .six:
            StatKind.hpPercent.bitMask | StatKind.atkPercent.bitMask | StatKind.defPercent.bitMask
                | StatKind.anomalyMasteryPercent.bitMask | StatKind.impactPercent.bitMask
                | StatKind.energyRegenPercent.bitMask
        }
    }

    @inline(__always)
    func allowsMainStat(_ stat: StatKind) -> Bool {
        (allowedMainStatMask & stat.bitMask) != 0
    }

    public static let substatPool: Set<StatKind> = [
        .flatHP, .hpPercent, .flatATK, .atkPercent, .flatDEF, .defPercent, .critRate, .critDMG, .pen,
        .anomalyProficiency,
    ]

    static let substatPoolMask: UInt32 =
        StatKind.flatHP.bitMask | StatKind.hpPercent.bitMask | StatKind.flatATK.bitMask | StatKind.atkPercent.bitMask
        | StatKind.flatDEF.bitMask | StatKind.defPercent.bitMask | StatKind.critRate.bitMask
        | StatKind.critDMG.bitMask | StatKind.pen.bitMask | StatKind.anomalyProficiency.bitMask

    @inline(__always)
    static func isSubstat(_ stat: StatKind) -> Bool {
        (substatPoolMask & stat.bitMask) != 0
    }
}

public enum SubstatRolls: Hashable, Codable, Sendable {
    case exact(Int)
    case unknown

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        self = container.decodeNil() ? .unknown : .exact(try container.decode(Int.self))
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .exact(let count): try container.encode(count)
        case .unknown: try container.encodeNil()
        }
    }
}

public struct DiscSubstat: Hashable, Codable, Sendable {
    public let amount: StatAmount
    public let rolls: SubstatRolls

    public init(_ amount: StatAmount, rolls: SubstatRolls) {
        self.amount = amount
        self.rolls = rolls
    }
}

public struct DriveDisc: Hashable, Sendable {
    public let slot: DiscSlot
    public let setID: Int
    public let rarity: Rarity?
    public let level: Int
    public let main: StatAmount
    public let subs: [DiscSubstat]

    public init?(slot: DiscSlot, setID: Int, rarity: Rarity?, level: Int, main: StatAmount, subs: [DiscSubstat]) {
        guard (0...15).contains(level),
              slot.allowsMainStat(main.stat),
              subs.count <= 4
        else { return nil }
        let mainBit = main.stat.bitMask
        var seenMask: UInt32 = 0
        for sub in subs {
            let bit = sub.amount.stat.bitMask
            guard (DiscSlot.substatPoolMask & bit) != 0,
                  bit != mainBit,
                  (seenMask & bit) == 0
            else { return nil }
            seenMask |= bit
        }
        self.slot = slot
        self.setID = setID
        self.rarity = rarity
        self.level = level
        self.main = main
        self.subs = subs
    }
}

extension DriveDisc: Codable {
    private enum CodingKeys: String, CodingKey { case slot, setID, rarity, level, main, subs }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let disc = DriveDisc(slot: try c.decode(DiscSlot.self, forKey: .slot),
                                   setID: try c.decode(Int.self, forKey: .setID),
                                   rarity: try c.decodeIfPresent(Rarity.self, forKey: .rarity),
                                   level: try c.decode(Int.self, forKey: .level),
                                   main: try c.decode(StatAmount.self, forKey: .main),
                                   subs: try c.decode([DiscSubstat].self, forKey: .subs))
        else { throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Illegal disc")) }
        self = disc
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(slot, forKey: .slot)
        try c.encode(setID, forKey: .setID)
        try c.encodeIfPresent(rarity, forKey: .rarity)
        try c.encode(level, forKey: .level)
        try c.encode(main, forKey: .main)
        try c.encode(subs, forKey: .subs)
    }
}

public struct EquippedEngine: Hashable, Codable, Sendable {
    public let id: Int
    public let rarity: Rarity?
    public let level: Int
    public let modification: Int
    public let refinement: Int

    public init(id: Int, rarity: Rarity?, level: Int, modification: Int, refinement: Int) {
        self.id = id
        self.rarity = rarity
        self.level = level
        self.modification = modification
        self.refinement = refinement
    }
}

public enum SkillKind: String, Codable, CaseIterable, CodingKeyRepresentable, Sendable {
    case basic, dodge, assist, special, chain, core

    static let alphabeticalOrder: [SkillKind] = [.assist, .basic, .chain, .core, .dodge, .special]

    @inline(__always)
    private var hashTag: Int {
        switch self {
        case .basic: 0
        case .dodge: 1
        case .assist: 2
        case .special: 3
        case .chain: 4
        case .core: 5
        }
    }

    @inline(__always)
    var rawValueStaticUTF8: StaticString {
        switch self {
        case .basic: "basic"
        case .dodge: "dodge"
        case .assist: "assist"
        case .special: "special"
        case .chain: "chain"
        case .core: "core"
        }
    }

    @inline(__always)
    public func hash(into hasher: inout Hasher) {
        hasher.combine(hashTag)
    }
}

public enum BuildSource: String, Codable, Sendable {
    case enka
    case hoyolab
}

public struct AgentBuild: Hashable, Sendable {
    public let agentID: AgentID
    public let source: BuildSource
    public let level: Int
    public let mindscape: Int
    public let engine: EquippedEngine?
    public let skills: [SkillKind: Int]
    public let stats: StatSheet
    public let discs: [DriveDisc]

    public init?(agentID: AgentID, source: BuildSource, level: Int, mindscape: Int, engine: EquippedEngine?,
                 discs: [DriveDisc], skills: [SkillKind: Int], stats: StatSheet) {
        guard (1...60).contains(level), (0...6).contains(mindscape), discs.count <= 6 else { return nil }
        var seenSlots: UInt8 = 0
        var prevSlot = 0
        var isSorted = true
        for disc in discs {
            let raw = disc.slot.rawValue
            let bit: UInt8 = 1 &<< UInt8(raw)
            guard (seenSlots & bit) == 0 else { return nil }
            seenSlots |= bit
            if raw < prevSlot { isSorted = false }
            prevSlot = raw
        }
        self.agentID = agentID
        self.source = source
        self.level = level
        self.mindscape = mindscape
        self.engine = engine
        self.skills = skills
        self.stats = stats
        self.discs = isSorted ? discs : discs.sorted { $0.slot < $1.slot }
    }

    @inline(__always)
    public func disc(in slot: DiscSlot) -> DriveDisc? {
        if discs.count == 6 {
            return discs[slot.rawValue &- 1]
        }
        for disc in discs {
            if disc.slot == slot { return disc }
            if disc.slot > slot { return nil }
        }
        return nil
    }
}

extension AgentBuild: Codable {
    private enum CodingKeys: String, CodingKey { case agentID, source, level, mindscape, engine, discs, skills, stats }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let build = AgentBuild(agentID: try c.decode(AgentID.self, forKey: .agentID),
                                     source: try c.decode(BuildSource.self, forKey: .source),
                                     level: try c.decode(Int.self, forKey: .level),
                                     mindscape: try c.decode(Int.self, forKey: .mindscape),
                                     engine: try c.decodeIfPresent(EquippedEngine.self, forKey: .engine),
                                     discs: try c.decode([DriveDisc].self, forKey: .discs),
                                     skills: try c.decode([SkillKind: Int].self, forKey: .skills),
                                     stats: try c.decode(StatSheet.self, forKey: .stats))
        else { throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Illegal build")) }
        self = build
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(agentID, forKey: .agentID)
        try c.encode(source, forKey: .source)
        try c.encode(level, forKey: .level)
        try c.encode(mindscape, forKey: .mindscape)
        try c.encodeIfPresent(engine, forKey: .engine)
        try c.encode(discs, forKey: .discs)
        try c.encode(skills, forKey: .skills)
        try c.encode(stats, forKey: .stats)
    }
}
