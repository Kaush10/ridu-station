import Synchronization

public struct TeamScoringEngine: Sendable {
    private static let cache = Mutex<[(catalog: PublicCatalog, engine: TeamScoringEngine)]>([])
    private static let cacheLimit = 2

    private final class PreparedCache: Sendable {
        private let lock = Mutex<PreparedCatalog?>(nil)

        func getOrBuild(_ build: () -> PreparedCatalog) -> PreparedCatalog {
            lock.withLock { slot in
                if let existing = slot { return existing }
                let built = build()
                slot = built
                return built
            }
        }
    }

    private let agents: [AgentID: CatalogAgent]
    private let profiles: [AgentID: AgentCombatProfile]
    private let standardAgents: Set<AgentID>
    typealias NamedBoss = (name: String, profile: BossMatchupProfile)
    let bosses: [String: NamedBoss]
    private let bossAliases: [String: String]
    private let preparedCache: PreparedCache

    var limitedAgentIDs: Set<AgentID> { Set(agents.keys.filter(isLimited)) }

    public init(catalog: PublicCatalog = .bundled, overrides: TeamCombatCatalog = .init()) {
        if overrides.agents.isEmpty && overrides.bosses.isEmpty,
           let cached = Self.cache.withLock({ entries -> TeamScoringEngine? in
               entries.first(where: { $0.catalog == catalog })?.engine
           }) {
            self = cached
            return
        }
        agents = Dictionary(catalog.agents.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        standardAgents = Set(catalog.standardPool.agents)
        let supported = catalog.teamCombat.agents.filter { $0.value.role != .unknown && $0.value.fieldTime != .unknown }
        profiles = TeamCombatCatalog.bundled.agents.merging(supported) { _, remote in remote }
            .merging(overrides.agents) { _, override in override }

        let entries = catalog.endgame.bosses.sorted { $0.name < $1.name }
        var names: [String: String] = [:]
        for boss in PublicCatalog.bundled.endgame.bosses + entries {
            for alias in (boss.aliases ?? []) + [boss.shortName].compactMap({ $0 }) {
                names[TeamCombatCatalog.bossKey(alias)] = boss.name
            }
        }
        for boss in entries { names[TeamCombatCatalog.bossKey(boss.name)] = boss.name }
        bossAliases = names
        var pool: [String: NamedBoss] = [:]
        func merge(_ combat: TeamCombatCatalog) {
            for (name, profile) in combat.bosses.sorted(by: { $0.key < $1.key }) {
                let name = names[TeamCombatCatalog.bossKey(name)] ?? name
                pool[TeamCombatCatalog.bossKey(name)] = (name, profile)
            }
        }
        merge(.bundled)
        for entry in entries {
            let key = TeamCombatCatalog.bossKey(entry.name)
            let known = pool[key]?.profile ?? .init()
            let weaknesses = entry.weaknesses.isEmpty ? known.weaknesses : Set(entry.weaknesses)
            pool[key] = (entry.name, known.forRotation(weaknesses: weaknesses, resistances: known.resistances))
        }
        merge(catalog.teamCombat)
        merge(overrides)
        bosses = pool
        preparedCache = PreparedCache()
        if overrides.agents.isEmpty && overrides.bosses.isEmpty {
            let built = self
            Self.cache.withLock { entries in
                if let idx = entries.firstIndex(where: { $0.catalog == catalog }) {
                    entries[idx] = (catalog, built)
                } else {
                    if entries.count >= Self.cacheLimit { entries.removeFirst() }
                    entries.append((catalog, built))
                }
            }
        }
    }

    func namedBoss(_ name: String) -> NamedBoss? {
        let key = TeamCombatCatalog.bossKey(name)
        return bosses[key] ?? bossAliases[key].flatMap { bosses[TeamCombatCatalog.bossKey($0)] }
    }

    public func boss(named name: String) -> BossMatchupProfile? {
        namedBoss(name)?.profile
    }

    public func boss(for stage: DeadlyAssaultStageBrief) -> BossMatchupProfile {
        let known = boss(named: stage.bossName) ?? stage.maskedMatchup ?? .init()
        return known.forRotation(weaknesses: Set(stage.weaknesses), resistances: Set(stage.resistances),
                                 suggestedSpecialty: stage.suggestedSpecialty)
    }

    public func boss(for monster: ShiyuCycle.Monster) -> BossMatchupProfile {
        BossMatchupProfile(weaknesses: Set(monster.affinities.filter { $0.value == .weakness }.keys),
                           resistances: Set(monster.affinities.filter { $0.value == .resistance }.keys))
    }

    /// Levels are optional. A member below the roster's highest level loses a point for each level short.
    public func score(_ team: [AgentID], against boss: BossMatchupProfile,
                      mode: TeamScoringMode = .strict, levels: [AgentID: Int] = [:]) -> TeamScoreBreakdown {
        guard team.count <= 3, team.count == Set(team).count, team.allSatisfy(contains) else {
            let reason = TeamScoreBreakdown.Reason(kind: .invalidTeam, points: 0, supplier: nil, consumer: nil,
                                                   effects: [], text: "Use up to three distinct agents from the catalog.")
            return TeamScoreBreakdown(score: 0, grade: .weak, legality: .disqualified, primaryCarry: nil,
                                      archetype: nil, reasons: [reason])
        }
        let roster = prepare(Set(team), levels: levels)
        let deployment = team.compactMap { roster.slot(for: $0) }
        let slots = TeamSlots(
            deployment.isEmpty ? 0 : deployment[0],
            deployment.count < 2 ? 0 : deployment[1],
            deployment.count < 3 ? 0 : deployment[2]
        )
        return roster.breakdown(slots, against: roster.prepare(boss), mode: mode, deployment: deployment)
    }

    public func profile(for id: AgentID) -> AgentCombatProfile? { profiles[id] }

    func isLimited(_ id: AgentID) -> Bool {
        guard let agent = agents[id] else { return false }
        return agent.rarity == .s && !standardAgents.contains(id) && !TeamCombatCatalog.nonBannerAgents.contains(id)
    }

    func contains(_ id: AgentID) -> Bool { agents[id] != nil }

    func prepare(_ ids: Set<AgentID>, levels: [AgentID: Int] = [:]) -> ScoringRoster {
        let catalog = preparedCache.getOrBuild {
            PreparedCatalog(agents: agents, profiles: profiles)
        }
        var activeSlots: [Int] = []
        activeSlots.reserveCapacity(ids.count)
        for id in ids {
            if let slot = catalog.idToSlot[id] {
                activeSlots.append(slot)
            }
        }
        activeSlots.sort()
        return ScoringRoster(catalog: catalog, activeSlots: activeSlots, levels: levels)
    }
}

struct RosterMask: Equatable, Sendable {
    var lo: UInt64
    var hi: UInt64

    static let empty = RosterMask(lo: 0, hi: 0)

    @inline(__always)
    static func bit(_ index: Int) -> RosterMask {
        if index < 64 {
            return RosterMask(lo: UInt64(1) &<< index, hi: 0)
        } else {
            return RosterMask(lo: 0, hi: UInt64(1) &<< (index &- 64))
        }
    }

    @inline(__always)
    static func of(_ slots: TeamSlots) -> RosterMask {
        var lo: UInt64 = 0
        var hi: UInt64 = 0
        let a = slots.first
        let b = slots.second
        let c = slots.third
        if a != 0 { if a < 64 { lo |= UInt64(1) &<< a } else { hi |= UInt64(1) &<< (a &- 64) } }
        if b != 0 { if b < 64 { lo |= UInt64(1) &<< b } else { hi |= UInt64(1) &<< (b &- 64) } }
        if c != 0 { if c < 64 { lo |= UInt64(1) &<< c } else { hi |= UInt64(1) &<< (c &- 64) } }
        return RosterMask(lo: lo, hi: hi)
    }

    @inline(__always)
    mutating func insert(_ index: Int) {
        if index < 64 {
            lo |= UInt64(1) &<< index
        } else {
            hi |= UInt64(1) &<< (index &- 64)
        }
    }

    @inline(__always)
    func intersects(_ other: RosterMask) -> Bool {
        ((lo & other.lo) | (hi & other.hi)) != 0
    }

    @inline(__always)
    func union(_ other: RosterMask) -> RosterMask {
        RosterMask(lo: lo | other.lo, hi: hi | other.hi)
    }

    @inline(__always)
    mutating func formIntersection(_ other: RosterMask) {
        lo &= other.lo
        hi &= other.hi
    }

    @inline(__always)
    func above(_ index: Int) -> RosterMask {
        if index < 63 {
            let keepLo = UInt64.max &<< (index &+ 1)
            return RosterMask(lo: lo & keepLo, hi: hi)
        } else if index == 63 {
            return RosterMask(lo: 0, hi: hi)
        } else {
            let shift = index &- 63
            let keepHi = shift >= 64 ? 0 : (UInt64.max &<< shift)
            return RosterMask(lo: 0, hi: hi & keepHi)
        }
    }

    @inline(__always)
    mutating func popLowestBit() -> Int? {
        if lo != 0 {
            let bit = lo.trailingZeroBitCount
            lo &= lo &- 1
            return bit
        }
        if hi != 0 {
            let bit = hi.trailingZeroBitCount &+ 64
            hi &= hi &- 1
            return bit
        }
        return nil
    }
}

struct TeamSlots: Comparable, Hashable {
    private let _first: UInt16
    private let _second: UInt16
    private let _third: UInt16

    @inline(__always) var first: Int { Int(_first) }
    @inline(__always) var second: Int { Int(_second) }
    @inline(__always) var third: Int { Int(_third) }

    @inline(__always)
    init(_ first: Int, _ second: Int, _ third: Int) {
        let lo = min(first, second, third)
        let hi = max(first, second, third)
        self._first = UInt16(lo)
        self._second = UInt16(first &+ second &+ third &- lo &- hi)
        self._third = UInt16(hi)
    }

    @inline(__always)
    init(sorted first: Int, _ second: Int, _ third: Int) {
        self._first = UInt16(first)
        self._second = UInt16(second)
        self._third = UInt16(third)
    }

    static func forEach(pins: [Int], available: [Int], size: Int, _ visit: (TeamSlots) -> Void) {
        let first = pins.first ?? 0
        let second = pins.count >= 2 ? pins[1] : 0
        let third = pins.count == 3 ? pins[2] : 0
        let count = available.count
        switch size - pins.count {
        case 0:
            visit(TeamSlots(first, second, third))
        case 1:
            for a in available { visit(TeamSlots(first, second, a)) }
        case 2:
            var i = 0
            while i < count {
                let a = available[i]
                var j = i &+ 1
                while j < count {
                    visit(TeamSlots(first, a, available[j]))
                    j &+= 1
                }
                i &+= 1
            }
        case 3:
            var i = 0
            while i < count {
                let a = available[i]
                var j = i &+ 1
                while j < count {
                    let b = available[j]
                    var k = j &+ 1
                    while k < count {
                        visit(TeamSlots(sorted: a, b, available[k]))
                        k &+= 1
                    }
                    j &+= 1
                }
                i &+= 1
            }
        default:
            preconditionFailure("A team has at most three slots.")
        }
    }

    var members: [Int] { [first, second, third].filter { $0 != 0 } }

    func overlaps(_ other: Self) -> Bool {
        contains(other.first) || contains(other.second) || contains(other.third)
    }

    private func contains(_ index: Int) -> Bool {
        index != 0 && (first == index || second == index || third == index)
    }

    static func < (lhs: Self, rhs: Self) -> Bool {
        (lhs.first, lhs.second, lhs.third) < (rhs.first, rhs.second, rhs.third)
    }
}

struct ScoringAgent {
    let agent: CatalogAgent?
    let profile: AgentCombatProfile
    let hasProfile: Bool
    let archetype: AgentCombatProfile.Archetype?
    let strength: (rank: Int, carry: Int, partner: Int)
    /// What this agent triggers with a second Anomaly agent. Nil when the kit lists no reaction.
    let reaction: CombatEffect?
    let requires: EffectMask
    let baseNeeds: EffectMask
    let baseSupplies: EffectMask
    let baseJoinedSupplies: EffectMask

    var id: AgentID? { agent?.id }
    var name: String { agent?.name ?? "Empty slot" }

    static let vacancy = ScoringAgent(agent: nil, profile: nil)

    init(agent: CatalogAgent?, profile: AgentCombatProfile?) {
        let inferred = agent.flatMap { AgentCombatProfile.Archetype(specialty: $0.specialty) }
        let role: AgentCombatProfile.Role = switch agent?.specialty {
        case .stun: .stunner
        case .support: .support
        case .defense, nil: .defense
        default: inferred == nil ? .support : .carry
        }
        let resolved = profile ?? AgentCombatProfile(role: role, archetype: inferred,
                                                      fieldTime: role == .carry ? .onField : .quickSwap)
        self.agent = agent
        self.profile = resolved
        hasProfile = profile != nil
        archetype = resolved.archetype ?? (resolved.role.dealsDamage ? inferred : nil)
        let bundledTier = agent.flatMap { TeamCombatCatalog.bundled.agents[$0.id]?.metaTier }
        strength = (resolved.metaTier ?? resolved.scoringTier ?? bundledTier ?? .standard).strength
        reaction = [.disorder, .vortex, .refringe].first(where: resolved.supplies.contains)
        requires = EffectMask(resolved.requires)
        var preNeeds = EffectMask(resolved.needs)
        if let attr = agent?.attribute, resolved.role.dealsDamage {
            if attr == .fire || attr == .ice { preNeeds.insert(.fireIceResistanceReduction) }
            else if attr == .electric { preNeeds.insert(.electricDefenseIgnore) }
            else if attr == .wind { preNeeds.insert(.windDamage) }
        }
        baseNeeds = preNeeds
        baseSupplies = EffectMask(resolved.supplies)
        baseJoinedSupplies = EffectMask(resolved.joinedSupplies)
    }

    func joins(with ally: ScoringAgent) -> Bool { meets(profile.join, with: ally) }

    /// Whether this ally earns the agent a slot, with or without the Additional Ability.
    func fitsWithoutJoin(with ally: ScoringAgent) -> Bool { meets(profile.playsWithoutJoin, with: ally) }

    private func meets(_ conditions: [AgentCombatProfile.JoinCondition], with ally: ScoringAgent) -> Bool {
        guard let agent, let teammate = ally.agent else { return false }
        return conditions.contains { condition in
            switch condition {
            case .sameAttribute: agent.attribute == teammate.attribute
            case .sameFaction: agent.faction != nil && agent.faction == teammate.faction
            case let .specialty(specialty): teammate.specialty == specialty
            case let .attribute(attribute): teammate.attribute == attribute
            case let .agent(id): teammate.id == id
            case let .assist(assist): ally.profile.assist == assist
            }
        }
    }
}

struct EffectMask: OptionSet, Sendable {
    let rawValue: UInt64

    private static let effects = CombatEffect.allCases
    private static let maskByEffect = Dictionary(effects.enumerated().map {
        ($0.element, Self(rawValue: 1 << $0.offset))
    }, uniquingKeysWith: { _, last in last })

    private static let weight3PlusMask: UInt64 = {
        var mask: UInt64 = 0
        for (offset, effect) in effects.enumerated() {
            switch effect {
            case .sheerForce,
                 .stunWindow, .disorder, .aftershock, .defense, .refringe, .laceration, .vortex,
                 .attack, .crit, .anomalyProficiency, .anomalyBuildup, .damage, .decibels,
                 .daze, .health, .fireDamage, .iceDamage, .etherDamage, .windDamage, .defenseReduction, .penetration, .aftershockPenetration:
                mask |= UInt64(1) << offset
            default:
                break
            }
        }
        return mask
    }()
    private static let weight4PlusMask: UInt64 = {
        var mask: UInt64 = 0
        for (offset, effect) in effects.enumerated() {
            switch effect {
            case .sheerForce,
                 .stunWindow, .disorder, .aftershock, .defense, .refringe, .laceration, .vortex,
                 .attack, .crit, .anomalyProficiency, .anomalyBuildup, .damage, .decibels:
                mask |= UInt64(1) << offset
            default:
                break
            }
        }
        return mask
    }()
    private static let weight5PlusMask: UInt64 = {
        var mask: UInt64 = 0
        for (offset, effect) in effects.enumerated() {
            switch effect {
            case .sheerForce,
                 .stunWindow, .disorder, .aftershock, .defense, .refringe, .laceration, .vortex:
                mask |= UInt64(1) << offset
            default:
                break
            }
        }
        return mask
    }()
    private static let weight9Mask: UInt64 = of(.sheerForce).rawValue

    init(rawValue: UInt64) { self.rawValue = rawValue }

    init(_ effects: Set<CombatEffect>) {
        self = effects.reduce(into: []) { $0.formUnion(Self.of($1)) }
    }

    static func of(_ effect: CombatEffect) -> Self { maskByEffect[effect]! }

    static let disorder = of(.disorder)
    static let vortex = of(.vortex)
    static let stunWindow = of(.stunWindow)
    static let daze = of(.daze)
    static let buildup = of(.anomalyBuildup)
    static let freeze = of(.freeze)
    static let frostbite = of(.frostbite)
    static let freezeOrFrostbite: Self = [.freeze, .frostbite]
    static let fireIceResistanceReduction = of(.fireIceResistanceReduction)
    static let electricDefenseIgnore = of(.electricDefenseIgnore)
    static let windDamage = of(.windDamage)
    /// Reaction-enabling effects that still help the primary carry even when the secondary carry's own element is resisted.
    static let resistedSecondaryEffects = Self([.disorder, .vortex, .refringe, .anomalyBuildup])
    /// A second supplier adds nothing to these: one source of stun windows, Ether Veil, Quick Assist, shields, or healing is enough.
    static let nonStacking = Self([.stunWindow, .etherVeil, .quickAssist, .shield, .healing])
    static let nonStackingStunBurst = nonStacking.subtracting(.stunWindow)

    @inline(__always)
    var points: Int {
        2 &* rawValue.nonzeroBitCount
            &+ (rawValue & Self.weight3PlusMask).nonzeroBitCount
            &+ (rawValue & Self.weight4PlusMask).nonzeroBitCount
            &+ (rawValue & Self.weight5PlusMask).nonzeroBitCount
            &+ ((rawValue & Self.weight9Mask) != 0 ? 4 : 0)
    }

    var effects: [CombatEffect] {
        Self.effects.enumerated().compactMap { rawValue & (1 << $0.offset) != 0 ? $0.element : nil }
    }
}

private final class PreparedCatalog: Sendable {
    let idToSlot: [AgentID: Int]
    let units: [ScoringAgent]
    let fastUnits: [ScoringRoster.FastUnit]
    let pairs: [ScoringRoster.Pair]
    let canUseBitmask: Bool
    let fitsMask: [RosterMask]
    let fittedByMask: [RosterMask]
    let joinIsEmptyMask: RosterMask
    let profiledMask: RosterMask
    let carryMask: RosterMask
    let nonCarryMask: RosterMask

    init(agents: [AgentID: CatalogAgent], profiles: [AgentID: AgentCombatProfile]) {
        let sortedIDs = agents.keys.sorted()
        var slotByID: [AgentID: Int] = [:]
        slotByID.reserveCapacity(sortedIDs.count)
        var builtUnits: [ScoringAgent] = []
        builtUnits.reserveCapacity(sortedIDs.count + 1)
        builtUnits.append(.vacancy)
        for id in sortedIDs {
            guard let agent = agents[id] else { continue }
            slotByID[id] = builtUnits.count
            builtUnits.append(ScoringAgent(agent: agent, profile: profiles[id]))
        }
        let width = builtUnits.count
        let builtFast = builtUnits.map(ScoringRoster.FastUnit.init)
        var builtPairs: [ScoringRoster.Pair] = []
        builtPairs.reserveCapacity(width * width)
        for sIdx in 0..<width {
            let supplier = builtUnits[sIdx]
            for cIdx in 0..<width {
                builtPairs.append(ScoringRoster.Pair(supplier, builtUnits[cIdx], consumerFast: builtFast[cIdx]))
            }
        }
        let bitmaskCapable = width < 128
        var fits = Array(repeating: RosterMask.empty, count: bitmaskCapable ? width : 0)
        var fittedBy = Array(repeating: RosterMask.empty, count: bitmaskCapable ? width : 0)
        var joinEmpty = RosterMask.empty
        var profiled = RosterMask.empty
        var carries = RosterMask.empty
        var nonCarries = RosterMask.empty
        if bitmaskCapable {
            for i in 1..<width {
                let u = builtFast[i]
                if u.joinIsEmpty { joinEmpty.insert(i) }
                if u.hasProfile {
                    profiled.insert(i)
                    if u.isCarry { carries.insert(i) } else { nonCarries.insert(i) }
                }
                let row = i * width
                for j in 1..<width {
                    if builtPairs[row + j].fits {
                        fits[i].insert(j)
                        fittedBy[j].insert(i)
                    }
                }
            }
        }
        idToSlot = slotByID
        units = builtUnits
        fastUnits = builtFast
        pairs = builtPairs
        canUseBitmask = bitmaskCapable
        fitsMask = fits
        fittedByMask = fittedBy
        joinIsEmptyMask = joinEmpty
        profiledMask = profiled
        carryMask = carries
        nonCarryMask = nonCarries
    }
}

struct ScoringRoster {
    fileprivate struct Pair: Sendable {
        let flags: UInt8
        let baseApplied: UInt8
        let joinedApplied: UInt8
        let supplies: EffectMask
        let allSupplies: EffectMask

        @inline(__always) var joins: Bool { (flags & 1) != 0 }
        @inline(__always) var fits: Bool { (flags & 2) != 0 }
        @inline(__always) var reacts: Bool { (flags & 4) != 0 }
        @inline(__always) var hasFreezeOrFrostbite: Bool { (flags & 8) != 0 }

        init(_ supplier: ScoringAgent, _ consumer: ScoringAgent, consumerFast: FastUnit) {
            let joined = supplier.joins(with: consumer)
            let fitsVal = joined || supplier.fitsWithoutJoin(with: consumer)
            let sAttr = supplier.agent?.attribute
            let cAttr = consumer.agent?.attribute
            let sameAnomaly = sAttr == cAttr
                && supplier.agent?.subAttribute == consumer.agent?.subAttribute
                && !supplier.profile.canDisorderSameAttribute && !consumer.profile.canDisorderSameAttribute
            let reactsVal = !sameAnomaly && supplier.archetype?.family == .anomaly && consumer.archetype?.family == .anomaly
            var needs = consumer.baseNeeds
            if sameAnomaly || cAttr == .lumiflux || sAttr == .lumiflux || cAttr == .wind || sAttr == .wind {
                needs.remove(.disorder)
            }
            var available = supplier.baseSupplies
            if cAttr == .wind, sAttr != .wind, sAttr != .lumiflux, available.contains(.disorder) {
                available.insert(.vortex)
            }
            let base = available.intersection(needs)
            let extra = supplier.baseJoinedSupplies.intersection(needs).subtracting(base)
            let all = base.union(extra)
            supplies = base
            allSupplies = all
            var f: UInt8 = 0
            if joined { f |= 1 }
            if fitsVal { f |= 2 }
            if reactsVal { f |= 4 }
            if !all.intersection(.freezeOrFrostbite).isEmpty { f |= 8 }
            flags = f
            baseApplied = UInt8(ScoringRoster.pairApplied(consumerFast, base))
            joinedApplied = UInt8(ScoringRoster.pairApplied(consumerFast, all))
        }
    }

    struct Stage {
        fileprivate struct Matchup {
            let shill: BossMatchupProfile.Shill
            let affinity: ElementalAffinity
            let points: Int
            let buff: Int

            static let neutral = Matchup(shill: .neutral, affinity: .neutral, points: 0, buff: 0)
        }

        fileprivate let matchups: [Matchup]
        fileprivate let suppressedEffects: EffectMask
        fileprivate let parries: Bool
        fileprivate let vortex: Bool
        fileprivate let windswept: Bool
        fileprivate let disorders: Bool
        fileprivate let stunWindows: Bool
        fileprivate let dazeSlowdown: Bool
        fileprivate let buildupSlowdown: Bool
        let minimumDefensiveAssists: Int
        /// Exact upper bound on positive score delta over a non-Lumiflux, non-freeze/frostbite `BaseLead.baseScore`.
        let maxBonus: Int

        init(_ boss: BossMatchupProfile, units: [ScoringAgent], activeSlots: [Int]) {
            var built = Array(repeating: Matchup.neutral, count: units.count)
            let noWeaknesses = boss.weaknesses.isEmpty
            for slot in activeSlots {
                let unit = units[slot]
                let shill = unit.archetype.flatMap { boss.shill[$0] ?? boss.shill[$0.family] } ?? .neutral
                let affinity: ElementalAffinity = if let attribute = unit.agent?.attribute {
                    boss.resistances.contains(attribute) ? .resistance : boss.weaknesses.contains(attribute) ? .weakness : .neutral
                } else {
                    .neutral
                }
                let element = switch affinity {
                case .resistance: -46
                case .weakness: 7
                case .neutral: noWeaknesses ? 0 : -6
                }
                let buffed = unit.agent.map { affinity != .resistance && boss.buffedAttributes.contains($0.attribute) } ?? false
                built[slot] = Matchup(shill: shill, affinity: affinity, points: element, buff: buffed ? 8 : 0)
            }
            matchups = built
            var suppressed: EffectMask = []
            if !boss.freezable { suppressed.insert(.freeze) }
            if !boss.freezable && !boss.elementalStates.contains(.frostbite) { suppressed.insert(.frostbite) }
            suppressedEffects = suppressed
            parries = boss.openings.contains(.parries)
            vortex = boss.openings.contains(.vortex)
            windswept = boss.elementalStates.contains(.windswept)
            disorders = boss.openings.contains(.disorders)
            stunWindows = boss.openings.contains(.stunWindows)
            dazeSlowdown = boss.debuffs.contains(.dazeSlowdown)
            buildupSlowdown = boss.debuffs.contains(.buildupSlowdown)
            minimumDefensiveAssists = boss.minimumDefensiveAssists
            var maxShillRaw = 0
            for rating in boss.shill.values where rating.rawValue > maxShillRaw {
                maxShillRaw = rating.rawValue
            }
            maxBonus = (noWeaknesses ? 0 : 7)
                + (boss.buffedAttributes.isEmpty ? 0 : 8)
                + maxShillRaw * 8
                + (parries ? 6 : 0)
                + (vortex ? 18 : 0)
                + (disorders ? 7 : 0)
                + (stunWindows ? 6 : 0)
        }
    }

    struct Evaluation {
        var score = 0
        var violations = 0
        var primary = 0
        var reasons: [TeamScoreBreakdown.Reason]?
        /// The highest score the grade may show. Ranking still uses the full score.
        var ceiling = Int.max

        var graded: Int { min(score, ceiling) }

        fileprivate mutating func add(_ points: Int, _ kind: TeamScoreBreakdown.Reason.Kind,
                                      _ text: @autoclosure () -> String, supplier: AgentID? = nil,
                                      consumer: AgentID? = nil, effects: EffectMask = [], violation: Bool = false) {
            score += points
            if violation { violations += 1 }
            if reasons != nil {
                reasons?.append(.init(kind: kind, points: points, supplier: supplier, consumer: consumer,
                                      effects: effects.effects, text: text()))
            }
        }
    }

    fileprivate struct FastUnit: Sendable {
        let requires: EffectMask
        let flags: UInt16
        let _rank: Int16
        let _carryStrength: Int16
        let _partnerStrength: Int16
        let _scaledSynergyNumerator: Int16
        var _levelGap: Int16 = 0
        let familyKind: UInt8

        private static let fullStrength = AgentCombatProfile.Tier.t0_5.strength.carry

        @inline(__always) var hasProfile: Bool { (flags & (1 << 0)) != 0 }
        @inline(__always) var joinIsEmpty: Bool { (flags & (1 << 1)) != 0 }
        @inline(__always) var isDefensive: Bool { (flags & (1 << 2)) != 0 }
        @inline(__always) var isOnField: Bool { (flags & (1 << 3)) != 0 }
        @inline(__always) var isOffField: Bool { (flags & (1 << 4)) != 0 }
        @inline(__always) var isCarry: Bool { (flags & (1 << 5)) != 0 }
        @inline(__always) var isStunner: Bool { (flags & (1 << 6)) != 0 }
        @inline(__always) var isSupportOrDefense: Bool { (flags & (1 << 7)) != 0 }
        @inline(__always) var dealsDamage: Bool { (flags & (1 << 8)) != 0 }
        @inline(__always) var isLumiflux: Bool { (flags & (1 << 9)) != 0 }
        @inline(__always) var isAnomalySpecialty: Bool { (flags & (1 << 10)) != 0 }
        @inline(__always) var isVortexPartner: Bool { (flags & (1 << 11)) != 0 }
        @inline(__always) var suppliesRefringe: Bool { (flags & (1 << 12)) != 0 }
        @inline(__always) var suppliesVortex: Bool { (flags & (1 << 13)) != 0 }
        @inline(__always) var hasReaction: Bool { (flags & (1 << 14)) != 0 }
        @inline(__always) var isStunBurst: Bool { (flags & (1 << 15)) != 0 }

        @inline(__always) var levelGap: Int {
            get { Int(_levelGap) }
            set { _levelGap = Int16(newValue) }
        }
        @inline(__always) var rank: Int { Int(_rank) }
        @inline(__always) var carryStrength: Int { Int(_carryStrength) }
        @inline(__always) var partnerStrength: Int { Int(_partnerStrength) }

        init(_ unit: ScoringAgent) {
            var f: UInt16 = 0
            if unit.hasProfile { f |= 1 << 0 }
            if unit.profile.join.isEmpty { f |= 1 << 1 }
            if unit.profile.assist == .defensive { f |= 1 << 2 }
            if unit.profile.fieldTime == .onField { f |= 1 << 3 }
            if unit.profile.fieldTime == .offField { f |= 1 << 4 }
            if unit.profile.role == .carry { f |= 1 << 5 }
            if unit.profile.role == .stunner { f |= 1 << 6 }
            if unit.profile.role == .support || unit.profile.role == .defense { f |= 1 << 7 }
            if unit.profile.role.dealsDamage { f |= 1 << 8 }
            let attr = unit.agent?.attribute
            let spec = unit.agent?.specialty
            if attr == .lumiflux { f |= 1 << 9 }
            if spec == .anomaly { f |= 1 << 10 }
            if spec == .anomaly && attr != .wind && attr != .lumiflux { f |= 1 << 11 }
            if unit.profile.supplies.contains(.refringe) { f |= 1 << 12 }
            if unit.profile.supplies.contains(.vortex) { f |= 1 << 13 }
            if unit.reaction != nil { f |= 1 << 14 }
            if unit.archetype == .stunBurst { f |= 1 << 15 }
            flags = f
            _rank = Int16(unit.strength.rank)
            _carryStrength = Int16(unit.strength.carry)
            _partnerStrength = Int16(unit.strength.partner)
            _scaledSynergyNumerator = Int16(Self.fullStrength + min(unit.strength.carry, Self.fullStrength))
            switch unit.archetype?.family {
            case nil: familyKind = 0
            case .attack: familyKind = 1
            case .rupture: familyKind = 2
            case .anomaly: familyKind = 3
            default: familyKind = 4
            }
            requires = unit.requires
        }

        @inline(__always)
        func scaledSynergy(_ points: Int) -> Int {
            (points &* Int(_scaledSynergyNumerator) &+ Self.fullStrength) / (2 &* Self.fullStrength)
        }
    }

    let units: [ScoringAgent]
    let activeSlots: [Int]
    let canUseBitmask: Bool
    private let catalog: PreparedCatalog
    private let fastUnits: [FastUnit]
    private let pairs: [Pair]
    private let levels: [AgentID: Int]
    private let readyLevel: Int

    fileprivate init(catalog: PreparedCatalog, activeSlots: [Int], levels: [AgentID: Int]) {
        self.catalog = catalog
        self.units = catalog.units
        self.activeSlots = activeSlots
        self.canUseBitmask = catalog.canUseBitmask
        self.pairs = catalog.pairs
        let levels = levels.filter { (1...60).contains($0.value) }
        self.levels = levels
        let ready = levels.values.max() ?? 0
        self.readyLevel = ready
        if levels.isEmpty {
            self.fastUnits = catalog.fastUnits
        } else {
            var patched = catalog.fastUnits
            for slot in activeSlots {
                if let id = catalog.units[slot].id, let lvl = levels[id] {
                    patched[slot].levelGap = ready - lvl
                }
            }
            self.fastUnits = patched
        }
    }

    func slot(for id: AgentID) -> Int? { catalog.idToSlot[id] }

    /// Boss-independent base evaluation for one carry lead of a 3-agent strict-legal team.
    struct BaseLead: Sendable {
        let baseScore: Int16
        /// Bit flags:
        /// 0: baseCapped (missed reaction or missing required enabler)
        /// 1: primaryHasDisorder
        /// 2: primaryHasStunWindow
        /// 3: needsDazeCounter (familyKind != 0 && familyKind != 3 && !primaryHasDaze)
        /// 4: needsBuildupCounter (familyKind == 3 && !primaryHasBuildup)
        /// 5: vortexPartnerAndSupplier
        /// 6: vortexHasDriver
        /// 7: vortexHasPartner
        /// 8: nonLeadDealsDamageA
        /// 9: nonLeadDealsDamageB
        /// 10: nonLeadDealsDamageC
        let flags: UInt16

        static let zero = BaseLead(baseScore: 0, flags: 0)
    }

    struct LegalTeam: Sendable {
        let slots: TeamSlots
        let defensive: UInt8
        /// 0 = slow fallback, 1 = 1-carry always fast, 2 = 2-carry always fast,
        /// 3 = 1-carry fast when `stage.suppressedEffects == .freezeOrFrostbite`,
        /// 4 = 2-carry fast when `stage.suppressedEffects == .freezeOrFrostbite`.
        let fastKind: UInt8
        let carry1: UInt16
        let carry2: UInt16
        let base1: BaseLead
        let base2: BaseLead
        /// Exact upper bound on baseScore across leads (`Int16.max` when `fastKind == 0 || 3 || 4`).
        let maxBaseScore: Int16
    }

    func prepare(_ boss: BossMatchupProfile) -> Stage { Stage(boss, units: units, activeSlots: activeSlots) }

    @inline(__always)
    private func makeLegalTeam(
        a: Int, b: Int, c: Int, width: Int,
        uPtr: UnsafePointer<FastUnit>, pPtr: UnsafePointer<Pair>,
        neutral: Stage?, bestPtr: UnsafeMutablePointer<Int>?
    ) -> LegalTeam {
        let slots = TeamSlots(sorted: a, b, c)
        let uA = uPtr[a]
        let uB = uPtr[b]
        let uC = uPtr[c]
        let ab = pPtr[a &* width &+ b]
        let ac = pPtr[a &* width &+ c]
        let ba = pPtr[b &* width &+ a]
        let bc = pPtr[b &* width &+ c]
        let ca = pPtr[c &* width &+ a]
        let cb = pPtr[c &* width &+ b]

        let defensive = UInt8((uA.isDefensive ? 1 : 0) &+ (uB.isDefensive ? 1 : 0) &+ (uC.isDefensive ? 1 : 0))
        let hasLumiflux = uA.isLumiflux || uB.isLumiflux || uC.isLumiflux
        var c1 = 0
        var c2 = 0
        if !hasLumiflux {
            if uA.isCarry { c1 = a }
            if uB.isCarry { if c1 == 0 { c1 = b } else { c2 = b } }
            if uC.isCarry { if c1 == 0 { c1 = c } else { c2 = c } }
        }

        var fastKind: UInt8 = 0
        var b1 = BaseLead.zero
        var b2 = BaseLead.zero
        var maxBase: Int16 = .max

        if !hasLumiflux {
            let computed = Self.computeTeamBases(
                a: a, b: b, c: c, c1: c1, c2: c2,
                uA: uA, uB: uB, uC: uC,
                ab: ab, ac: ac, ba: ba, bc: bc, ca: ca, cb: cb
            )
            fastKind = computed.fastKind
            b1 = computed.base1
            b2 = computed.base2
            maxBase = computed.maxBaseScore
        }

        if let neutral, let bestPtr {
            let evalGraded: Int
            let evalPrimary: Int
            if fastKind == 1 || (fastKind == 3 && neutral.suppressedEffects == .freezeOrFrostbite) {
                let s = Int(b1.baseScore)
                evalGraded = (b1.flags & 1) != 0 ? min(s, TeamScoreBreakdown.Grade.excellentMinimum - 1) : s
                evalPrimary = c1
            } else if fastKind == 2 || (fastKind == 4 && neutral.suppressedEffects == .freezeOrFrostbite) {
                let s1 = Int(b1.baseScore)
                let g1 = (b1.flags & 1) != 0 ? min(s1, TeamScoreBreakdown.Grade.excellentMinimum - 1) : s1
                let s2 = Int(b2.baseScore)
                let g2 = (b2.flags & 1) != 0 ? min(s2, TeamScoreBreakdown.Grade.excellentMinimum - 1) : s2
                if uPtr[c2].carryStrength > uPtr[c1].carryStrength {
                    if s1 > s2 && g1 >= g2 {
                        evalGraded = g1; evalPrimary = c1
                    } else {
                        evalGraded = g2; evalPrimary = c2
                    }
                } else {
                    if s2 > s1 && g2 >= g1 {
                        evalGraded = g2; evalPrimary = c2
                    } else {
                        evalGraded = g1; evalPrimary = c1
                    }
                }
            } else {
                let eval = evaluateFast(slots, against: neutral, strictOnly: true, lead: nil)
                evalGraded = eval.graded
                evalPrimary = eval.primary
            }
            if evalGraded > bestPtr[evalPrimary] {
                bestPtr[evalPrimary] = evalGraded
            }
        }

        return LegalTeam(
            slots: slots, defensive: defensive, fastKind: fastKind,
            carry1: UInt16(c1), carry2: UInt16(c2),
            base1: b1, base2: b2, maxBaseScore: maxBase
        )
    }

    func structurallyLegalTeams(
        pins: [Int],
        available: [Int],
        canUseBitmask: Bool,
        neutral: Stage? = nil,
        bestByCarry: inout [Int],
        into result: inout [LegalTeam]
    ) {
        result.removeAll(keepingCapacity: true)
        guard pins.count + available.count >= 3 else { return }
        let width = fastUnits.count
        let useMask = canUseBitmask && self.canUseBitmask
        let n = available.count
        let estimatedCap: Int = switch pins.count {
        case 0: min(max(n * 16, (n * n * n) / 9), 36_000)
        case 1: min(max(n * 4, (n * n) / 3), 4_096)
        case 2: n
        default: 1
        }
        if result.capacity < estimatedCap {
            result.reserveCapacity(estimatedCap)
        }

        let trackBest = neutral != nil && bestByCarry.count >= width
        bestByCarry.withUnsafeMutableBufferPointer { bestBuf in
            let bestPtr = trackBest ? bestBuf.baseAddress : nil
            fastUnits.withUnsafeBufferPointer { uBuf in
                pairs.withUnsafeBufferPointer { pBuf in
                    guard let uPtr = uBuf.baseAddress, let pPtr = pBuf.baseAddress else { return }

                    if useMask {
                        let joinIsEmptyMask = catalog.joinIsEmptyMask
                        let carryMask = catalog.carryMask
                        let nonCarryMask = catalog.nonCarryMask
                        let profiledMask = catalog.profiledMask

                        var availMask = RosterMask.empty
                        for slot in available { availMask.insert(slot) }
                        availMask.formIntersection(profiledMask)

                        catalog.fitsMask.withUnsafeBufferPointer { fBuf in
                            catalog.fittedByMask.withUnsafeBufferPointer { fbBuf in
                                guard let fPtr = fBuf.baseAddress, let fbPtr = fbBuf.baseAddress else { return }
                                switch pins.count {
                                case 0:
                                    var iterA = availMask
                                    while let a = iterA.popLowestBit() {
                                        let uA = uPtr[a]
                                        let aRow = a &* width
                                        let aFits = fPtr[a]
                                        let baseCForA = joinIsEmptyMask.union(fbPtr[a])
                                        let afterA = availMask.above(a)
                                        var iterB = afterA
                                        while let b = iterB.popLowestBit() {
                                            let uB = uPtr[b]
                                            var validC = afterA.above(b)
                                            let carriesAB = (uA.isCarry ? 1 : 0) &+ (uB.isCarry ? 1 : 0)
                                            if carriesAB == 0 {
                                                validC.formIntersection(carryMask)
                                            } else if carriesAB == 2 {
                                                validC.formIntersection(nonCarryMask)
                                            }
                                            if !(uA.joinIsEmpty || pPtr[aRow &+ b].fits) {
                                                validC.formIntersection(aFits)
                                            }
                                            if !(uB.joinIsEmpty || pPtr[b &* width &+ a].fits) {
                                                validC.formIntersection(fPtr[b])
                                            }
                                            validC.formIntersection(baseCForA.union(fbPtr[b]))
                                            while let c = validC.popLowestBit() {
                                                result.append(makeLegalTeam(
                                                    a: a, b: b, c: c, width: width,
                                                    uPtr: uPtr, pPtr: pPtr, neutral: neutral, bestPtr: bestPtr
                                                ))
                                            }
                                        }
                                    }
                                case 1:
                                    let p0 = pins[0]
                                    guard uPtr[p0].hasProfile else { return }
                                    let uP0 = uPtr[p0]
                                    let p0Row = p0 &* width
                                    let p0Fits = fPtr[p0]
                                    let baseCForP0 = joinIsEmptyMask.union(fbPtr[p0])
                                    var iterB = availMask
                                    while let b = iterB.popLowestBit() {
                                        let uB = uPtr[b]
                                        var validC = availMask.above(b)
                                        let carriesPB = (uP0.isCarry ? 1 : 0) &+ (uB.isCarry ? 1 : 0)
                                        if carriesPB == 0 {
                                            validC.formIntersection(carryMask)
                                        } else if carriesPB == 2 {
                                            validC.formIntersection(nonCarryMask)
                                        }
                                        if !(uP0.joinIsEmpty || pPtr[p0Row &+ b].fits) {
                                            validC.formIntersection(p0Fits)
                                        }
                                        if !(uB.joinIsEmpty || pPtr[b &* width &+ p0].fits) {
                                            validC.formIntersection(fPtr[b])
                                        }
                                        validC.formIntersection(baseCForP0.union(fbPtr[b]))
                                        while let c = validC.popLowestBit() {
                                            let sorted = TeamSlots(p0, b, c)
                                            result.append(makeLegalTeam(
                                                a: sorted.first, b: sorted.second, c: sorted.third, width: width,
                                                uPtr: uPtr, pPtr: pPtr, neutral: neutral, bestPtr: bestPtr
                                            ))
                                        }
                                    }
                                case 2:
                                    let p0 = pins[0], p1 = pins[1]
                                    let uP0 = uPtr[p0], uP1 = uPtr[p1]
                                    guard uP0.hasProfile && uP1.hasProfile else { return }
                                    var validC = availMask
                                    let carriesPP = (uP0.isCarry ? 1 : 0) &+ (uP1.isCarry ? 1 : 0)
                                    if carriesPP == 0 {
                                        validC.formIntersection(carryMask)
                                    } else if carriesPP == 2 {
                                        validC.formIntersection(nonCarryMask)
                                    }
                                    if !(uP0.joinIsEmpty || pPtr[p0 &* width &+ p1].fits) {
                                        validC.formIntersection(fPtr[p0])
                                    }
                                    if !(uP1.joinIsEmpty || pPtr[p1 &* width &+ p0].fits) {
                                        validC.formIntersection(fPtr[p1])
                                    }
                                    validC.formIntersection(joinIsEmptyMask.union(fbPtr[p0]).union(fbPtr[p1]))
                                    while let c = validC.popLowestBit() {
                                        let sorted = TeamSlots(p0, p1, c)
                                        result.append(makeLegalTeam(
                                            a: sorted.first, b: sorted.second, c: sorted.third, width: width,
                                            uPtr: uPtr, pPtr: pPtr, neutral: neutral, bestPtr: bestPtr
                                        ))
                                    }
                                case 3:
                                    let sorted = TeamSlots(pins[0], pins[1], pins[2])
                                    let a = sorted.first, b = sorted.second, c = sorted.third
                                    let uA = uPtr[a], uB = uPtr[b], uC = uPtr[c]
                                    guard uA.hasProfile && uB.hasProfile && uC.hasProfile else { return }
                                    let carries = (uA.isCarry ? 1 : 0) &+ (uB.isCarry ? 1 : 0) &+ (uC.isCarry ? 1 : 0)
                                    guard carries == 1 || carries == 2 else { return }
                                    guard uA.joinIsEmpty || pPtr[a &* width &+ b].fits || pPtr[a &* width &+ c].fits else { return }
                                    guard uB.joinIsEmpty || pPtr[b &* width &+ a].fits || pPtr[b &* width &+ c].fits else { return }
                                    guard uC.joinIsEmpty || pPtr[c &* width &+ a].fits || pPtr[c &* width &+ b].fits else { return }
                                    result.append(makeLegalTeam(
                                        a: a, b: b, c: c, width: width,
                                        uPtr: uPtr, pPtr: pPtr, neutral: neutral, bestPtr: bestPtr
                                    ))
                                default:
                                    preconditionFailure("A team has at most three slots.")
                                }
                            }
                        }
                    } else {
                        TeamSlots.forEach(pins: pins, available: available, size: 3) { slots in
                            let a = slots.first, b = slots.second, c = slots.third
                            let uA = uPtr[a], uB = uPtr[b], uC = uPtr[c]
                            guard uA.hasProfile && uB.hasProfile && uC.hasProfile else { return }
                            let carries = (uA.isCarry ? 1 : 0) &+ (uB.isCarry ? 1 : 0) &+ (uC.isCarry ? 1 : 0)
                            guard carries == 1 || carries == 2 else { return }
                            guard uA.joinIsEmpty || pPtr[a &* width &+ b].fits || pPtr[a &* width &+ c].fits else { return }
                            guard uB.joinIsEmpty || pPtr[b &* width &+ a].fits || pPtr[b &* width &+ c].fits else { return }
                            guard uC.joinIsEmpty || pPtr[c &* width &+ a].fits || pPtr[c &* width &+ b].fits else { return }
                            result.append(makeLegalTeam(
                                a: a, b: b, c: c, width: width,
                                uPtr: uPtr, pPtr: pPtr, neutral: neutral, bestPtr: bestPtr
                            ))
                        }
                    }
                }
            }
        }
    }

    @inline(__always)
    private static func pairApplied(_ consumer: FastUnit, _ effects: EffectMask) -> Int {
        guard !effects.isEmpty else { return 0 }
        let pts = min(14, effects.points)
        return consumer.dealsDamage ? consumer.scaledSynergy(pts) : pts
    }

    @inline(__always)
    private static func dedupeMasks(_ left: inout EffectMask, _ leftPartner: Int,
                                    _ right: inout EffectMask, _ rightPartner: Int, stunBurst: Bool) {
        let exclusive = stunBurst ? EffectMask.nonStackingStunBurst : EffectMask.nonStacking
        let shared = left.intersection(right).intersection(exclusive)
        guard !shared.isEmpty else { return }
        if leftPartner >= rightPartner { right.subtract(shared) } else { left.subtract(shared) }
    }

    @inline(__always)
    private static func dedupeMasksTracked(_ left: inout EffectMask, _ leftPartner: Int,
                                           _ right: inout EffectMask, _ rightPartner: Int, stunBurst: Bool) -> UInt8 {
        let exclusive = stunBurst ? EffectMask.nonStackingStunBurst : EffectMask.nonStacking
        let shared = left.intersection(right).intersection(exclusive)
        guard !shared.isEmpty else { return 0 }
        if leftPartner >= rightPartner {
            right.subtract(shared)
            return 2
        } else {
            left.subtract(shared)
            return 1
        }
    }

    @inline(__always)
    private static func computeTeamBases(
        a: Int, b: Int, c: Int, c1: Int, c2: Int,
        uA: FastUnit, uB: FastUnit, uC: FastUnit,
        ab: Pair, ac: Pair, ba: Pair, bc: Pair, ca: Pair, cb: Pair
    ) -> (fastKind: UInt8, base1: BaseLead, base2: BaseLead, maxBaseScore: Int16) {
        let firstJoined = uA.joinIsEmpty || ab.joins || ac.joins
        let secondJoined = uB.joinIsEmpty || ba.joins || bc.joins
        let thirdJoined = uC.joinIsEmpty || ca.joins || cb.joins

        var firstToSecond = firstJoined ? ab.allSupplies : ab.supplies
        var firstToThird = firstJoined ? ac.allSupplies : ac.supplies
        var secondToFirst = secondJoined ? ba.allSupplies : ba.supplies
        var secondToThird = secondJoined ? bc.allSupplies : bc.supplies
        var thirdToFirst = thirdJoined ? ca.allSupplies : ca.supplies
        var thirdToSecond = thirdJoined ? cb.allSupplies : cb.supplies

        let usesFreeze = ab.hasFreezeOrFrostbite || ac.hasFreezeOrFrostbite
            || ba.hasFreezeOrFrostbite || bc.hasFreezeOrFrostbite
            || ca.hasFreezeOrFrostbite || cb.hasFreezeOrFrostbite
            || (uA.isCarry && !uA.requires.intersection(.freezeOrFrostbite).isEmpty)
            || (uB.isCarry && !uB.requires.intersection(.freezeOrFrostbite).isEmpty)
            || (uC.isCarry && !uC.requires.intersection(.freezeOrFrostbite).isEmpty)

        if usesFreeze {
            firstToSecond.subtract(.freezeOrFrostbite)
            firstToThird.subtract(.freezeOrFrostbite)
            secondToFirst.subtract(.freezeOrFrostbite)
            secondToThird.subtract(.freezeOrFrostbite)
            thirdToFirst.subtract(.freezeOrFrostbite)
            thirdToSecond.subtract(.freezeOrFrostbite)
        }

        let dA = dedupeMasksTracked(&secondToFirst, uB.partnerStrength, &thirdToFirst, uC.partnerStrength, stunBurst: uA.isStunBurst)
        let dB = dedupeMasksTracked(&firstToSecond, uA.partnerStrength, &thirdToSecond, uC.partnerStrength, stunBurst: uB.isStunBurst)
        let dC = dedupeMasksTracked(&firstToThird, uA.partnerStrength, &secondToThird, uB.partnerStrength, stunBurst: uC.isStunBurst)

        let appAB: Int
        let appAC: Int
        let appBA: Int
        let appBC: Int
        let appCA: Int
        let appCB: Int
        if !usesFreeze && (dA | dB | dC) == 0 {
            appAB = Int(firstJoined ? ab.joinedApplied : ab.baseApplied)
            appAC = Int(firstJoined ? ac.joinedApplied : ac.baseApplied)
            appBA = Int(secondJoined ? ba.joinedApplied : ba.baseApplied)
            appBC = Int(secondJoined ? bc.joinedApplied : bc.baseApplied)
            appCA = Int(thirdJoined ? ca.joinedApplied : ca.baseApplied)
            appCB = Int(thirdJoined ? cb.joinedApplied : cb.baseApplied)
        } else {
            appAB = (!usesFreeze && dB != 1) ? Int(firstJoined ? ab.joinedApplied : ab.baseApplied) : pairApplied(uB, firstToSecond)
            appAC = (!usesFreeze && dC != 1) ? Int(firstJoined ? ac.joinedApplied : ac.baseApplied) : pairApplied(uC, firstToThird)
            appBA = (!usesFreeze && dA != 1) ? Int(secondJoined ? ba.joinedApplied : ba.baseApplied) : pairApplied(uA, secondToFirst)
            appBC = (!usesFreeze && dC != 2) ? Int(secondJoined ? bc.joinedApplied : bc.baseApplied) : pairApplied(uC, secondToThird)
            appCA = (!usesFreeze && dA != 2) ? Int(thirdJoined ? ca.joinedApplied : ca.baseApplied) : pairApplied(uA, thirdToFirst)
            appCB = (!usesFreeze && dB != 2) ? Int(thirdJoined ? cb.joinedApplied : cb.baseApplied) : pairApplied(uB, thirdToSecond)
        }

        let halfAB = (appAB &+ 1) / 2
        let halfAC = (appAC &+ 1) / 2
        let halfBA = (appBA &+ 1) / 2
        let halfBC = (appBC &+ 1) / 2
        let halfCA = (appCA &+ 1) / 2
        let halfCB = (appCB &+ 1) / 2
        let sumHalf = halfAB &+ halfAC &+ halfBA &+ halfBC &+ halfCA &+ halfCB

        var shared = sumHalf &- (uA.levelGap &+ uB.levelGap &+ uC.levelGap)
        let outA = firstToSecond.union(firstToThird)
        let outB = secondToFirst.union(secondToThird)
        let outC = thirdToFirst.union(thirdToSecond)
        if !uA.dealsDamage && !outA.isEmpty {
            shared &+= min(uA.partnerStrength, (outA.points &+ 1) / 2)
        }
        if !uB.dealsDamage && !outB.isEmpty {
            shared &+= min(uB.partnerStrength, (outB.points &+ 1) / 2)
        }
        if !uC.dealsDamage && !outC.isEmpty {
            shared &+= min(uC.partnerStrength, (outC.points &+ 1) / 2)
        }

        if uA.isAnomalySpecialty && uB.isAnomalySpecialty && uC.isAnomalySpecialty
            && (uA.suppliesRefringe || uB.suppliesRefringe || uC.suppliesRefringe) {
            shared &+= 12
        }

        let inA = secondToFirst.union(thirdToFirst)
        let inB = firstToSecond.union(thirdToSecond)
        let inC = firstToThird.union(secondToThird)
        let usefulStunners = (uA.isStunner && outA.contains(.stunWindow) ? 1 : 0)
            &+ (uB.isStunner && outB.contains(.stunWindow) ? 1 : 0)
            &+ (uC.isStunner && outC.contains(.stunWindow) ? 1 : 0)
        let usefulSupport = (uA.isSupportOrDefense && !outA.isEmpty)
            || (uB.isSupportOrDefense && !outB.isEmpty)
            || (uC.isSupportOrDefense && !outC.isEmpty)
        let onField = (uA.isOnField ? 1 : 0) &+ (uB.isOnField ? 1 : 0) &+ (uC.isOnField ? 1 : 0)
        let damageDealers = (uA.dealsDamage ? 1 : 0) &+ (uB.dealsDamage ? 1 : 0) &+ (uC.dealsDamage ? 1 : 0)
        let reactsA = ab.reacts || ac.reacts
        let reactsB = ab.reacts || bc.reacts
        let reactsC = ac.reacts || bc.reacts

        var sharedFlags: UInt16 = 0
        let hasVortexPartner = uA.isVortexPartner || uB.isVortexPartner || uC.isVortexPartner
        if hasVortexPartner {
            sharedFlags |= (1 << 7)
            if uA.suppliesVortex || uB.suppliesVortex || uC.suppliesVortex {
                sharedFlags |= (1 << 5)
                if (uA.isVortexPartner && !uA.isOffField)
                    || (uB.isVortexPartner && !uB.isOffField)
                    || (uC.isVortexPartner && !uC.isOffField) {
                    sharedFlags |= (1 << 6)
                }
            }
        }

        let bonusA = (appBA &- halfBA) &+ (appCA &- halfCA)
        let bonusB = (appAB &- halfAB) &+ (appCB &- halfCB)
        let bonusC = (appAC &- halfAC) &+ (appBC &- halfBC)

        let built1 = buildLeadBase(
            lead: c1, a: a, b: b, c: c, uA: uA, uB: uB, uC: uC,
            inA: inA, inB: inB, inC: inC,
            firstToSecond: firstToSecond, firstToThird: firstToThird,
            secondToFirst: secondToFirst, secondToThird: secondToThird,
            thirdToFirst: thirdToFirst, thirdToSecond: thirdToSecond,
            bonusA: bonusA, bonusB: bonusB, bonusC: bonusC,
            shared: shared, sharedFlags: sharedFlags,
            onField: onField, damageDealers: damageDealers,
            usefulSupport: usefulSupport, usefulStunners: usefulStunners,
            reactsA: reactsA, reactsB: reactsB, reactsC: reactsC,
            usesFreeze: usesFreeze
        )
        guard built1.ok else { return (0, .zero, .zero, .max) }
        if c2 == 0 {
            return (usesFreeze ? 3 : 1, built1.base, .zero, usesFreeze ? .max : built1.base.baseScore)
        }
        let built2 = buildLeadBase(
            lead: c2, a: a, b: b, c: c, uA: uA, uB: uB, uC: uC,
            inA: inA, inB: inB, inC: inC,
            firstToSecond: firstToSecond, firstToThird: firstToThird,
            secondToFirst: secondToFirst, secondToThird: secondToThird,
            thirdToFirst: thirdToFirst, thirdToSecond: thirdToSecond,
            bonusA: bonusA, bonusB: bonusB, bonusC: bonusC,
            shared: shared, sharedFlags: sharedFlags,
            onField: onField, damageDealers: damageDealers,
            usefulSupport: usefulSupport, usefulStunners: usefulStunners,
            reactsA: reactsA, reactsB: reactsB, reactsC: reactsC,
            usesFreeze: usesFreeze
        )
        guard built2.ok else { return (0, .zero, .zero, .max) }
        let maxB: Int16 = usesFreeze ? .max : max(built1.base.baseScore, built2.base.baseScore)
        return (usesFreeze ? 4 : 2, built1.base, built2.base, maxB)
    }

    @inline(__always)
    private static func buildLeadBase(
        lead: Int, a: Int, b: Int, c: Int,
        uA: FastUnit, uB: FastUnit, uC: FastUnit,
        inA: EffectMask, inB: EffectMask, inC: EffectMask,
        firstToSecond: EffectMask, firstToThird: EffectMask,
        secondToFirst: EffectMask, secondToThird: EffectMask,
        thirdToFirst: EffectMask, thirdToSecond: EffectMask,
        bonusA: Int, bonusB: Int, bonusC: Int,
        shared: Int, sharedFlags: UInt16,
        onField: Int, damageDealers: Int,
        usefulSupport: Bool, usefulStunners: Int,
        reactsA: Bool, reactsB: Bool, reactsC: Bool,
        usesFreeze: Bool
    ) -> (ok: Bool, base: BaseLead) {
        let leadUnit: FastUnit
        let primaryEffects: EffectMask
        var s = shared
        if lead == a {
            leadUnit = uA
            primaryEffects = inA
            s &+= bonusA
        } else if lead == b {
            leadUnit = uB
            primaryEffects = inB
            s &+= bonusB
        } else {
            leadUnit = uC
            primaryEffects = inC
            s &+= bonusC
        }
        s &+= leadUnit.carryStrength

        var flags = sharedFlags
        var pairedDamage = false
        if lead != a && uA.dealsDamage {
            flags |= (1 << 8)
            let toPrimary = (lead == b) ? firstToSecond : firstToThird
            if toPrimary.contains(.disorder) || toPrimary.contains(.vortex) || (!uA.isOnField && !toPrimary.isEmpty) {
                pairedDamage = true
            }
            let ft = (uA.isOnField && onField > 1) ? 2 : 6
            let missed = !reactsA && uA.hasReaction
            if missed { flags |= 1 }
            let pp = damageDealers == 3 ? (uA.partnerStrength &* 3 &+ 1) / 4 : uA.partnerStrength
            s &+= ft &+ (missed ? 0 : pp)
        }
        if lead != b && uB.dealsDamage {
            flags |= (1 << 9)
            let toPrimary = (lead == a) ? secondToFirst : secondToThird
            if toPrimary.contains(.disorder) || toPrimary.contains(.vortex) || (!uB.isOnField && !toPrimary.isEmpty) {
                pairedDamage = true
            }
            let ft = (uB.isOnField && onField > 1) ? 2 : 6
            let missed = !reactsB && uB.hasReaction
            if missed { flags |= 1 }
            let pp = damageDealers == 3 ? (uB.partnerStrength &* 3 &+ 1) / 4 : uB.partnerStrength
            s &+= ft &+ (missed ? 0 : pp)
        }
        if lead != c && uC.dealsDamage {
            flags |= (1 << 10)
            let toPrimary = (lead == a) ? thirdToFirst : thirdToSecond
            if toPrimary.contains(.disorder) || toPrimary.contains(.vortex) || (!uC.isOnField && !toPrimary.isEmpty) {
                pairedDamage = true
            }
            let ft = (uC.isOnField && onField > 1) ? 2 : 6
            let missed = !reactsC && uC.hasReaction
            if missed { flags |= 1 }
            let pp = damageDealers == 3 ? (uC.partnerStrength &* 3 &+ 1) / 4 : uC.partnerStrength
            s &+= ft &+ (missed ? 0 : pp)
        }

        if leadUnit.isOnField && onField == 1 {
            s &+= 6
        } else if onField > 1 {
            s &+= (onField == 3) ? -16 : -5
        }
        if !usefulSupport && usefulStunners < 2 && !pairedDamage {
            s &-= 8
        }
        let fk = leadUnit.familyKind
        let hasStun = primaryEffects.contains(.stunWindow)
        if !hasStun {
            if fk == 1 { s &-= 11 }
            else if fk == 2 { s &-= 5 }
        }
        let missing = usesFreeze
            ? leadUnit.requires.subtracting(primaryEffects).subtracting(.freezeOrFrostbite)
            : leadUnit.requires.subtracting(primaryEffects)
        if !missing.isEmpty {
            flags |= 1
            s &-= 16 &* missing.rawValue.nonzeroBitCount
        }
        if primaryEffects.contains(.disorder) { flags |= (1 << 1) }
        if hasStun { flags |= (1 << 2) }
        if fk != 0 && fk != 3 && !primaryEffects.contains(.daze) { flags |= (1 << 3) }
        if fk == 3 && !primaryEffects.contains(.buildup) { flags |= (1 << 4) }

        if s < Int(Int16.min) || s >= Int(Int16.max) {
            return (false, .zero)
        }
        return (true, BaseLead(baseScore: Int16(s), flags: flags))
    }

    @inline(__always)
    private static func applyStage(base: BaseLead, defensive: Int, mLead: Stage.Matchup, stage: Stage) -> (score: Int, graded: Int) {
        var score = Int(base.baseScore)
        let flags = base.flags
        var capped = (flags & 1) != 0
        if mLead.points > 0 {
            score &+= mLead.points
        } else if mLead.affinity == .neutral && mLead.points < 0 {
            if !(mLead.shill.rawValue > 0 || mLead.buff > 0) { capped = true }
            score &+= mLead.points
        }
        if mLead.buff != 0 { score &+= mLead.buff }
        score &+= mLead.shill.rawValue &* 8
        if stage.parries && defensive > 0 { score &+= defensive &* 2 }
        if stage.vortex {
            if (flags & (1 << 5)) != 0 {
                score &+= ((flags & (1 << 6)) != 0) ? 18 : 6
            } else if (flags & (1 << 7)) != 0 && stage.windswept {
                score &+= 4
            }
        }
        if stage.disorders && (flags & (1 << 1)) != 0 { score &+= 7 }
        if stage.stunWindows && (flags & (1 << 2)) != 0 { score &+= 6 }
        if stage.dazeSlowdown && (flags & (1 << 3)) != 0 { score &-= 8 }
        if stage.buildupSlowdown && (flags & (1 << 4)) != 0 { score &-= 9 }
        let graded = capped ? min(score, TeamScoreBreakdown.Grade.excellentMinimum - 1) : score
        return (score, graded)
    }

    @inline(__always)
    private static func hasResistedSecondary(_ flags: UInt16, slots: TeamSlots, mPtr: UnsafePointer<Stage.Matchup>) -> Bool {
        let risk = flags & 0x700
        if risk == 0 { return false }
        if (risk & (1 << 8)) != 0 && mPtr[slots.first].affinity == .resistance { return true }
        if (risk & (1 << 9)) != 0 && mPtr[slots.second].affinity == .resistance { return true }
        if (risk & (1 << 10)) != 0 && mPtr[slots.third].affinity == .resistance { return true }
        return false
    }

    /// Evaluates strict-legal teams in `legalTeams` against `stage`, emitting only candidates whose `graded` score
    /// meets the sliding window (`roomMax - margin`) or fixed floor (`minGraded`). Returns exact `(fullCount, maxGraded)`.
    /// When `margin` is nil, `minGraded` is used as a fixed threshold (`Int.min` emits all strict-legal teams).
    func scoreStrictLegal(
        _ legalTeams: [LegalTeam],
        against stage: Stage,
        slidingMargin: Int? = nil,
        minGraded: Int = Int.min,
        _ emit: (TeamSlots, RosterMask, Int, Int, Int16, Int) -> Void
    ) -> (fullCount: Int, maxGraded: Int) {
        let minDef = stage.minimumDefensiveAssists
        let fullSuppressed = stage.suppressedEffects == .freezeOrFrostbite
        let maxBonus = stage.maxBonus
        let emitBitmask = canUseBitmask
        var fullCount = 0
        var roomMax = Int.min
        var cutoff = minGraded

        fastUnits.withUnsafeBufferPointer { uBuf in
            stage.matchups.withUnsafeBufferPointer { mBuf in
                guard let uPtr = uBuf.baseAddress, let mPtr = mBuf.baseAddress else { return }
                for team in legalTeams {
                    if Int(team.defensive) < minDef { continue }
                    let rawKind = team.fastKind
                    let kind: UInt8 = if rawKind == 3 {
                        fullSuppressed ? 1 : 0
                    } else if rawKind == 4 {
                        fullSuppressed ? 2 : 0
                    } else {
                        rawKind
                    }

                    if kind == 1 {
                        let c1 = Int(team.carry1)
                        let m1 = mPtr[c1]
                        if m1.shill == .stronglyOpposes || m1.affinity == .resistance { continue }
                        fullCount &+= 1
                        if cutoff <= roomMax && team.maxBaseScore != .max && Int(team.maxBaseScore) &+ maxBonus < cutoff {
                            continue
                        }
                        let upper = Self.applyStage(base: team.base1, defensive: Int(team.defensive), mLead: m1, stage: stage)
                        let score: Int
                        let graded: Int
                        let primary: Int
                        if !Self.hasResistedSecondary(team.base1.flags, slots: team.slots, mPtr: mPtr) {
                            score = upper.score; graded = upper.graded; primary = c1
                        } else {
                            if upper.graded < cutoff { continue }
                            let eval = evaluateFast(team.slots, against: stage, strictOnly: true, lead: nil)
                            score = eval.score; graded = eval.graded; primary = eval.primary
                        }
                        if graded > roomMax {
                            roomMax = graded
                            if let slidingMargin {
                                let nextCut = roomMax &- slidingMargin
                                if nextCut > cutoff { cutoff = nextCut }
                            }
                        }
                        if graded < cutoff { continue }
                        let s = team.slots
                        let rA = (uPtr[s.first].dealsDamage && mPtr[s.first].affinity == .resistance) ? 0 : uPtr[s.first].rank
                        let rB = (uPtr[s.second].dealsDamage && mPtr[s.second].affinity == .resistance) ? 0 : uPtr[s.second].rank
                        let rC = (uPtr[s.third].dealsDamage && mPtr[s.third].affinity == .resistance) ? 0 : uPtr[s.third].rank
                        let mask: RosterMask = emitBitmask ? RosterMask.of(s) : .empty
                        emit(s, mask, graded, score, Int16(rA &+ rB &+ rC), primary)
                    } else if kind == 2 {
                        let c1 = Int(team.carry1)
                        let c2 = Int(team.carry2)
                        let m1 = mPtr[c1]
                        let m2 = mPtr[c2]
                        if m1.shill == .stronglyOpposes || m2.shill == .stronglyOpposes { continue }
                        let r1Res = m1.affinity == .resistance
                        let r2Res = m2.affinity == .resistance
                        if r1Res && r2Res { continue }
                        fullCount &+= 1
                        if cutoff <= roomMax && team.maxBaseScore != .max && Int(team.maxBaseScore) &+ maxBonus < cutoff {
                            continue
                        }
                        let score: Int
                        let graded: Int
                        let primary: Int
                        if !r1Res && !r2Res && !Self.hasResistedSecondary(team.base1.flags, slots: team.slots, mPtr: mPtr) {
                            let q1 = uPtr[c1].carryStrength &+ m1.points &+ m1.buff &+ (m1.shill.rawValue &* 8)
                            let q2 = uPtr[c2].carryStrength &+ m2.points &+ m2.buff &+ (m2.shill.rawValue &* 8)
                            let res1 = Self.applyStage(base: team.base1, defensive: Int(team.defensive), mLead: m1, stage: stage)
                            let res2 = Self.applyStage(base: team.base2, defensive: Int(team.defensive), mLead: m2, stage: stage)
                            if q2 > q1 {
                                if res1.score > res2.score && res1.graded >= res2.graded {
                                    score = res1.score; graded = res1.graded; primary = c1
                                } else {
                                    score = res2.score; graded = res2.graded; primary = c2
                                }
                            } else {
                                if res2.score > res1.score && res2.graded >= res1.graded {
                                    score = res2.score; graded = res2.graded; primary = c2
                                } else {
                                    score = res1.score; graded = res1.graded; primary = c1
                                }
                            }
                        } else {
                            // At least one non-lead damage dealer is resisted: the unresisted carry's BaseLead is an exact upper bound.
                            if r2Res {
                                let upper = Self.applyStage(base: team.base1, defensive: Int(team.defensive), mLead: m1, stage: stage)
                                if upper.graded < cutoff { continue }
                            } else if r1Res {
                                let upper = Self.applyStage(base: team.base2, defensive: Int(team.defensive), mLead: m2, stage: stage)
                                if upper.graded < cutoff { continue }
                            } else {
                                let u1 = Self.applyStage(base: team.base1, defensive: Int(team.defensive), mLead: m1, stage: stage).graded
                                let u2 = Self.applyStage(base: team.base2, defensive: Int(team.defensive), mLead: m2, stage: stage).graded
                                if max(u1, u2) < cutoff { continue }
                            }
                            let eval = evaluateFast(team.slots, against: stage, strictOnly: true, lead: nil)
                            score = eval.score; graded = eval.graded; primary = eval.primary
                        }
                        if graded > roomMax {
                            roomMax = graded
                            if let slidingMargin {
                                let nextCut = roomMax &- slidingMargin
                                if nextCut > cutoff { cutoff = nextCut }
                            }
                        }
                        if graded < cutoff { continue }
                        let s = team.slots
                        let rA = (uPtr[s.first].dealsDamage && mPtr[s.first].affinity == .resistance) ? 0 : uPtr[s.first].rank
                        let rB = (uPtr[s.second].dealsDamage && mPtr[s.second].affinity == .resistance) ? 0 : uPtr[s.second].rank
                        let rC = (uPtr[s.third].dealsDamage && mPtr[s.third].affinity == .resistance) ? 0 : uPtr[s.third].rank
                        let mask: RosterMask = emitBitmask ? RosterMask.of(s) : .empty
                        emit(s, mask, graded, score, Int16(rA &+ rB &+ rC), primary)
                    } else {
                        let c1 = Int(team.carry1)
                        if c1 != 0 {
                            let c2 = Int(team.carry2)
                            if c2 == 0 {
                                let m1 = mPtr[c1]
                                if m1.shill == .stronglyOpposes || m1.affinity == .resistance { continue }
                            } else {
                                let m1 = mPtr[c1]
                                let m2 = mPtr[c2]
                                if m1.shill == .stronglyOpposes || m2.shill == .stronglyOpposes { continue }
                                if m1.affinity == .resistance && m2.affinity == .resistance { continue }
                            }
                        }
                        let eval = evaluateFast(team.slots, against: stage, strictOnly: true, lead: nil)
                        if eval.violations != 0 { continue }
                        fullCount &+= 1
                        let graded = eval.graded
                        if graded > roomMax {
                            roomMax = graded
                            if let slidingMargin {
                                let nextCut = roomMax &- slidingMargin
                                if nextCut > cutoff { cutoff = nextCut }
                            }
                        }
                        if graded < cutoff { continue }
                        let s = team.slots
                        let rA = (uPtr[s.first].dealsDamage && mPtr[s.first].affinity == .resistance) ? 0 : uPtr[s.first].rank
                        let rB = (uPtr[s.second].dealsDamage && mPtr[s.second].affinity == .resistance) ? 0 : uPtr[s.second].rank
                        let rC = (uPtr[s.third].dealsDamage && mPtr[s.third].affinity == .resistance) ? 0 : uPtr[s.third].rank
                        let mask: RosterMask = emitBitmask ? RosterMask.of(s) : .empty
                        emit(s, mask, graded, eval.score, Int16(rA &+ rB &+ rC), eval.primary)
                    }
                }
            }
        }
        return (fullCount, roomMax)
    }

    /// Finds the highest strict-legal graded score against `stage` in `legalTeams` (sorted by `maxBaseScore` descending).
    func bestStrictScore(
        against stage: Stage,
        in legalTeams: [LegalTeam],
        stopAt: Int = TeamScoreBreakdown.Grade.excellentMinimum
    ) -> Int? {
        let minDef = stage.minimumDefensiveAssists
        let maxBonus = stage.maxBonus
        let fullSuppressed = stage.suppressedEffects == .freezeOrFrostbite
        var best: Int?
        fastUnits.withUnsafeBufferPointer { uBuf in
            stage.matchups.withUnsafeBufferPointer { mBuf in
                guard let uPtr = uBuf.baseAddress, let mPtr = mBuf.baseAddress else { return }
                for team in legalTeams {
                    if let current = best, team.maxBaseScore != .max, Int(team.maxBaseScore) &+ maxBonus <= current {
                        break
                    }
                    if Int(team.defensive) < minDef { continue }
                    let rawKind = team.fastKind
                    let kind: UInt8 = if rawKind == 3 {
                        fullSuppressed ? 1 : 0
                    } else if rawKind == 4 {
                        fullSuppressed ? 2 : 0
                    } else {
                        rawKind
                    }
                    let graded: Int
                    if kind == 1 {
                        let c1 = Int(team.carry1)
                        let m1 = mPtr[c1]
                        if m1.shill == .stronglyOpposes || m1.affinity == .resistance { continue }
                        let upper = Self.applyStage(base: team.base1, defensive: Int(team.defensive), mLead: m1, stage: stage).graded
                        if !Self.hasResistedSecondary(team.base1.flags, slots: team.slots, mPtr: mPtr) {
                            graded = upper
                        } else {
                            if let current = best, upper <= current { continue }
                            let eval = evaluateFast(team.slots, against: stage, strictOnly: true, lead: nil)
                            graded = eval.graded
                        }
                    } else if kind == 2 {
                        let c1 = Int(team.carry1)
                        let c2 = Int(team.carry2)
                        let m1 = mPtr[c1]
                        let m2 = mPtr[c2]
                        if m1.shill == .stronglyOpposes || m2.shill == .stronglyOpposes { continue }
                        let r1Res = m1.affinity == .resistance
                        let r2Res = m2.affinity == .resistance
                        if r1Res && r2Res { continue }
                        if !r1Res && !r2Res && !Self.hasResistedSecondary(team.base1.flags, slots: team.slots, mPtr: mPtr) {
                            let q1 = uPtr[c1].carryStrength &+ m1.points &+ m1.buff &+ (m1.shill.rawValue &* 8)
                            let q2 = uPtr[c2].carryStrength &+ m2.points &+ m2.buff &+ (m2.shill.rawValue &* 8)
                            let res1 = Self.applyStage(base: team.base1, defensive: Int(team.defensive), mLead: m1, stage: stage)
                            let res2 = Self.applyStage(base: team.base2, defensive: Int(team.defensive), mLead: m2, stage: stage)
                            if q2 > q1 {
                                graded = (res1.score > res2.score && res1.graded >= res2.graded) ? res1.graded : res2.graded
                            } else {
                                graded = (res2.score > res1.score && res2.graded >= res1.graded) ? res2.graded : res1.graded
                            }
                        } else {
                            if let current = best {
                                if r2Res {
                                    if Self.applyStage(base: team.base1, defensive: Int(team.defensive), mLead: m1, stage: stage).graded <= current { continue }
                                } else if r1Res {
                                    if Self.applyStage(base: team.base2, defensive: Int(team.defensive), mLead: m2, stage: stage).graded <= current { continue }
                                } else {
                                    let u1 = Self.applyStage(base: team.base1, defensive: Int(team.defensive), mLead: m1, stage: stage).graded
                                    let u2 = Self.applyStage(base: team.base2, defensive: Int(team.defensive), mLead: m2, stage: stage).graded
                                    if max(u1, u2) <= current { continue }
                                }
                            }
                            let eval = evaluateFast(team.slots, against: stage, strictOnly: true, lead: nil)
                            graded = eval.graded
                        }
                    } else {
                        let c1 = Int(team.carry1)
                        if c1 != 0 {
                            let c2 = Int(team.carry2)
                            if c2 == 0 {
                                let m1 = mPtr[c1]
                                if m1.shill == .stronglyOpposes || m1.affinity == .resistance { continue }
                            } else {
                                let m1 = mPtr[c1]
                                let m2 = mPtr[c2]
                                if m1.shill == .stronglyOpposes || m2.shill == .stronglyOpposes { continue }
                                if m1.affinity == .resistance && m2.affinity == .resistance { continue }
                            }
                        }
                        let eval = evaluateFast(team.slots, against: stage, strictOnly: true, lead: nil)
                        if eval.violations != 0 { continue }
                        graded = eval.graded
                    }
                    if let current = best {
                        if graded > current { best = graded }
                    } else {
                        best = graded
                    }
                    if graded >= stopAt { break }
                }
            }
        }
        return best
    }

    func archetype(at index: Int) -> AgentCombatProfile.Archetype? { units[index].archetype }

    /// Combined tier of a team, without the damage dealers the boss resists.
    func tier(of team: TeamSlots, against stage: Stage) -> Int16 {
        func rank(_ index: Int) -> Int {
            let unit = fastUnits[index]
            return unit.dealsDamage && stage.matchups[index].affinity == .resistance ? 0 : unit.rank
        }
        return Int16(rank(team.first) + rank(team.second) + rank(team.third))
    }

    func deploymentOrder(_ team: TeamSlots, against stage: Stage) -> [Int] {
        var order = team.members
        guard order.count == 3, let position = order.firstIndex(where: { units[$0].agent?.attribute == .lumiflux }) else {
            return order
        }
        let next = (position + 1) % order.count
        let other = (position + 2) % order.count
        if stage.matchups[order[other]].points > stage.matchups[order[next]].points {
            order.swapAt(next, other)
        }
        return order
    }

    func breakdown(_ team: TeamSlots, against stage: Stage, mode: TeamScoringMode, deployment: [Int]? = nil) -> TeamScoreBreakdown {
        let result = evaluate(team, against: stage, explain: true, deployment: deployment)
        let legality: TeamScoreBreakdown.Legality = result.violations == 0 ? .legal : mode == .strict ? .disqualified : .lenient
        return TeamScoreBreakdown(score: result.score, grade: legality == .disqualified ? .weak : .init(score: result.graded),
                                  legality: legality, primaryCarry: units[result.primary].id,
                                  archetype: archetype(at: result.primary), reasons: result.reasons ?? [])
    }

    /// Pass a lead to score the team around that carry. Otherwise the carry the team supports best leads.
    func evaluate(_ team: TeamSlots, against stage: Stage, explain: Bool = false,
                  strictOnly: Bool = false, deployment: [Int]? = nil, lead: Int? = nil) -> Evaluation {
        if !explain && deployment == nil {
            return evaluateFast(team, against: stage, strictOnly: strictOnly, lead: lead)
        }
        let a = team.first
        let b = team.second
        let c = team.third
        let width = units.count
        let ab = pairs[a * width + b]
        let ac = pairs[a * width + c]
        let ba = pairs[b * width + a]
        let bc = pairs[b * width + c]
        let ca = pairs[c * width + a]
        let cb = pairs[c * width + b]
        let first = units[a]
        let second = units[b]
        let third = units[c]
        func matchup(for index: Int) -> Stage.Matchup {
            let base = stage.matchups[index]
            guard units[index].agent?.attribute == .lumiflux else { return base }
            let order = deployment ?? deploymentOrder(team, against: stage)
            guard order.count > 1, let position = order.firstIndex(of: index) else { return base }
            let next = stage.matchups[order[(position + 1) % order.count]]
            return .init(shill: base.shill, affinity: next.affinity, points: next.points, buff: next.buff)
        }
        let firstJoined = first.profile.join.isEmpty || ab.joins || ac.joins
        let secondJoined = second.profile.join.isEmpty || ba.joins || bc.joins
        let thirdJoined = third.profile.join.isEmpty || ca.joins || cb.joins
        let filled = (a == 0 ? 0 : 1) + (b == 0 ? 0 : 1) + (c == 0 ? 0 : 1)
        var result = Evaluation(reasons: explain ? [] : nil)
        var carries = 0
        var damageDealers = 0
        var primaryQuality = (eligible: -1, points: Int.min)
        var defensive = 0
        var onField = 0

        if filled < 3 {
            result.add(-16 * (3 - filled), .incompleteTeam, "Only \(filled) of three team slots are filled.", violation: true)
        }
        for (index, fits) in [(a, firstJoined || ab.fits || ac.fits), (b, secondJoined || ba.fits || bc.fits),
                              (c, thirdJoined || ca.fits || cb.fits)] where index != 0 {
            let unit = units[index]
            if !unit.hasProfile {
                result.add(-16, .unprofiledAgent, "\(unit.name) is missing a combat profile.",
                           consumer: unit.id, violation: true)
            }
            if !fits {
                result.add(-24, .inactiveAdditionalAbility, "\(unit.name)'s Additional Ability is inactive.",
                           consumer: unit.id, violation: true)
            }
            if let id = unit.id, let lvl = levels[id] {
                let gap = readyLevel - lvl
                if gap > 0 {
                    result.add(-gap, .underleveled, "\(unit.name) is level \(lvl), \(gap) below your strongest agents.",
                               consumer: unit.id)
                }
            }
            if unit.profile.assist == .defensive { defensive += 1 }
            if unit.profile.fieldTime == .onField { onField += 1 }
            if unit.profile.role.dealsDamage { damageDealers += 1 }
            guard unit.profile.role == .carry else { continue }
            carries += 1
            let matchup = matchup(for: index)
            if matchup.shill == .stronglyOpposes {
                result.add(-36, .antiArchetype, "The boss strongly counters \(unit.name)'s archetype.",
                           consumer: unit.id, violation: true)
            }
            let quality = (eligible: matchup.affinity == .resistance ? 0 : 1,
                           points: unit.strength.carry + matchup.points + matchup.buff + Self.shillPoints(matchup.shill))
            if lead.map({ $0 == index }) ?? (quality > primaryQuality) {
                primaryQuality = quality
                result.primary = index
            }
        }
        let primaryMatchup = matchup(for: result.primary)
        let resistedPrimary = primaryMatchup.affinity == .resistance
        if resistedPrimary { result.violations += 1 }
        if carries == 0 {
            result.add(-42, .missingCarry, "The team needs a primary damage dealer.", violation: true)
        }
        if carries == 3 {
            result.add(-30, .threeCarries, "Three primary carries leave no room for an enabler.", violation: true)
        }
        if defensive < stage.minimumDefensiveAssists {
            result.add(-20 * (stage.minimumDefensiveAssists - defensive), .defensiveAssistShortfall,
                       "The team has \(defensive) defensive assists and the matchup calls for \(stage.minimumDefensiveAssists).",
                       violation: true)
        }
        if strictOnly && result.violations != 0 { return result }

        let primary = units[result.primary]
        if result.primary != 0 {
            result.add(primary.strength.carry, .primaryCarry, "\(primary.name) leads the damage.", consumer: primary.id)
            let matchup = primaryMatchup
            if matchup.points > 0 {
                result.add(matchup.points, .elementWeakness, "\(primary.name) hits an elemental weakness.", consumer: primary.id)
            } else if matchup.affinity == .neutral && matchup.points < 0 {
                // Excellent needs the boss's weakness, an archetype the stage favors, or a stage buff to the attribute.
                let favored = matchup.shill.rawValue > 0 || matchup.buff > 0
                if !favored { result.ceiling = TeamScoreBreakdown.Grade.excellentMinimum - 1 }
                result.add(matchup.points, .offElement, favored
                           ? "\(primary.name) is off-element." : "\(primary.name) is off-element, so the team tops out at Great.",
                           consumer: primary.id)
            }
            if matchup.buff != 0 {
                result.add(matchup.buff, .attributeBuff, "The stage buff boosts \(primary.name)'s attribute.", consumer: primary.id)
            }
            let shillPoints = Self.shillPoints(matchup.shill)
            if shillPoints != 0 && matchup.shill != .stronglyOpposes {
                result.add(shillPoints, .archetypeMatchup, shillPoints > 0
                           ? "The matchup favors \(primary.name)'s archetype."
                           : "The matchup works against \(primary.name)'s archetype.", consumer: primary.id)
            }
        }

        var firstToSecond = effects(ab, joined: firstJoined, stage: stage)
        var firstToThird = effects(ac, joined: firstJoined, stage: stage)
        var secondToFirst = effects(ba, joined: secondJoined, stage: stage)
        var secondToThird = effects(bc, joined: secondJoined, stage: stage)
        var thirdToFirst = effects(ca, joined: thirdJoined, stage: stage)
        var thirdToSecond = effects(cb, joined: thirdJoined, stage: stage)
        let firstResistedSecondary = a != result.primary && first.profile.role.dealsDamage && matchup(for: a).affinity == .resistance
        let secondResistedSecondary = b != result.primary && second.profile.role.dealsDamage && matchup(for: b).affinity == .resistance
        let thirdResistedSecondary = c != result.primary && third.profile.role.dealsDamage && matchup(for: c).affinity == .resistance
        if firstResistedSecondary {
            secondToFirst.formIntersection(.resistedSecondaryEffects)
            thirdToFirst.formIntersection(.resistedSecondaryEffects)
        }
        if secondResistedSecondary {
            firstToSecond.formIntersection(.resistedSecondaryEffects)
            thirdToSecond.formIntersection(.resistedSecondaryEffects)
        }
        if thirdResistedSecondary {
            firstToThird.formIntersection(.resistedSecondaryEffects)
            secondToThird.formIntersection(.resistedSecondaryEffects)
        }
        creditOnce(&secondToFirst, from: second, &thirdToFirst, from: third, to: first)
        creditOnce(&firstToSecond, from: first, &thirdToSecond, from: third, to: second)
        creditOnce(&firstToThird, from: first, &secondToThird, from: second, to: third)

        credit(first, against: second, effects: firstToSecond, and: third, effects: firstToThird, primary: primary.id, result: &result)
        credit(second, against: first, effects: secondToFirst, and: third, effects: secondToThird, primary: primary.id, result: &result)
        credit(third, against: first, effects: thirdToFirst, and: second, effects: thirdToSecond, primary: primary.id, result: &result)

        var primaryEffects: EffectMask = []
        var usefulStunners = 0
        var usefulSupport = false
        var pairedDamage = false
        for (index, incoming, outgoing, reacts) in [
            (a, secondToFirst.union(thirdToFirst), firstToSecond.union(firstToThird), ab.reacts || ac.reacts),
            (b, firstToSecond.union(thirdToSecond), secondToFirst.union(secondToThird), ab.reacts || bc.reacts),
            (c, firstToThird.union(secondToThird), thirdToFirst.union(thirdToSecond), ac.reacts || bc.reacts),
        ] where index != 0 {
            let unit = units[index]
            if unit.profile.role == .stunner && outgoing.contains(.stunWindow) { usefulStunners += 1 }
            if (unit.profile.role == .support || unit.profile.role == .defense) && !outgoing.isEmpty {
                usefulSupport = true
            }
            if index == result.primary {
                primaryEffects = incoming
            } else if unit.profile.role.dealsDamage {
                let toPrimary = switch index {
                case a: result.primary == b ? firstToSecond : firstToThird
                case b: result.primary == a ? secondToFirst : secondToThird
                default: result.primary == a ? thirdToFirst : thirdToSecond
                }
                let usefulPair = toPrimary.contains(.disorder) || toPrimary.contains(.of(.vortex))
                    || (unit.profile.fieldTime != .onField && !toPrimary.isEmpty)
                pairedDamage = pairedDamage || usefulPair
                let fieldTimePoints = unit.profile.fieldTime == .onField && onField > 1 ? 2 : 6
                let missed = reacts ? nil : unit.reaction
                if missed != nil { result.ceiling = TeamScoreBreakdown.Grade.excellentMinimum - 1 }
                let partnerPoints = damageDealers == 3 ? (unit.strength.partner * 3 + 1) / 4 : unit.strength.partner
                let points = fieldTimePoints + (missed == nil ? partnerPoints : 0)
                result.add(points, .secondaryCarry, missed.map {
                    "\(unit.name) has no Anomaly teammate to trigger \($0.rawValue) with, so the team tops out at Great."
                } ?? "\(unit.name) adds secondary damage.", consumer: unit.id)
                if matchup(for: index).affinity == .resistance {
                    result.add(-points, .resistedCarry, "The boss resists \(unit.name)'s secondary damage.", consumer: unit.id)
                }
            }
        }
        if primary.profile.fieldTime == .onField && onField == 1 {
            result.add(6, .soloFieldTime, "\(primary.name) gets the field time they need.", consumer: primary.id)
        } else if onField > 1 {
            result.add(onField == 3 ? -16 : -5, .fieldTimeCompetition, "\(onField) agents compete for sustained field time.")
        }
        if !usefulSupport && usefulStunners < 2 && !pairedDamage {
            result.add(-8, .supportless, "The team lacks usable support or a complementary pairing.")
        }
        let family = primary.archetype?.family
        if !primaryEffects.contains(.stunWindow) {
            if family == .attack {
                result.add(-11, .stunnerless, "The Attack carry has no teammate setting up stun windows.", consumer: primary.id)
            } else if family == .rupture {
                result.add(-5, .stunnerless, "The Rupture carry has no teammate setting up stun windows.", consumer: primary.id)
            }
        }
        let missing = primary.requires.subtracting(primaryEffects).subtracting(stage.suppressedEffects)
        if !missing.isEmpty {
            result.ceiling = min(result.ceiling, TeamScoreBreakdown.Grade.excellentMinimum - 1)
            result.add(-16 * missing.effects.count, .missingEnabler,
                       "No teammate supplies the \(missing.effects.map(\.rawValue).joined(separator: ", ")) \(primary.name)'s kit is built on.",
                       consumer: primary.id, effects: missing)
        }
        if stage.parries && defensive > 0 {
            result.add(defensive * 2, .bossOpening, "\(defensive) defensive assists can exploit the boss's parry openings.")
        }
        let party = [first, second, third]
        if let refringer = party.first(where: { $0.profile.supplies.contains(.refringe) }),
           party.allSatisfy({ $0.agent?.specialty == .anomaly }) {
            result.add(12, .synergy, "Three Anomaly agents maximize \(refringer.name)'s Refringe and squad ATK bonuses.",
                       supplier: refringer.id, effects: .of(.refringe))
        }
        if stage.vortex {
            let partners = party.filter { $0.agent?.specialty == .anomaly && $0.agent?.attribute != .wind
                && $0.agent?.attribute != .lumiflux }
            if !partners.isEmpty && party.contains(where: { $0.profile.supplies.contains(.vortex) }) {
                let hasDriver = partners.contains { $0.profile.fieldTime != .offField }
                result.add(hasDriver ? 18 : 6, .bossOpening, "Wind and a second Anomaly can repeatedly trigger Vortex.")
            } else if !partners.isEmpty && stage.windswept {
                result.add(4, .bossOpening, "Anomaly can trigger Vortex during the boss's Windswept state.")
            }
        }
        if stage.disorders && primaryEffects.contains(.disorder) {
            result.add(7, .bossOpening, "The damage pair can exploit the boss's Disorder opening.")
        }
        if stage.stunWindows && primaryEffects.contains(.stunWindow) {
            result.add(6, .bossOpening, "The team can exploit the boss's stun windows.")
        }
        if stage.dazeSlowdown && family != nil && family != .anomaly {
            if primaryEffects.contains(.daze) {
                result.add(0, .bossDebuffMitigated, "A teammate's Daze offsets the boss's slowdown.")
            } else {
                result.add(-8, .bossDebuff, "The boss slows Daze and the team has no counter.")
            }
        }
        if stage.buildupSlowdown && family == .anomaly {
            if primaryEffects.contains(.buildup) {
                result.add(0, .bossDebuffMitigated, "A teammate's Anomaly Buildup buff offsets the boss's slowdown.")
            } else {
                result.add(-9, .bossDebuff, "The boss slows Anomaly Buildup and the team has no counter.")
            }
        }
        if resistedPrimary {
            let cap = primaryMatchup.shill.rawValue > 0
                ? TeamScoreBreakdown.Grade.excellentMinimum - 1
                : TeamScoreBreakdown.Grade.goodMinimum - 1
            let deduction = min(primaryMatchup.points, cap - result.score)
            result.add(deduction, .resistedCarry, "The boss resists \(primary.name)'s attribute.", consumer: primary.id)
        }
        guard lead == nil, carries > 1 else { return result }
        // The strongest carry leads by default. Another one takes over when the team scores higher around them.
        for rival in [a, b, c] where rival != result.primary && units[rival].profile.role == .carry
            && (matchup(for: rival).affinity == .resistance) == resistedPrimary {
            let alternative = evaluate(team, against: stage, explain: explain, deployment: deployment, lead: rival)
            if alternative.score > result.score && alternative.graded >= result.graded { result = alternative }
        }
        return result
    }

    @inline(__always)
    private static func checkMemberFast(
        _ index: Int, _ unit: FastUnit, _ fits: Bool, _ matchup: Stage.Matchup, _ lead: Int?,
        score: inout Int, violations: inout Int, defensive: inout Int, onField: inout Int,
        damageDealers: inout Int, carries: inout Int, primaryEligible: inout Int,
        primaryPoints: inout Int, primaryIdx: inout Int
    ) {
        guard index != 0 else { return }
        if !unit.hasProfile {
            score &-= 16
            violations &+= 1
        }
        if !fits {
            score &-= 24
            violations &+= 1
        }
        if unit.levelGap > 0 {
            score &-= unit.levelGap
        }
        if unit.isDefensive { defensive &+= 1 }
        if unit.isOnField { onField &+= 1 }
        if unit.dealsDamage { damageDealers &+= 1 }
        guard unit.isCarry else { return }
        carries &+= 1
        if matchup.shill == .stronglyOpposes {
            score &-= 36
            violations &+= 1
        }
        let eligible = matchup.affinity == .resistance ? 0 : 1
        let pts = unit.carryStrength &+ matchup.points &+ matchup.buff &+ shillPoints(matchup.shill)
        let takesLead: Bool
        if let lead {
            takesLead = lead == index
        } else {
            takesLead = eligible > primaryEligible || (eligible == primaryEligible && pts > primaryPoints)
        }
        if takesLead {
            primaryEligible = eligible
            primaryPoints = pts
            primaryIdx = index
        }
    }

    @inline(__always)
    private static func creditSupplierFast(
        _ supplier: FastUnit, _ primaryIdx: Int,
        _ idx1: Int, _ u1: FastUnit, _ e1: EffectMask,
        _ idx2: Int, _ u2: FastUnit, _ e2: EffectMask,
        score: inout Int
    ) {
        if !e1.isEmpty {
            let applied = pairApplied(u1, e1)
            score &+= (idx1 == primaryIdx) ? applied : ((applied &+ 1) / 2)
        }
        if !e2.isEmpty {
            let applied = pairApplied(u2, e2)
            score &+= (idx2 == primaryIdx) ? applied : ((applied &+ 1) / 2)
        }
        if !supplier.dealsDamage {
            let used = e1.union(e2)
            if !used.isEmpty {
                let quality = min(supplier.partnerStrength, (used.points &+ 1) / 2)
                if quality > 0 { score &+= quality }
            }
        }
    }

    @inline(__always)
    private static func evalRoleFast(
        _ idx: Int, _ unit: FastUnit, _ primaryIdx: Int, _ onField: Int, _ damageDealers: Int,
        _ incoming: EffectMask, _ outgoing: EffectMask, _ reacts: Bool, _ toPrimary: EffectMask,
        _ matchup: Stage.Matchup,
        score: inout Int, ceiling: inout Int, primaryEffects: inout EffectMask,
        usefulStunners: inout Int, usefulSupport: inout Bool, pairedDamage: inout Bool
    ) {
        guard idx != 0 else { return }
        if unit.isStunner && outgoing.contains(.stunWindow) { usefulStunners &+= 1 }
        if unit.isSupportOrDefense && !outgoing.isEmpty { usefulSupport = true }
        if idx == primaryIdx {
            primaryEffects = incoming
        } else if unit.dealsDamage {
            let usefulPair = toPrimary.contains(.disorder) || toPrimary.contains(.vortex)
                || (!unit.isOnField && !toPrimary.isEmpty)
            pairedDamage = pairedDamage || usefulPair
            let fieldTimePoints = (unit.isOnField && onField > 1) ? 2 : 6
            let missed = !reacts && unit.hasReaction
            if missed { ceiling = TeamScoreBreakdown.Grade.excellentMinimum - 1 }
            let partnerPoints = damageDealers == 3 ? (unit.partnerStrength &* 3 &+ 1) / 4 : unit.partnerStrength
            let points = fieldTimePoints &+ (missed ? 0 : partnerPoints)
            score &+= points
            if matchup.affinity == .resistance { score &-= points }
        }
    }

    /// Allocation-free, ARC-free, exclusivity-check-free fast path for `evaluate(..., explain: false, deployment: nil)`.
    /// Mirrors `evaluate` rule-for-rule so scores, violations, primary carry, and ceiling match identically.
    private func evaluateFast(_ team: TeamSlots, against stage: Stage, strictOnly: Bool, lead: Int?) -> Evaluation {
        let a = team.first
        let b = team.second
        let c = team.third
        let width = fastUnits.count
        let ab = pairs[a &* width &+ b]
        let ac = pairs[a &* width &+ c]
        let ba = pairs[b &* width &+ a]
        let bc = pairs[b &* width &+ c]
        let ca = pairs[c &* width &+ a]
        let cb = pairs[c &* width &+ b]
        let first = fastUnits[a]
        let second = fastUnits[b]
        let third = fastUnits[c]

        let hasLumiflux = first.isLumiflux || second.isLumiflux || third.isLumiflux
        let mA: Stage.Matchup
        let mB: Stage.Matchup
        let mC: Stage.Matchup
        if !hasLumiflux {
            mA = stage.matchups[a]
            mB = stage.matchups[b]
            mC = stage.matchups[c]
        } else {
            var o0 = 0, o1 = 0, o2 = 0, oCount = 0
            if a != 0 { o0 = a; oCount = 1 }
            if b != 0 {
                if oCount == 0 { o0 = b } else { o1 = b }
                oCount &+= 1
            }
            if c != 0 {
                if oCount == 0 { o0 = c } else if oCount == 1 { o1 = c } else { o2 = c }
                oCount &+= 1
            }
            if oCount == 3 {
                let pos = fastUnits[o0].isLumiflux ? 0 : (fastUnits[o1].isLumiflux ? 1 : 2)
                if pos == 0 {
                    if stage.matchups[o2].points > stage.matchups[o1].points { swap(&o1, &o2) }
                } else if pos == 1 {
                    if stage.matchups[o0].points > stage.matchups[o2].points { swap(&o2, &o0) }
                } else {
                    if stage.matchups[o1].points > stage.matchups[o0].points { swap(&o0, &o1) }
                }
            }
            let baseA = stage.matchups[a]
            if first.isLumiflux && oCount > 1 {
                let nextIdx = (a == o0) ? o1 : ((a == o1) ? (oCount == 3 ? o2 : o0) : o0)
                let next = stage.matchups[nextIdx]
                mA = .init(shill: baseA.shill, affinity: next.affinity, points: next.points, buff: next.buff)
            } else { mA = baseA }
            let baseB = stage.matchups[b]
            if second.isLumiflux && oCount > 1 {
                let nextIdx = (b == o0) ? o1 : ((b == o1) ? (oCount == 3 ? o2 : o0) : o0)
                let next = stage.matchups[nextIdx]
                mB = .init(shill: baseB.shill, affinity: next.affinity, points: next.points, buff: next.buff)
            } else { mB = baseB }
            let baseC = stage.matchups[c]
            if third.isLumiflux && oCount > 1 {
                let nextIdx = (c == o0) ? o1 : ((c == o1) ? (oCount == 3 ? o2 : o0) : o0)
                let next = stage.matchups[nextIdx]
                mC = .init(shill: baseC.shill, affinity: next.affinity, points: next.points, buff: next.buff)
            } else { mC = baseC }
        }

        let firstJoined = first.joinIsEmpty || ab.joins || ac.joins
        let secondJoined = second.joinIsEmpty || ba.joins || bc.joins
        let thirdJoined = third.joinIsEmpty || ca.joins || cb.joins
        let filled = (a == 0 ? 0 : 1) &+ (b == 0 ? 0 : 1) &+ (c == 0 ? 0 : 1)

        var score = 0
        var violations = 0
        var primaryIdx = 0
        var ceiling = Int.max
        var carries = 0
        var damageDealers = 0
        var primaryEligible = -1
        var primaryPoints = Int.min
        var defensive = 0
        var onField = 0

        if filled < 3 {
            score &-= 16 &* (3 &- filled)
            violations &+= 1
        }

        Self.checkMemberFast(a, first, firstJoined || ab.fits || ac.fits, mA, lead,
                             score: &score, violations: &violations, defensive: &defensive, onField: &onField,
                             damageDealers: &damageDealers, carries: &carries, primaryEligible: &primaryEligible,
                             primaryPoints: &primaryPoints, primaryIdx: &primaryIdx)
        Self.checkMemberFast(b, second, secondJoined || ba.fits || bc.fits, mB, lead,
                             score: &score, violations: &violations, defensive: &defensive, onField: &onField,
                             damageDealers: &damageDealers, carries: &carries, primaryEligible: &primaryEligible,
                             primaryPoints: &primaryPoints, primaryIdx: &primaryIdx)
        Self.checkMemberFast(c, third, thirdJoined || ca.fits || cb.fits, mC, lead,
                             score: &score, violations: &violations, defensive: &defensive, onField: &onField,
                             damageDealers: &damageDealers, carries: &carries, primaryEligible: &primaryEligible,
                             primaryPoints: &primaryPoints, primaryIdx: &primaryIdx)

        let primaryMatchup: Stage.Matchup = if primaryIdx == a { mA } else if primaryIdx == b { mB } else if primaryIdx == c { mC } else { stage.matchups[0] }
        let resistedPrimary = primaryMatchup.affinity == .resistance
        if resistedPrimary { violations &+= 1 }
        if carries == 0 {
            score &-= 42
            violations &+= 1
        }
        if carries == 3 {
            score &-= 30
            violations &+= 1
        }
        if defensive < stage.minimumDefensiveAssists {
            score &-= 20 &* (stage.minimumDefensiveAssists &- defensive)
            violations &+= 1
        }
        if strictOnly && violations != 0 {
            return Evaluation(score: score, violations: violations, primary: primaryIdx, reasons: nil, ceiling: ceiling)
        }

        let primary = fastUnits[primaryIdx]
        if primaryIdx != 0 {
            score &+= primary.carryStrength
            if primaryMatchup.points > 0 {
                score &+= primaryMatchup.points
            } else if primaryMatchup.affinity == .neutral && primaryMatchup.points < 0 {
                let favored = primaryMatchup.shill.rawValue > 0 || primaryMatchup.buff > 0
                if !favored { ceiling = TeamScoreBreakdown.Grade.excellentMinimum - 1 }
                score &+= primaryMatchup.points
            }
            if primaryMatchup.buff != 0 {
                score &+= primaryMatchup.buff
            }
            let shillPoints = Self.shillPoints(primaryMatchup.shill)
            if shillPoints != 0 && primaryMatchup.shill != .stronglyOpposes {
                score &+= shillPoints
            }
        }

        let suppressed = stage.suppressedEffects
        var firstToSecond = (firstJoined ? ab.allSupplies : ab.supplies).subtracting(suppressed)
        var firstToThird = (firstJoined ? ac.allSupplies : ac.supplies).subtracting(suppressed)
        var secondToFirst = (secondJoined ? ba.allSupplies : ba.supplies).subtracting(suppressed)
        var secondToThird = (secondJoined ? bc.allSupplies : bc.supplies).subtracting(suppressed)
        var thirdToFirst = (thirdJoined ? ca.allSupplies : ca.supplies).subtracting(suppressed)
        var thirdToSecond = (thirdJoined ? cb.allSupplies : cb.supplies).subtracting(suppressed)
        if a != primaryIdx && first.dealsDamage && mA.affinity == .resistance {
            secondToFirst.formIntersection(.resistedSecondaryEffects)
            thirdToFirst.formIntersection(.resistedSecondaryEffects)
        }
        if b != primaryIdx && second.dealsDamage && mB.affinity == .resistance {
            firstToSecond.formIntersection(.resistedSecondaryEffects)
            thirdToSecond.formIntersection(.resistedSecondaryEffects)
        }
        if c != primaryIdx && third.dealsDamage && mC.affinity == .resistance {
            firstToThird.formIntersection(.resistedSecondaryEffects)
            secondToThird.formIntersection(.resistedSecondaryEffects)
        }

        Self.dedupeMasks(&secondToFirst, second.partnerStrength, &thirdToFirst, third.partnerStrength, stunBurst: first.isStunBurst)
        Self.dedupeMasks(&firstToSecond, first.partnerStrength, &thirdToSecond, third.partnerStrength, stunBurst: second.isStunBurst)
        Self.dedupeMasks(&firstToThird, first.partnerStrength, &secondToThird, second.partnerStrength, stunBurst: third.isStunBurst)

        Self.creditSupplierFast(first, primaryIdx, b, second, firstToSecond, c, third, firstToThird, score: &score)
        Self.creditSupplierFast(second, primaryIdx, a, first, secondToFirst, c, third, secondToThird, score: &score)
        Self.creditSupplierFast(third, primaryIdx, a, first, thirdToFirst, b, second, thirdToSecond, score: &score)

        var primaryEffects: EffectMask = []
        var usefulStunners = 0
        var usefulSupport = false
        var pairedDamage = false

        Self.evalRoleFast(a, first, primaryIdx, onField, damageDealers,
                          secondToFirst.union(thirdToFirst), firstToSecond.union(firstToThird),
                          ab.reacts || ac.reacts, primaryIdx == b ? firstToSecond : firstToThird, mA,
                          score: &score, ceiling: &ceiling, primaryEffects: &primaryEffects,
                          usefulStunners: &usefulStunners, usefulSupport: &usefulSupport, pairedDamage: &pairedDamage)
        Self.evalRoleFast(b, second, primaryIdx, onField, damageDealers,
                          firstToSecond.union(thirdToSecond), secondToFirst.union(secondToThird),
                          ab.reacts || bc.reacts, primaryIdx == a ? secondToFirst : secondToThird, mB,
                          score: &score, ceiling: &ceiling, primaryEffects: &primaryEffects,
                          usefulStunners: &usefulStunners, usefulSupport: &usefulSupport, pairedDamage: &pairedDamage)
        Self.evalRoleFast(c, third, primaryIdx, onField, damageDealers,
                          firstToThird.union(secondToThird), thirdToFirst.union(thirdToSecond),
                          ac.reacts || bc.reacts, primaryIdx == a ? thirdToFirst : thirdToSecond, mC,
                          score: &score, ceiling: &ceiling, primaryEffects: &primaryEffects,
                          usefulStunners: &usefulStunners, usefulSupport: &usefulSupport, pairedDamage: &pairedDamage)

        if primary.isOnField && onField == 1 {
            score &+= 6
        } else if onField > 1 {
            score &+= (onField == 3) ? -16 : -5
        }
        if !usefulSupport && usefulStunners < 2 && !pairedDamage {
            score &-= 8
        }
        let familyKind = primary.familyKind
        if !primaryEffects.contains(.stunWindow) {
            if familyKind == 1 { score &-= 11 }
            else if familyKind == 2 { score &-= 5 }
        }
        let missing = primary.requires.subtracting(primaryEffects).subtracting(suppressed)
        if !missing.isEmpty {
            ceiling = min(ceiling, TeamScoreBreakdown.Grade.excellentMinimum - 1)
            score &-= 16 &* missing.rawValue.nonzeroBitCount
        }
        if stage.parries && defensive > 0 {
            score &+= defensive &* 2
        }
        if first.isAnomalySpecialty && second.isAnomalySpecialty && third.isAnomalySpecialty
            && (first.suppliesRefringe || second.suppliesRefringe || third.suppliesRefringe) {
            score &+= 12
        }
        if stage.vortex {
            let hasPartner = first.isVortexPartner || second.isVortexPartner || third.isVortexPartner
            if hasPartner && (first.suppliesVortex || second.suppliesVortex || third.suppliesVortex) {
                let hasDriver = (first.isVortexPartner && !first.isOffField)
                    || (second.isVortexPartner && !second.isOffField)
                    || (third.isVortexPartner && !third.isOffField)
                score &+= hasDriver ? 18 : 6
            } else if hasPartner && stage.windswept {
                score &+= 4
            }
        }
        if stage.disorders && primaryEffects.contains(.disorder) { score &+= 7 }
        if stage.stunWindows && primaryEffects.contains(.stunWindow) { score &+= 6 }
        if stage.dazeSlowdown && familyKind != 0 && familyKind != 3 && !primaryEffects.contains(.daze) {
            score &-= 8
        }
        if stage.buildupSlowdown && familyKind == 3 && !primaryEffects.contains(.buildup) {
            score &-= 9
        }
        if resistedPrimary {
            let cap = primaryMatchup.shill.rawValue > 0
                ? TeamScoreBreakdown.Grade.excellentMinimum - 1
                : TeamScoreBreakdown.Grade.goodMinimum - 1
            let deduction = min(primaryMatchup.points, cap - score)
            score &+= deduction
        }

        var result = Evaluation(score: score, violations: violations, primary: primaryIdx, reasons: nil, ceiling: ceiling)
        guard lead == nil, carries > 1 else { return result }
        if a != primaryIdx && first.isCarry && (mA.affinity == .resistance) == resistedPrimary {
            let alt = evaluateFast(team, against: stage, strictOnly: false, lead: a)
            if alt.score > result.score && alt.graded >= result.graded { result = alt }
        }
        if b != primaryIdx && second.isCarry && (mB.affinity == .resistance) == resistedPrimary {
            let alt = evaluateFast(team, against: stage, strictOnly: false, lead: b)
            if alt.score > result.score && alt.graded >= result.graded { result = alt }
        }
        if c != primaryIdx && third.isCarry && (mC.affinity == .resistance) == resistedPrimary {
            let alt = evaluateFast(team, against: stage, strictOnly: false, lead: c)
            if alt.score > result.score && alt.graded >= result.graded { result = alt }
        }
        return result
    }

    private static func shillPoints(_ shill: BossMatchupProfile.Shill) -> Int {
        shill == .stronglyOpposes ? -36 : shill.rawValue * 8
    }

    /// Leaves a non-stacking effect two teammates both supply with the stronger supplier.
    /// A Stun-burst carry cashes in every stun, so its stunners' windows stack.
    private func creditOnce(_ left: inout EffectMask, from leftSupplier: ScoringAgent,
                            _ right: inout EffectMask, from rightSupplier: ScoringAgent, to consumer: ScoringAgent) {
        let exclusive = consumer.archetype == .stunBurst ? EffectMask.nonStacking.subtracting(.stunWindow) : .nonStacking
        let shared = left.intersection(right).intersection(exclusive)
        guard !shared.isEmpty else { return }
        if leftSupplier.strength.partner >= rightSupplier.strength.partner {
            right.subtract(shared)
        } else {
            left.subtract(shared)
        }
    }

    private func effects(_ pair: Pair, joined: Bool, stage: Stage) -> EffectMask {
        let active = joined ? pair.allSupplies : pair.supplies
        return active.subtracting(stage.suppressedEffects)
    }

    private func credit(_ supplier: ScoringAgent, against first: ScoringAgent, effects firstEffects: EffectMask,
                        and second: ScoringAgent, effects secondEffects: EffectMask, primary: AgentID?, result: inout Evaluation) {
        if !firstEffects.isEmpty { credit(supplier, consumer: first, primary: primary, effects: firstEffects, result: &result) }
        if !secondEffects.isEmpty { credit(supplier, consumer: second, primary: primary, effects: secondEffects, result: &result) }
        let used = firstEffects.union(secondEffects)
        let quality = min(supplier.strength.partner, (used.points + 1) / 2)
        if !supplier.profile.role.dealsDamage && quality > 0 {
            result.add(quality, .utilizedQuality, "\(supplier.name)'s utility is used by the team.",
                       supplier: supplier.id, effects: used)
        }
    }

    private func credit(_ supplier: ScoringAgent, consumer: ScoringAgent, primary: AgentID?, effects: EffectMask, result: inout Evaluation) {
        let points = min(14, effects.points)
        let applied = consumer.profile.role.dealsDamage ? consumer.scaledSynergy(points) : points
        result.add(consumer.id == primary ? applied : (applied + 1) / 2, .synergy,
                   "\(supplier.name) supplies \(effects.effects.map(\.rawValue).joined(separator: ", ")) that \(consumer.name) uses.",
                   supplier: supplier.id, consumer: consumer.id, effects: effects)
    }
}

private extension ScoringAgent {
    func scaledSynergy(_ points: Int) -> Int {
        let fullStrength = AgentCombatProfile.Tier.t0_5.strength.carry
        let potency = min(strength.carry, fullStrength)
        return (points * (fullStrength + potency) + fullStrength) / (2 * fullStrength)
    }
}
