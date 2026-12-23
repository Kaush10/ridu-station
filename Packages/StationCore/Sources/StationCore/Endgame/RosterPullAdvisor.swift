public struct RosterPullAdvisor: Sendable {
    private let scorer: TeamScoringEngine
    private let bosses: [TeamScoringEngine.NamedBoss]

    /// Includes each catalog boss once. Saved Shiyu cycles add other enemies using their latest known affinities.
    public init(scorer: TeamScoringEngine = .init(), shiyuHistory: [ShiyuCycle] = [],
                currentAssault: DeadlyAssaultCycleBrief? = nil) {
        self.scorer = scorer
        var pool = scorer.bosses
        for stage in currentAssault?.stages ?? [] where stage.mode == .trial {
            let name = scorer.namedBoss(stage.bossName)?.name ?? stage.bossName
            let key = TeamCombatCatalog.bossKey(name)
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
        let matchups = bosses.compactMap { boss -> (name: String, stage: ScoringRoster.Stage, best: Int?)? in
            let stage = roster.prepare(boss.profile)
            let best = roster.bestScore(against: stage, owned: profiled)
            if let best, TeamScoreBreakdown.Grade(score: best) == .excellent { return nil }
            return (boss.name, stage, best)
        }

        let neutral = roster.prepare(BossMatchupProfile())
        let ownedTeams = roster.bestScoresByCarry(against: neutral, owned: profiled)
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
        let ranked = indices.compactMap { index -> RankedPull? in
            let unit = roster.units[index]
            guard let id = unit.id, eligible.contains(id) else { return nil }
            var gain = 0
            var opened: [String] = []
            var improved: [String] = []
            if unit.hasProfile, profiled.count >= 2 {
                for matchup in matchups {
                    guard let score = roster.bestScore(against: matchup.stage, owned: profiled, adding: index) else { continue }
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
            let teams = unit.hasProfile ? roster.bestScoresByCarry(against: neutral, owned: profiled, adding: index) : [:]
            let upgrades = teams.compactMap { carry, score -> Int? in
                guard carry != index else { return nil }
                let before = max(TeamScoreBreakdown.Grade.okMinimum, ownedTeams[carry] ?? 0)
                return max(0, min(score, TeamScoreBreakdown.Grade.excellentMinimum) - before)
            }
            let rawBreadth: Int
            if let score = teams[index], let family = unit.archetype?.family, let element = unit.agent?.attribute {
                let ceiling = min(score, TeamScoreBreakdown.Grade.excellentMinimum)
                let floor = TeamScoreBreakdown.Grade.okMinimum
                let familyGain = max(0, ceiling - max(floor, bestByFamily[family] ?? floor))
                let elementGain = max(0, ceiling - max(floor, bestByElement[element] ?? floor))
                rawBreadth = familyGain + elementGain / 2
            } else {
                rawBreadth = 0
            }
            let gaps = unit.coverage.filter { !coverage.contains($0) }
            let pick = PullRecommendation(agentID: id, gapsFilled: gaps, openedMatchups: opened,
                                          improvedMatchups: improved, hasCombatProfile: unit.hasProfile)
            let unmetSelfRequires = !unit.profile.requires.isEmpty && !unit.profile.requires.isSubset(of: ownedSupplies)
            let breadth: Int = if pick.lift == .overlap {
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
                    scarcity += (2 - ownedLimitedStunners) * 4
                }
            }
            let candidateSupplies = unit.profile.supplies.union(unit.profile.joinedSupplies)
            let enablerBonus = hasTeamLift && !unmetRequires.isDisjoint(with: candidateSupplies) ? 45 : 0
            let impact = partnerGain * bosses.count
                + (breadth * breadthNum * bosses.count) / breadthDen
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
        return (impact, category, tier, pick.openedMatchups.count, pick.improvedMatchups.count, pick.gapsFilled.count)
    }
}

private extension ScoringRoster {
    func bestScoresByCarry(against stage: Stage, owned: [Int], adding candidate: Int? = nil) -> [Int: Int] {
        var best: [Int: Int] = [:]
        forEachLegalTeam(against: stage, owned: owned, adding: candidate) { result in
            best[result.primary] = max(best[result.primary] ?? result.graded, result.graded)
        }
        return best
    }

    func bestScore(against stage: Stage, owned: [Int], adding candidate: Int? = nil,
                   stopAt: Int = TeamScoreBreakdown.Grade.excellentMinimum) -> Int? {
        var best: Int?
        TeamSlots.forEachUntil(pins: candidate.map { [$0] } ?? [], available: owned, size: 3) { slots in
            let result = evaluate(slots, against: stage, strictOnly: true)
            if result.violations == 0 {
                let next = max(best ?? result.graded, result.graded)
                best = next
                if next >= stopAt { return true }
            }
            return false
        }
        return best
    }

    private func forEachLegalTeam(against stage: Stage, owned: [Int], adding candidate: Int?, _ visit: (Evaluation) -> Void) {
        TeamSlots.forEach(pins: candidate.map { [$0] } ?? [], available: owned, size: 3) { slots in
            let result = evaluate(slots, against: stage, strictOnly: true)
            if result.violations == 0 { visit(result) }
        }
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
