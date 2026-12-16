public struct TeamScoringEngine: Sendable {
    private let agents: [AgentID: CatalogAgent]
    private let profiles: [AgentID: AgentCombatProfile]
    typealias NamedBoss = (name: String, profile: BossMatchupProfile)
    let bosses: [String: NamedBoss]
    private let bossAliases: [String: String]

    var agentIDs: Set<AgentID> { Set(agents.keys) }

    public init(catalog: PublicCatalog = .bundled, overrides: TeamCombatCatalog = .init()) {
        agents = Dictionary(catalog.agents.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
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
            pool[key] = (entry.name, known.forRotation(weaknesses: Set(entry.weaknesses), resistances: known.resistances))
        }
        merge(catalog.teamCombat)
        merge(overrides)
        bosses = pool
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

    static func forEach(pins: [Int], available: [Int], size: Int, _ visit: (TeamSlots) -> Void) {
        let first = pins.first ?? 0
        let second = pins.count >= 2 ? pins[1] : 0
        let third = pins.count == 3 ? pins[2] : 0
        switch size - pins.count {
        case 0:
            visit(TeamSlots(first, second, third))
        case 1:
            for a in available { visit(TeamSlots(first, second, a)) }
        case 2:
            for (index, a) in available.enumerated() {
                for b in available.dropFirst(index + 1) { visit(TeamSlots(first, a, b)) }
            }
        case 3:
            for (index, a) in available.enumerated() {
                for middle in (index + 1)..<available.count {
                    for c in available.dropFirst(middle + 1) { visit(TeamSlots(a, available[middle], c)) }
                }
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
        self.level = level
    }

    func joins(with ally: ScoringAgent) -> Bool {
        guard let agent, let teammate = ally.agent else { return false }
        return profile.join.contains { condition in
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
    static let stunWindow = of(.stunWindow)
    static let daze = of(.daze)
    static let buildup = of(.anomalyBuildup)
    static let freeze = of(.freeze)
    static let frostbite = of(.frostbite)
    /// A second supplier adds nothing to these: one source of stun windows, Ether Veil, Quick Assist, shields, or healing is enough.
    static let nonStacking = Self([.stunWindow, .etherVeil, .quickAssist, .shield, .healing])

    var points: Int {
        var bits = rawValue
        var points = 0
        while bits != 0 {
            points += Self.weights[bits.trailingZeroBitCount]
            bits &= bits - 1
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
        /// Two Anomaly agents react with each other unless both apply the same element.
        let reacts: Bool
        let supplies: EffectMask
        let joinedSupplies: EffectMask

        init(_ supplier: ScoringAgent, _ consumer: ScoringAgent) {
            joins = supplier.joins(with: consumer)
            let sameAnomaly = supplier.agent?.attribute == consumer.agent?.attribute
                && supplier.agent?.subAttribute == consumer.agent?.subAttribute
                && !supplier.profile.canDisorderSameAttribute && !consumer.profile.canDisorderSameAttribute
            reacts = !sameAnomaly && supplier.archetype?.family == .anomaly && consumer.archetype?.family == .anomaly
            var needs = consumer.profile.needs
            if sameAnomaly { needs.remove(.disorder) }
            if (consumer.agent?.attribute == .fire || consumer.agent?.attribute == .ice), consumer.profile.role.dealsDamage {
                needs.insert(.fireIceResistanceReduction)
            }
            if consumer.agent?.attribute == .electric, consumer.profile.role.dealsDamage {
                needs.insert(.electricDefenseIgnore)
            }
            if consumer.agent?.attribute == .wind, consumer.profile.role.dealsDamage {
                needs.insert(.windDamage)
            }
            if consumer.agent?.attribute == .lumiflux || supplier.agent?.attribute == .lumiflux {
                needs.remove(.disorder)
            }
            var available = supplier.profile.supplies
            if consumer.agent?.attribute == .wind || supplier.agent?.attribute == .wind {
                needs.remove(.disorder)
                if consumer.agent?.attribute == .wind, supplier.agent?.attribute != .wind,
                   supplier.agent?.attribute != .lumiflux, supplier.profile.supplies.contains(.disorder) {
                    available.insert(.vortex)
                }
            }
            supplies = EffectMask(available.intersection(needs))
            joinedSupplies = EffectMask(supplier.profile.joinedSupplies.intersection(needs)).subtracting(supplies)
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
        fileprivate let minimumDefensiveAssists: Int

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

    let units: [ScoringAgent]
    private let pairs: [Pair]

    init(units: [ScoringAgent]) {
        self.units = units
        pairs = units.flatMap { supplier in units.map { Pair(supplier, $0) } }
    }

    func prepare(_ boss: BossMatchupProfile) -> Stage { Stage(boss, units: units) }

    func archetype(at index: Int) -> AgentCombatProfile.Archetype? { units[index].archetype }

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
        var primaryQuality = (eligible: -1, points: Int.min)
        var defensive = 0
        var onField = 0

        if filled < 3 {
            result.add(-16 * (3 - filled), .incompleteTeam, "Only \(filled) of three team slots are filled.", violation: true)
        }
        for (index, joined) in [(a, firstJoined), (b, secondJoined), (c, thirdJoined)] where index != 0 {
            let unit = units[index]
            if !unit.hasProfile {
                result.add(-16, .unprofiledAgent, "\(unit.name) is missing a combat profile.",
                           consumer: unit.id, violation: true)
            }
            if !joined {
                result.add(-24, .inactiveAdditionalAbility, "\(unit.name)'s Additional Ability is inactive.",
                           consumer: unit.id, violation: true)
            }
            if let level = unit.level, level.gap > 0 {
                result.add(-level.gap, .underleveled, "\(unit.name) is level \(level.level), \(level.gap) below your strongest agents.",
                           consumer: unit.id)
            }
            if unit.profile.assist == .defensive { defensive += 1 }
            if unit.profile.fieldTime == .onField { onField += 1 }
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
                let points = fieldTimePoints + (missed == nil ? unit.strength.partner : 0)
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
            result.add(-10 * missing.effects.count, .missingEnabler,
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
            let deduction = min(primaryMatchup.points, TeamScoreBreakdown.Grade.excellentMinimum - 1 - result.score)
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
