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
        let indices = roster.activeSlots
        let ownedSlots = indices.filter { roster.units[$0].id.map(owned.contains) == true }
        let coverage = Set(ownedSlots.flatMap { roster.units[$0].coverage })
        let profiled = ownedSlots.filter { roster.units[$0].hasProfile }
        let neutral = roster.prepare(BossMatchupProfile())
        let useBitmask = roster.canUseBitmask
        let slotCount = roster.units.count
        var ownedTeams = Array(repeating: Int.min, count: slotCount)
        var ownedLegalTeams: [ScoringRoster.LegalTeam] = []
        roster.structurallyLegalTeams(
            pins: [], available: profiled, canUseBitmask: useBitmask, computeMask: false,
            neutral: neutral, bestByCarry: &ownedTeams, into: &ownedLegalTeams
        )
        var sortScratch: [ScoringRoster.LegalTeam] = []
        var countScratch: [Int] = []
        Self.sortDescendingByMaxBase(&ownedLegalTeams, scratch: &sortScratch, counts: &countScratch)
        let matchups = bosses.compactMap { boss -> (name: String, stage: ScoringRoster.Stage, best: Int?)? in
            let stage = roster.prepare(boss.profile)
            let best = roster.bestStrictScore(against: stage, in: ownedLegalTeams)
            if let best, TeamScoreBreakdown.Grade(score: best) == .excellent { return nil }
            return (boss.name, stage, best)
        }
        var bestByFamily: [AgentCombatProfile.Archetype: Int] = [:]
        var bestByElement: [Attribute: Int] = [:]
        for carry in 0..<slotCount {
            let score = ownedTeams[carry]
            guard score != Int.min else { continue }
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
        var ownedSuppliesMask: EffectMask = []
        var supplyCounts = Array(repeating: 0, count: 64)
        for slot in profiled {
            let unit = roster.units[slot]
            let mask = unit.baseSupplies.union(unit.baseJoinedSupplies)
            ownedSuppliesMask.formUnion(mask)
            var bits = mask.rawValue
            while bits != 0 {
                supplyCounts[bits.trailingZeroBitCount] &+= 1
                bits &= bits &- 1
            }
        }
        var unmetRequiresMask: EffectMask = []
        for slot in profiled {
            let unit = roster.units[slot]
            guard unit.profile.role == .carry && !unit.requires.isEmpty else { continue }
            let selfMask = unit.baseSupplies.union(unit.baseJoinedSupplies)
            var bits = unit.requires.rawValue
            while bits != 0 {
                let bit = bits.trailingZeroBitCount
                let neededByOther = supplyCounts[bit] &- ((selfMask.rawValue & (UInt64(1) &<< bit)) != 0 ? 1 : 0)
                if neededByOther <= 0 {
                    unmetRequiresMask.formUnion(EffectMask(rawValue: UInt64(1) &<< bit))
                }
                bits &= bits &- 1
            }
        }
        let (breadthNum, breadthDen): (Int, Int) = if ownedSCarries >= 3 {
            (4, 5)
        } else if ownedSCarries == 2 {
            (3, 4)
        } else {
            (1, 1)
        }
        let fullCarry = AgentCombatProfile.Tier.t0_5.strength.carry
        var candidateLegal: [ScoringRoster.LegalTeam] = []
        var teams = Array(repeating: Int.min, count: slotCount)
        let ranked = indices.compactMap { index -> RankedPull? in
            let unit = roster.units[index]
            guard let id = unit.id, eligible.contains(id) else { return nil }
            var gain = 0
            var opened: [String] = []
            var improved: [String] = []
            for s in 0..<slotCount { teams[s] = Int.min }
            if unit.hasProfile, profiled.count >= 2 {
                roster.structurallyLegalTeams(
                    pins: [index], available: profiled, canUseBitmask: useBitmask, computeMask: false,
                    neutral: neutral, bestByCarry: &teams, into: &candidateLegal
                )
                if !matchups.isEmpty && !candidateLegal.isEmpty {
                    Self.sortDescendingByMaxBase(&candidateLegal, scratch: &sortScratch, counts: &countScratch)
                    for matchup in matchups {
                        guard let score = roster.bestStrictScore(against: matchup.stage, in: candidateLegal) else { continue }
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
            var top1 = 0
            var top2 = 0
            for carry in 0..<slotCount {
                let score = teams[carry]
                guard score != Int.min, carry != index else { continue }
                let ownedScore = ownedTeams[carry]
                let before = max(TeamScoreBreakdown.Grade.okMinimum, ownedScore == Int.min ? 0 : ownedScore)
                let baseLift = max(0, min(score, ceiling) - before)
                let polishLift = canPolish ? max(0, min(score, polishCeiling) - max(before, ceiling)) / 2 : 0
                let lift = baseLift + polishLift
                if lift >= top1 {
                    top2 = top1
                    top1 = lift
                } else if lift > top2 {
                    top2 = lift
                }
            }
            let rawBreadth: Int
            let candidateSelfScore = teams[index]
            if candidateSelfScore != Int.min, let family = unit.archetype?.family, let element = unit.agent?.attribute {
                let capped = min(candidateSelfScore, ceiling)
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
            let unmetSelfRequires = !unit.requires.isEmpty && !unit.requires.isSubset(of: ownedSuppliesMask)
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
            let partnerGain = top1 + top2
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
            let candidateSupplies = unit.baseSupplies.union(unit.baseJoinedSupplies)
            let enablerBonus = hasTeamLift && !unmetRequiresMask.isDisjoint(with: candidateSupplies) ? 45 : 0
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

    private static func sortDescendingByMaxBase(
        _ teams: inout [ScoringRoster.LegalTeam],
        scratch: inout [ScoringRoster.LegalTeam],
        counts: inout [Int]
    ) {
        let n = teams.count
        guard n > 1 else { return }
        if n <= 32 {
            teams.sort { $0.maxBaseScore > $1.maxBaseScore }
            return
        }
        var minScore = Int.max
        var maxScore = Int.min
        var sentinelCount = 0
        for i in 0..<n {
            let s = teams[i].maxBaseScore
            if s == .max {
                sentinelCount &+= 1
            } else {
                let v = Int(s)
                if v < minScore { minScore = v }
                if v > maxScore { maxScore = v }
            }
        }
        if minScore > maxScore { return }
        let span = maxScore &- minScore &+ 1
        if span > 1024 {
            teams.sort { $0.maxBaseScore > $1.maxBaseScore }
            return
        }
        let buckets = span &+ 1
        if counts.count < buckets {
            counts = Array(repeating: 0, count: buckets)
        } else {
            for b in 0..<buckets { counts[b] = 0 }
        }
        counts[0] = sentinelCount
        teams.withUnsafeBufferPointer { src in
            guard let srcPtr = src.baseAddress else { return }
            counts.withUnsafeMutableBufferPointer { cBuf in
                guard let cPtr = cBuf.baseAddress else { return }
                for i in 0..<n {
                    let s = srcPtr[i].maxBaseScore
                    if s != .max {
                        cPtr[1 &+ (maxScore &- Int(s))] &+= 1
                    }
                }
                var offset = 0
                for b in 0..<buckets {
                    let c = cPtr[b]
                    cPtr[b] = offset
                    offset &+= c
                }
                let firstElem = srcPtr[0]
                if scratch.count < n {
                    scratch = Array(repeating: firstElem, count: n)
                }
                scratch.withUnsafeMutableBufferPointer { dst in
                    guard let dstPtr = dst.baseAddress else { return }
                    for i in 0..<n {
                        let item = srcPtr[i]
                        let bucket = item.maxBaseScore == .max ? 0 : (1 &+ (maxScore &- Int(item.maxBaseScore)))
                        let pos = cPtr[bucket]
                        cPtr[bucket] = pos &+ 1
                        dstPtr[pos] = item
                    }
                }
            }
        }
        teams.withUnsafeMutableBufferPointer { dst in
            scratch.withUnsafeBufferPointer { src in
                guard let dstPtr = dst.baseAddress, let srcPtr = src.baseAddress else { return }
                for i in 0..<n { dstPtr[i] = srcPtr[i] }
            }
        }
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
