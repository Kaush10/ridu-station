public struct RosterPullAdvisor: Sendable {
    private let scorer: TeamScoringEngine
    private let bosses: [TeamScoringEngine.NamedBoss]

    /// Includes each catalog boss once. Saved Shiyu cycles add other enemies using their latest known affinities.
    public init(scorer: TeamScoringEngine = .init(), shiyuHistory: [ShiyuCycle] = [],
                currentAssault: DeadlyAssaultCycleBrief? = nil) {
        self.scorer = scorer
        var pool = scorer.bosses
        for (index, stage) in (currentAssault?.stages ?? []).enumerated() where stage.mode == .trial {
            // Fully masked rooms have no canonical name. Keep each live matchup under its own slot.
            if stage.bossName == "???" {
                pool["???-\(index)"] = (stage.bossName, scorer.boss(for: stage))
                continue
            }
            let canonical = scorer.namedBoss(stage.bossName)?.name ?? stage.bossName
            let key = TeamCombatCatalog.bossKey(canonical)
            let name = stage.bossName.contains("???") ? stage.bossName : canonical
            if !key.isEmpty { pool[key] = (name, scorer.boss(for: stage)) }
        }
        for cycle in shiyuHistory.sorted(by: { ($0.opens, $0.id) > ($1.opens, $1.id) }) {
            for frontier in cycle.frontiers {
                let monsters = frontier.nodes.flatMap(\.monsters) + frontier.preClearNodes.flatMap(\.monsters)
                for monster in monsters where !monster.affinities.isEmpty {
                    let key = TeamCombatCatalog.bossKey(monster.name)
                    if !key.isEmpty, pool[key] == nil, scorer.boss(named: monster.name) == nil {
                        pool[key] = (monster.name, scorer.boss(for: monster))
                    }
                }
            }
        }
        bosses = pool.sorted { $0.key < $1.key }.map(\.value)
    }

    public func recommendations(for roster: AgentRoster, candidates: Set<AgentID>? = nil) -> [PullRecommendation] {
        recommendations(for: roster.ownedIDs, candidates: candidates)
    }

    /// Each unowned candidate is a separate hypothetical pull. Omit candidates to consider limited banner agents.
    public func recommendations(for owned: Set<AgentID>, candidates: Set<AgentID>? = nil) -> [PullRecommendation] {
        let eligible = (candidates ?? scorer.limitedAgentIDs).subtracting(owned).filter(scorer.contains)
        guard !eligible.isEmpty else { return [] }
        let roster = scorer.prepare(owned.union(eligible))
        let indices = roster.units.indices.dropFirst()
        let ownedSlots = indices.filter { roster.units[$0].id.map(owned.contains) == true }
        let coverage = Set(ownedSlots.flatMap { roster.units[$0].coverage })
        let profiled = ownedSlots.filter { roster.units[$0].hasProfile }
        let neutral = roster.prepare(BossMatchupProfile())
        var ownedTeams: [Int: Int] = [:]
        var ownedLegalTeams = roster.structurallyLegalTeams(
            pins: [], available: profiled, canUseBitmask: false, neutral: neutral, bestByCarry: &ownedTeams
        )
        ownedLegalTeams.sort { $0.neutralGraded > $1.neutralGraded }
        let matchups = bosses.compactMap { boss -> (name: String, stage: ScoringRoster.Stage, best: Int?)? in
            let stage = roster.prepare(boss.profile)
            let best = roster.bestScore(against: stage, in: ownedLegalTeams)
            if let best, TeamScoreBreakdown.Grade(score: best) == .excellent { return nil }
            return (boss.name, stage, best)
        }
        var bestByFamily: [AgentCombatProfile.Archetype: Int] = [:]
        var bestByElement: [Attribute: Int] = [:]
        for (carry, score) in ownedTeams {
            if let family = roster.units[carry].archetype?.family {
                bestByFamily[family] = max(bestByFamily[family] ?? score, score)
            }
            if let element = roster.units[carry].agent?.attribute {
                bestByElement[element] = max(bestByElement[element] ?? score, score)
            }
        }
        let ownedCarries = profiled.count { roster.units[$0].profile.role == .carry }
        let ownedSCarries = profiled.count {
            let unit = roster.units[$0]
            return unit.profile.role == .carry && unit.agent?.rarity == .s
        }
        let ownedLimitedSupports = profiled.count {
            let unit = roster.units[$0]
            return unit.profile.role == .support && unit.id.map(scorer.isLimited) == true
        }
        let ownedLimitedStunners = profiled.count {
            let unit = roster.units[$0]
            return unit.profile.role == .stunner && unit.id.map(scorer.isLimited) == true
        }
        let ownedSupplies = profiled.reduce(into: Set<CombatEffect>()) { result, slot in
            let profile = roster.units[slot].profile
            result.formUnion(profile.supplies)
            result.formUnion(profile.joinedSupplies)
        }
        var unmetRequires: Set<CombatEffect> = []
        for slot in profiled where roster.units[slot].profile.role == .carry && !roster.units[slot].profile.requires.isEmpty {
            let teammateSupplies = profiled.reduce(into: Set<CombatEffect>()) { result, other in
                guard other != slot else { return }
                let profile = roster.units[other].profile
                result.formUnion(profile.supplies)
                result.formUnion(profile.joinedSupplies)
            }
            unmetRequires.formUnion(roster.units[slot].profile.requires.subtracting(teammateSupplies))
        }
        let (breadthNum, breadthDen): (Int, Int) = if ownedSCarries >= 3 {
            (4, 5)
        } else if ownedSCarries == 2 {
            (3, 4)
        } else {
            (1, 1)
        }
        let fullCarry = AgentCombatProfile.Tier.t0_5.strength.carry
        let ranked = indices.compactMap { index -> RankedPull? in
            let unit = roster.units[index]
            guard let id = unit.id, eligible.contains(id) else { return nil }
            var gain = 0
            var opened: [String] = []
            var improved: [String] = []
            var teams: [Int: Int] = [:]
            if unit.hasProfile, profiled.count >= 2 {
                var candidateLegal = roster.structurallyLegalTeams(
                    pins: [index], available: profiled, canUseBitmask: false, neutral: neutral, bestByCarry: &teams
                )
                if !matchups.isEmpty && !candidateLegal.isEmpty {
                    candidateLegal.sort { $0.neutralGraded > $1.neutralGraded }
                    for matchup in matchups {
                        guard let score = roster.bestScore(against: matchup.stage, in: candidateLegal) else { continue }
                        let baseline = max(matchup.best ?? 0, TeamScoreBreakdown.Grade.okMinimum)
                        gain += max(0, min(score, TeamScoreBreakdown.Grade.excellentMinimum) - baseline)
                        if let best = matchup.best {
                            if score > best, TeamScoreBreakdown.Grade(score: score) != TeamScoreBreakdown.Grade(score: best) {
                                improved.append(matchup.name)
                            }
                        } else {
                            opened.append(matchup.name)
                        }
                    }
                }
            }
            let ceiling = TeamScoreBreakdown.Grade.excellentMinimum
            let polishCeiling = ceiling + 40
            let canPolish = unit.profile.role != .carry
            let upgrades = teams.compactMap { carry, score -> Int? in
                guard carry != index else { return nil }
                let before = max(TeamScoreBreakdown.Grade.okMinimum, ownedTeams[carry] ?? 0)
                let baseLift = max(0, min(score, ceiling) - before)
                let polishLift = canPolish ? max(0, min(score, polishCeiling) - max(before, ceiling)) / 2 : 0
                return baseLift + polishLift
            }
            let rawBreadth: Int
            if let score = teams[index], let family = unit.archetype?.family, let element = unit.agent?.attribute {
                let capped = min(score, ceiling)
                let floor = TeamScoreBreakdown.Grade.okMinimum
                let familyGain = max(0, capped - max(floor, bestByFamily[family] ?? floor))
                let elementGain = max(0, capped - max(floor, bestByElement[element] ?? floor))
                let potency = min(unit.strength.carry, fullCarry)
                let scaled = ((familyGain + elementGain / 2) * potency * potency) / (fullCarry * fullCarry)
                let titledBonus = unit.profile.titledCarry == true && scaled > 0 ? 8 : 0
                rawBreadth = scaled + titledBonus
            } else {
                rawBreadth = 0
            }
            let gaps = unit.coverage.filter { !coverage.contains($0) }
            let pick = PullRecommendation(agentID: id, gapsFilled: gaps, openedMatchups: opened,
                                          improvedMatchups: improved, hasCombatProfile: unit.hasProfile)
            let unmetSelfRequires = !unit.profile.requires.isEmpty && !unit.profile.requires.isSubset(of: ownedSupplies)
            // A deep roster gains nothing from a lower-tier carry whose only addition is an element or family.
            let redundantCarry = ownedSCarries >= 3 && gain == 0
                && unit.strength.rank < AgentCombatProfile.Tier.t0_5.strength.rank
            let breadth: Int = if pick.lift == .overlap || redundantCarry {
                0
            } else if unmetSelfRequires {
                rawBreadth / 4
            } else {
                rawBreadth
            }
            // A new carry can add a team even when an owned carry already clears the same bosses,
            // while support/stunner bottlenecks and mandatory enablers keep multi-team rosters balanced.
            let partnerGain = upgrades.sorted(by: >).prefix(2).reduce(0, +)
            let hasTeamLift = partnerGain > 0 || gain > 0
            // A Defense support answers the shortage too, but an owned one fits too few teams to end it.
            let isSupport = unit.profile.role == .support || unit.profile.role == .defense
            var scarcity = 0
            if ownedCarries >= 2 && hasTeamLift {
                if isSupport && ownedLimitedSupports < 2 {
                    scarcity += (2 - ownedLimitedSupports) * 14
                } else if unit.profile.role == .stunner && ownedLimitedStunners < 2 {
                    scarcity += (2 - ownedLimitedStunners) * 6
                }
            }
            let candidateSupplies = unit.profile.supplies.union(unit.profile.joinedSupplies)
            let enablerBonus = hasTeamLift && !unmetRequires.isDisjoint(with: candidateSupplies) ? 45 : 0
            let partnerTerm = partnerGain * bosses.count
            let breadthTerm = (breadth * breadthNum * bosses.count) / breadthDen
            let coreImpact = unit.profile.role == .carry ? max(partnerTerm, breadthTerm) : partnerTerm + breadthTerm
            let impact = coreImpact
                + (scarcity + enablerBonus) * bosses.count
                + gain
            return RankedPull(pick: pick, impact: impact, tier: unit.hasProfile ? unit.strength.rank : 0)
        }
        return ranked.sorted { lhs, rhs in
            lhs.priority == rhs.priority ? lhs.pick.agentID < rhs.pick.agentID : lhs.priority > rhs.priority
        }.map(\.pick)
    }
}

private struct RankedPull {
    let pick: PullRecommendation
    let impact: Int
    let tier: Int

    var priority: (Int, Int, Int, Int, Int, Int) {
        let category = switch pick.lift {
        case .opensMatchups: 4
        case .improvesTeams: 3
        case .fillsGap: 2
        case .overlap: 1
        case .awaitingProfile: 0
        }
        return (impact, tier, category, pick.openedMatchups.count, pick.improvedMatchups.count, pick.gapsFilled.count)
    }
}

private extension ScoringRoster {
    func bestScore(against stage: Stage, in legalTeams: [LegalTeam],
                   stopAt: Int = TeamScoreBreakdown.Grade.excellentMinimum) -> Int? {
        var best: Int?
        for team in legalTeams {
            guard team.canBeStrictLegal(against: stage) else { continue }
            let result = evaluate(team.slots, against: stage, strictOnly: true)
            if result.violations == 0 {
                let next = max(best ?? result.graded, result.graded)
                best = next
                if next >= stopAt { return next }
            }
        }
        return best
    }
}

private extension ScoringAgent {
    var coverage: [PullRecommendation.Gap] {
        guard let agent else { return [] }
        // A future specialty without a combat profile has no known role yet.
        if !hasProfile, ![.attack, .anomaly, .rupture, .stun, .support, .defense, .armorer].contains(agent.specialty) {
            return []
        }
        var gaps: [PullRecommendation.Gap] = []
        if profile.role == .carry { gaps.append(.carryAttribute(agent.attribute)) }
        if let archetype { gaps.append(.archetype(archetype)) }
        if profile.role != .unknown { gaps.append(.role(profile.role)) }
        return gaps
    }
}
