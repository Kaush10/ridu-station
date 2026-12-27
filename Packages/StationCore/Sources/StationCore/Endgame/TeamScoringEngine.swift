import Synchronization

public struct TeamScoringEngine: Sendable {
    private static let cache = Mutex<[(catalog: PublicCatalog, engine: TeamScoringEngine)]>([])
    private static let cacheLimit = 2

    private let agents: [AgentID: CatalogAgent]
    private let profiles: [AgentID: AgentCombatProfile]
    private let standardAgents: Set<AgentID>
    typealias NamedBoss = (name: String, profile: BossMatchupProfile)
    let bosses: [String: NamedBoss]
    private let bossAliases: [String: String]

    var agentIDs: Set<AgentID> { Set(agents.keys) }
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
        let known = boss(named: stage.bossName) ?? .init()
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
        let slots = TeamSlots(team.isEmpty ? 0 : 1, team.count < 2 ? 0 : 2, team.count < 3 ? 0 : 3)
        let deployment = team.compactMap { id in roster.units.firstIndex { $0.id == id } }
        return roster.breakdown(slots, against: roster.prepare(boss), mode: mode, deployment: deployment)
    }

    public func profile(for id: AgentID) -> AgentCombatProfile? { profiles[id] }

    func isLimited(_ id: AgentID) -> Bool {
        guard let agent = agents[id] else { return false }
        return agent.rarity == .s && !standardAgents.contains(id) && !TeamCombatCatalog.nonBannerAgents.contains(id)
    }

    func contains(_ id: AgentID) -> Bool { agents[id] != nil }

    func attribute(of id: AgentID) -> Attribute? { agents[id]?.attribute }

    func prepare(_ ids: Set<AgentID>, levels: [AgentID: Int] = [:]) -> ScoringRoster {
        let ready = levels.values.max() ?? 0
        let units = ids.sorted().compactMap { id in
            agents[id].map { agent in
                ScoringAgent(agent: agent, profile: profiles[id], level: levels[id].map { (level: $0, gap: ready - $0) })
            }
        }
        return ScoringRoster(units: [.vacancy] + units)
    }
}

struct TeamSlots: Comparable {
    let first: Int
    let second: Int
    let third: Int

    init(_ first: Int, _ second: Int, _ third: Int) {
        self.first = min(first, second, third)
        self.third = max(first, second, third)
        self.second = first + second + third - self.first - self.third
    }

    init(sorted first: Int, _ second: Int, _ third: Int) {
        self.first = first
        self.second = second
        self.third = third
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

    /// Stops early if `visit` returns `true`.
    static func forEachUntil(pins: [Int], available: [Int], size: Int, _ visit: (TeamSlots) -> Bool) {
        let first = pins.first ?? 0
        let second = pins.count >= 2 ? pins[1] : 0
        let third = pins.count == 3 ? pins[2] : 0
        let count = available.count
        switch size - pins.count {
        case 0:
            _ = visit(TeamSlots(first, second, third))
        case 1:
            for a in available { if visit(TeamSlots(first, second, a)) { return } }
        case 2:
            var i = 0
            while i < count {
                let a = available[i]
                var j = i &+ 1
                while j < count {
                    if visit(TeamSlots(first, a, available[j])) { return }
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
                        if visit(TeamSlots(sorted: a, b, available[k])) { return }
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
    fileprivate let requires: EffectMask
    fileprivate let baseNeeds: EffectMask
    fileprivate let baseSupplies: EffectMask
    fileprivate let baseJoinedSupplies: EffectMask
    /// The agent's level and how far it trails the roster's highest level, when the roster reports levels.
    let level: (level: Int, gap: Int)?

    var id: AgentID? { agent?.id }
    var name: String { agent?.name ?? "Empty slot" }

    static let vacancy = ScoringAgent(agent: nil, profile: nil)

    init(agent: CatalogAgent?, profile: AgentCombatProfile?, level: (level: Int, gap: Int)? = nil) {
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
        self.level = level
    }

    func joins(with ally: ScoringAgent) -> Bool { meets(profile.join, with: ally) }

    /// Whether this ally earns the agent a slot, with or without the Additional Ability.
    func fits(with ally: ScoringAgent) -> Bool { joins(with: ally) || meets(profile.playsWithoutJoin, with: ally) }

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

private struct EffectMask: OptionSet {
    let rawValue: UInt64

    private static let effects = CombatEffect.allCases
    private static let maskByEffect = Dictionary(effects.enumerated().map {
        ($0.element, Self(rawValue: 1 << $0.offset))
    }, uniquingKeysWith: { _, last in last })
    private static let weights = effects.map { effect in
        switch effect {
        case .sheerForce: 9
        case .stunWindow, .disorder, .aftershock, .defense, .refringe, .laceration, .vortex: 5
        case .attack, .crit, .anomalyProficiency, .anomalyBuildup, .damage, .decibels: 4
        case .daze, .health, .fireDamage, .iceDamage, .etherDamage, .windDamage, .defenseReduction, .penetration, .aftershockPenetration:
            3
        default: 2
        }
    }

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
    static let fireIceResistanceReduction = of(.fireIceResistanceReduction)
    static let electricDefenseIgnore = of(.electricDefenseIgnore)
    static let windDamage = of(.windDamage)
    /// Reaction-enabling effects that still help the primary carry even when the secondary carry's own element is resisted.
    static let resistedSecondaryEffects = Self([.disorder, .vortex, .refringe, .anomalyBuildup])
    /// A second supplier adds nothing to these: one source of stun windows, Ether Veil, Quick Assist, shields, or healing is enough.
    static let nonStacking = Self([.stunWindow, .etherVeil, .quickAssist, .shield, .healing])
    static let nonStackingStunBurst = nonStacking.subtracting(.stunWindow)

    var points: Int {
        var bits = rawValue
        var points = 0
        Self.weights.withUnsafeBufferPointer { weights in
            guard let ptr = weights.baseAddress else { return }
            while bits != 0 {
                points &+= ptr[bits.trailingZeroBitCount]
                bits &= bits &- 1
            }
        }
        return points
    }

    var effects: [CombatEffect] {
        Self.effects.enumerated().compactMap { rawValue & (1 << $0.offset) != 0 ? $0.element : nil }
    }
}

struct ScoringRoster {
    private struct Pair {
        let joins: Bool
        let fits: Bool
        /// Two Anomaly agents react with each other unless both apply the same element.
        let reacts: Bool
        let supplies: EffectMask
        let joinedSupplies: EffectMask

        init(_ supplier: ScoringAgent, _ consumer: ScoringAgent) {
            joins = supplier.joins(with: consumer)
            fits = supplier.fits(with: consumer)
            let sAttr = supplier.agent?.attribute
            let cAttr = consumer.agent?.attribute
            let sameAnomaly = sAttr == cAttr
                && supplier.agent?.subAttribute == consumer.agent?.subAttribute
                && !supplier.profile.canDisorderSameAttribute && !consumer.profile.canDisorderSameAttribute
            reacts = !sameAnomaly && supplier.archetype?.family == .anomaly && consumer.archetype?.family == .anomaly
            var needs = consumer.baseNeeds
            if sameAnomaly || cAttr == .lumiflux || sAttr == .lumiflux || cAttr == .wind || sAttr == .wind {
                needs.remove(.disorder)
            }
            var available = supplier.baseSupplies
            if cAttr == .wind, sAttr != .wind, sAttr != .lumiflux, available.contains(.disorder) {
                available.insert(.vortex)
            }
            supplies = available.intersection(needs)
            joinedSupplies = supplier.baseJoinedSupplies.intersection(needs).subtracting(supplies)
        }
    }

    struct Stage {
        fileprivate struct Matchup {
            let shill: BossMatchupProfile.Shill
            let affinity: ElementalAffinity
            let points: Int
            let buff: Int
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

        @inline(__always)
        func isCarryViable(_ index: Int) -> Bool {
            let m = matchups[index]
            return m.shill != .stronglyOpposes && m.affinity != .resistance
        }

        @inline(__always)
        func isCarryPairViable(_ first: Int, _ second: Int) -> Bool {
            let m1 = matchups[first]
            let m2 = matchups[second]
            if m1.shill == .stronglyOpposes || m2.shill == .stronglyOpposes { return false }
            return m1.affinity != .resistance || m2.affinity != .resistance
        }

        init(_ boss: BossMatchupProfile, units: [ScoringAgent]) {
            matchups = units.map { unit in
                let shill = unit.archetype.flatMap { boss.shill[$0] ?? boss.shill[$0.family] } ?? .neutral
                let affinity: ElementalAffinity = if let attribute = unit.agent?.attribute {
                    boss.resistances.contains(attribute) ? .resistance : boss.weaknesses.contains(attribute) ? .weakness : .neutral
                } else {
                    .neutral
                }
                let element = switch affinity {
                case .resistance: -46
                case .weakness: 7
                case .neutral: boss.weaknesses.isEmpty ? 0 : -6
                }
                let buffed = unit.agent.map { affinity != .resistance && boss.buffedAttributes.contains($0.attribute) } ?? false
                return Matchup(shill: shill, affinity: affinity, points: element, buff: buffed ? 8 : 0)
            }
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

    /// Trivial value-type mirror of `ScoringAgent` with zero ARC-managed fields for the hot evaluation loop.
    private struct FastUnit {
        let hasProfile: Bool
        let joinIsEmpty: Bool
        let levelGap: Int
        let isDefensive: Bool
        let isOnField: Bool
        let isOffField: Bool
        let isCarry: Bool
        let isStunner: Bool
        let isSupportOrDefense: Bool
        let dealsDamage: Bool
        let rank: Int
        let carryStrength: Int
        let partnerStrength: Int
        let scaledSynergyNumerator: Int
        let isLumiflux: Bool
        let isAnomalySpecialty: Bool
        let isVortexPartner: Bool
        let suppliesRefringe: Bool
        let suppliesVortex: Bool
        let hasReaction: Bool
        let isStunBurst: Bool
        let familyKind: UInt8 // 0 = nil, 1 = attack, 2 = rupture, 3 = anomaly, 4 = other
        let requires: EffectMask

        private static let fullStrength = AgentCombatProfile.Tier.t0_5.strength.carry

        init(_ unit: ScoringAgent) {
            hasProfile = unit.hasProfile
            joinIsEmpty = unit.profile.join.isEmpty
            levelGap = unit.level?.gap ?? 0
            isDefensive = unit.profile.assist == .defensive
            isOnField = unit.profile.fieldTime == .onField
            isOffField = unit.profile.fieldTime == .offField
            isCarry = unit.profile.role == .carry
            isStunner = unit.profile.role == .stunner
            isSupportOrDefense = unit.profile.role == .support || unit.profile.role == .defense
            dealsDamage = unit.profile.role.dealsDamage
            rank = unit.strength.rank
            carryStrength = unit.strength.carry
            partnerStrength = unit.strength.partner
            scaledSynergyNumerator = Self.fullStrength + min(unit.strength.carry, Self.fullStrength)
            let attr = unit.agent?.attribute
            let spec = unit.agent?.specialty
            isLumiflux = attr == .lumiflux
            isAnomalySpecialty = spec == .anomaly
            isVortexPartner = spec == .anomaly && attr != .wind && attr != .lumiflux
            suppliesRefringe = unit.profile.supplies.contains(.refringe)
            suppliesVortex = unit.profile.supplies.contains(.vortex)
            hasReaction = unit.reaction != nil
            isStunBurst = unit.archetype == .stunBurst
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
            (points &* scaledSynergyNumerator &+ Self.fullStrength) / (2 &* Self.fullStrength)
        }
    }

    let units: [ScoringAgent]
    private let fastUnits: [FastUnit]
    private let pairs: [Pair]

    init(units: [ScoringAgent]) {
        self.units = units
        fastUnits = units.map(FastUnit.init)
        pairs = units.flatMap { supplier in units.map { Pair(supplier, $0) } }
    }

    struct LegalTeam {
        let slots: TeamSlots
        let mask: UInt64
        let defensive: UInt8
        /// Non-zero carry slot indices when no Lumiflux unit is present (enables O(1) stage viability check).
        let carry1: Int
        let carry2: Int
        let neutralGraded: Int

        @inline(__always)
        func canBeStrictLegal(against stage: Stage) -> Bool {
            if Int(defensive) < stage.minimumDefensiveAssists { return false }
            if carry1 != 0 {
                if carry2 == 0 {
                    return stage.isCarryViable(carry1)
                }
                return stage.isCarryPairViable(carry1, carry2)
            }
            return true
        }
    }

    func prepare(_ boss: BossMatchupProfile) -> Stage { Stage(boss, units: units) }

    /// Filters all 3-slot teams for boss-independent strict legality (all profiled, all Additional Abilities active,
    /// 1 or 2 carries). Optionally evaluates against `neutral` to record `neutralGraded` and `bestByCarry`.
    func structurallyLegalTeams(
        pins: [Int],
        available: [Int],
        canUseBitmask: Bool,
        neutral: Stage? = nil,
        bestByCarry: inout [Int: Int]
    ) -> [LegalTeam] {
        guard pins.count + available.count >= 3 else { return [] }
        let width = fastUnits.count
        var result: [LegalTeam] = []
        result.reserveCapacity(pins.count == 1 ? available.count * 4 : available.count * 16)
        fastUnits.withUnsafeBufferPointer { uBuf in
            pairs.withUnsafeBufferPointer { pBuf in
                guard let uPtr = uBuf.baseAddress, let pPtr = pBuf.baseAddress else { return }
                TeamSlots.forEach(pins: pins, available: available, size: 3) { slots in
                    let a = slots.first
                    let b = slots.second
                    let c = slots.third
                    let uA = uPtr[a]
                    let uB = uPtr[b]
                    let uC = uPtr[c]
                    guard uA.hasProfile && uB.hasProfile && uC.hasProfile else { return }
                    let carries = (uA.isCarry ? 1 : 0) &+ (uB.isCarry ? 1 : 0) &+ (uC.isCarry ? 1 : 0)
                    guard carries == 1 || carries == 2 else { return }
                    let ab = pPtr[a &* width &+ b]
                    let ac = pPtr[a &* width &+ c]
                    guard uA.joinIsEmpty || ab.fits || ac.fits else { return }
                    let ba = pPtr[b &* width &+ a]
                    let bc = pPtr[b &* width &+ c]
                    guard uB.joinIsEmpty || ba.fits || bc.fits else { return }
                    let ca = pPtr[c &* width &+ a]
                    let cb = pPtr[c &* width &+ b]
                    guard uC.joinIsEmpty || ca.fits || cb.fits else { return }

                    let defensive = UInt8((uA.isDefensive ? 1 : 0) &+ (uB.isDefensive ? 1 : 0) &+ (uC.isDefensive ? 1 : 0))
                    var c1 = 0
                    var c2 = 0
                    if !(uA.isLumiflux || uB.isLumiflux || uC.isLumiflux) {
                        if uA.isCarry { c1 = a }
                        if uB.isCarry { if c1 == 0 { c1 = b } else { c2 = b } }
                        if uC.isCarry { if c1 == 0 { c1 = c } else { c2 = c } }
                    }
                    let mask: UInt64 = canUseBitmask
                        ? ((UInt64(1) << a) | (UInt64(1) << b) | (UInt64(1) << c))
                        : 0
                    let graded: Int
                    if let neutral {
                        let eval = evaluateFast(slots, against: neutral, strictOnly: true, lead: nil)
                        graded = eval.graded
                        if let existing = bestByCarry[eval.primary] {
                            if graded > existing { bestByCarry[eval.primary] = graded }
                        } else {
                            bestByCarry[eval.primary] = graded
                        }
                    } else {
                        graded = 0
                    }
                    result.append(LegalTeam(slots: slots, mask: mask, defensive: defensive,
                                            carry1: c1, carry2: c2, neutralGraded: graded))
                }
            }
        }
        return result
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
            if let level = unit.level, level.gap > 0 {
                result.add(-level.gap, .underleveled, "\(unit.name) is level \(level.level), \(level.gap) below your strongest agents.",
                           consumer: unit.id)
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

    /// Allocation-free, ARC-free fast path for `evaluate(..., explain: false, deployment: nil)`.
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
            // Compute deployment order in stack scalars without allocating [Int].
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
            func resolveMatchup(_ idx: Int, _ unit: FastUnit) -> Stage.Matchup {
                let base = stage.matchups[idx]
                guard unit.isLumiflux, oCount > 1 else { return base }
                let nextIdx: Int
                if idx == o0 { nextIdx = o1 }
                else if idx == o1 { nextIdx = oCount == 3 ? o2 : o0 }
                else { nextIdx = o0 }
                let next = stage.matchups[nextIdx]
                return .init(shill: base.shill, affinity: next.affinity, points: next.points, buff: next.buff)
            }
            mA = resolveMatchup(a, first)
            mB = resolveMatchup(b, second)
            mC = resolveMatchup(c, third)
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

        @inline(__always)
        func checkMember(_ index: Int, _ unit: FastUnit, _ fits: Bool, _ matchup: Stage.Matchup) {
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
            let pts = unit.carryStrength &+ matchup.points &+ matchup.buff &+ Self.shillPoints(matchup.shill)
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

        checkMember(a, first, firstJoined || ab.fits || ac.fits, mA)
        checkMember(b, second, secondJoined || ba.fits || bc.fits, mB)
        checkMember(c, third, thirdJoined || ca.fits || cb.fits, mC)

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
        var firstToSecond = (firstJoined ? ab.supplies.union(ab.joinedSupplies) : ab.supplies).subtracting(suppressed)
        var firstToThird = (firstJoined ? ac.supplies.union(ac.joinedSupplies) : ac.supplies).subtracting(suppressed)
        var secondToFirst = (secondJoined ? ba.supplies.union(ba.joinedSupplies) : ba.supplies).subtracting(suppressed)
        var secondToThird = (secondJoined ? bc.supplies.union(bc.joinedSupplies) : bc.supplies).subtracting(suppressed)
        var thirdToFirst = (thirdJoined ? ca.supplies.union(ca.joinedSupplies) : ca.supplies).subtracting(suppressed)
        var thirdToSecond = (thirdJoined ? cb.supplies.union(cb.joinedSupplies) : cb.supplies).subtracting(suppressed)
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

        @inline(__always)
        func dedupe(_ left: inout EffectMask, _ leftPartner: Int, _ right: inout EffectMask, _ rightPartner: Int,
                    stunBurst: Bool) {
            let exclusive = stunBurst ? EffectMask.nonStackingStunBurst : EffectMask.nonStacking
            let shared = left.intersection(right).intersection(exclusive)
            guard !shared.isEmpty else { return }
            if leftPartner >= rightPartner { right.subtract(shared) } else { left.subtract(shared) }
        }

        dedupe(&secondToFirst, second.partnerStrength, &thirdToFirst, third.partnerStrength, stunBurst: first.isStunBurst)
        dedupe(&firstToSecond, first.partnerStrength, &thirdToSecond, third.partnerStrength, stunBurst: second.isStunBurst)
        dedupe(&firstToThird, first.partnerStrength, &secondToThird, second.partnerStrength, stunBurst: third.isStunBurst)

        @inline(__always)
        func creditPair(_ supplier: FastUnit, _ consumerIdx: Int, _ consumer: FastUnit, _ effects: EffectMask) {
            guard !effects.isEmpty else { return }
            let pts = min(14, effects.points)
            let applied = consumer.dealsDamage ? consumer.scaledSynergy(pts) : pts
            score &+= (consumerIdx == primaryIdx) ? applied : ((applied &+ 1) / 2)
        }

        @inline(__always)
        func creditSupplier(_ supplier: FastUnit, _ idx1: Int, _ u1: FastUnit, _ e1: EffectMask,
                            _ idx2: Int, _ u2: FastUnit, _ e2: EffectMask) {
            creditPair(supplier, idx1, u1, e1)
            creditPair(supplier, idx2, u2, e2)
            if !supplier.dealsDamage {
                let used = e1.union(e2)
                if !used.isEmpty {
                    let quality = min(supplier.partnerStrength, (used.points &+ 1) / 2)
                    if quality > 0 { score &+= quality }
                }
            }
        }

        creditSupplier(first, b, second, firstToSecond, c, third, firstToThird)
        creditSupplier(second, a, first, secondToFirst, c, third, secondToThird)
        creditSupplier(third, a, first, thirdToFirst, b, second, thirdToSecond)

        var primaryEffects: EffectMask = []
        var usefulStunners = 0
        var usefulSupport = false
        var pairedDamage = false

        @inline(__always)
        func evalRole(_ idx: Int, _ unit: FastUnit, _ incoming: EffectMask, _ outgoing: EffectMask,
                      _ reacts: Bool, _ toPrimary: EffectMask, _ matchup: Stage.Matchup) {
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

        evalRole(a, first, secondToFirst.union(thirdToFirst), firstToSecond.union(firstToThird),
                 ab.reacts || ac.reacts, primaryIdx == b ? firstToSecond : firstToThird, mA)
        evalRole(b, second, firstToSecond.union(thirdToSecond), secondToFirst.union(secondToThird),
                 ab.reacts || bc.reacts, primaryIdx == a ? secondToFirst : secondToThird, mB)
        evalRole(c, third, firstToThird.union(secondToThird), thirdToFirst.union(thirdToSecond),
                 ac.reacts || bc.reacts, primaryIdx == a ? thirdToFirst : thirdToSecond, mC)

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
        let active = joined ? pair.supplies.union(pair.joinedSupplies) : pair.supplies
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
