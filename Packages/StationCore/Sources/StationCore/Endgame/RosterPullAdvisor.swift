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

    /// Each unowned candidate is a separate hypothetical pull. Omit candidates to consider the whole catalog.
    public func recommendations(for owned: Set<AgentID>, candidates: Set<AgentID>? = nil) -> [PullRecommendation] {
        let eligible = (candidates ?? scorer.agentIDs).subtracting(owned).filter(scorer.contains)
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
        let bestOwned = ownedTeams.values.max()
        let ranked = indices.compactMap { index -> RankedPull? in
            let unit = roster.units[index]
            guard let id = unit.id, eligible.contains(id) else { return nil }
            var gain = 0
            var opened: [String] = []
            var improved: [String] = []
            if unit.hasProfile, profiled.count >= 2 {
                for matchup in matchups {
                    guard let score = roster.bestScore(against: matchup.stage, owned: profiled, adding: index) else { continue }
                    gain += max(0, min(score, TeamScoreBreakdown.Grade.excellentMinimum) - (matchup.best ?? 0))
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
                let before = ownedTeams[carry] ?? bestOwned
                guard let before else { return nil }
                return max(0, min(score, TeamScoreBreakdown.Grade.excellentMinimum) - before)
            }
            let gaps = unit.coverage.filter { !coverage.contains($0) }
            let pick = PullRecommendation(agentID: id, gapsFilled: gaps, openedMatchups: opened,
                                          improvedMatchups: improved, hasCombatProfile: unit.hasProfile)
            // Average the partner gains across three carry slots and the boss gains across encounters.
            let impact = upgrades.sorted(by: >).prefix(3).reduce(0, +) * bosses.count + gain * 3
            return RankedPull(pick: pick, impact: impact, tier: unit.hasProfile ? unit.tier : 0)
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
        return (category, pick.openedMatchups.count, impact, pick.improvedMatchups.count, tier, pick.gapsFilled.count)
    }
}

private extension ScoringRoster {
    func bestScoresByCarry(against stage: Stage, owned: [Int], adding candidate: Int? = nil) -> [Int: Int] {
        var best: [Int: Int] = [:]
        forEachLegalTeam(against: stage, owned: owned, adding: candidate) { result in
            best[result.primary] = max(best[result.primary] ?? result.score, result.score)
        }
        return best
    }

    func bestScore(against stage: Stage, owned: [Int], adding candidate: Int? = nil) -> Int? {
        var best: Int?
        forEachLegalTeam(against: stage, owned: owned, adding: candidate) { best = max(best ?? $0.score, $0.score) }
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
