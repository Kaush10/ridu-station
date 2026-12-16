import Foundation
import StationCore

public struct EndgameAfterglowBeat: Hashable, Identifiable, Sendable {
    public enum Kind: Int, Hashable, Comparable, Sendable {
        case newBest = 0
        case thirdStar = 1
        case starUp = 2

        public static func < (lhs: Kind, rhs: Kind) -> Bool {
            lhs.rawValue < rhs.rawValue
        }
    }

    public let id: String
    public let boss: EndgameBossCard
    public let kind: Kind
    public let previousStars: Int
    public let newStars: Int
    public let previousScore: Int
    public let newScore: Int
    public let allTimePriorBest: Int?
    public let agentIDs: [AgentID]

    public var deltaScore: Int { newScore - previousScore }
    public var deltaStars: Int { newStars - previousStars }
    public var isNewBest: Bool { kind == .newBest }
    public var isRerun: Bool { previousScore > 0 || previousStars > 0 }
}

public struct EndgameTrophyShelfEntry: Hashable, Identifiable, Sendable {
    public let id: Int
    public let stars: Int
    public let score: Int
    public let opens: Date
    public let closes: Date
    public let isCurrent: Bool
}

public struct EndgameAfterglowPlan: Hashable, Sendable {
    public let cycleID: Int
    public let opens: Date
    public let closes: Date
    public let bosses: [EndgameBossCard]
    public private(set) var beats: [EndgameAfterglowBeat]
    public let includesCycleComplete: Bool
    public let baselineCycleScore: Int
    public let finalCycleScore: Int
    public let baselineBossStars: [Int]
    public let finalBossStars: [Int]
    public let lastCycleChange: Int?
    public let spotlightBoss: EndgameBossCard?
    public let spotlightAgentIDs: [AgentID]
    public let shelfEntries: [EndgameTrophyShelfEntry]
    public let shelfSummary: String
    public let newBestKeys: Set<String>
    public let newBestDeltasByKey: [String: Int]
    public let sealedBossKeys: Set<String>
    public let baselineRunsByKey: [String: EndgameAfterglowRecord.RunBaseline]

    func starting(with boss: String?) -> Self {
        guard let boss, let index = beats.firstIndex(where: { $0.id == EndgameAfterglowRecord.bossKey(boss) }),
              index != beats.startIndex else { return self }
        var ordered = self
        let first = ordered.beats.remove(at: index)
        ordered.beats.insert(first, at: 0)
        return ordered
    }

    var revealTitle: String {
        switch beats.count {
        case 0: "9 of 9 ready"
        case 1: "New result ready"
        default: "\(beats.count) new results ready"
        }
    }

    public var hasPendingCeremony: Bool {
        !beats.isEmpty || includesCycleComplete
    }

    public var revealedCycleScore: Int {
        guard !sealedBossKeys.isEmpty else { return finalCycleScore }
        return baselineCycleScore
    }

    public var revealedCycleStars: Int {
        guard !sealedBossKeys.isEmpty else { return finalBossStars.reduce(0, +) }
        return baselineBossStars.reduce(0, +)
    }

    public func isSealed(boss name: String) -> Bool {
        sealedBossKeys.contains(EndgameAfterglowRecord.bossKey(name))
    }

    public func isNewBest(boss name: String) -> Bool {
        newBestKeys.contains(EndgameAfterglowRecord.bossKey(name))
    }

    public func baseline(for bossName: String) -> EndgameAfterglowRecord.RunBaseline? {
        baselineRunsByKey[EndgameAfterglowRecord.bossKey(bossName)]
    }

    public func beat(for bossName: String) -> EndgameAfterglowBeat? {
        let key = EndgameAfterglowRecord.bossKey(bossName)
        return beats.first { $0.id == key }
    }

    public static func detect(cycle: AssaultCycle, bosses: [EndgameBossCard], last: EndgameArchiveRow?,
                              archivedAssault: [AssaultCycle], record: EndgameAfterglowRecord?) -> EndgameAfterglowPlan {
        let primaryBosses = Array(bosses.filter { !$0.isAdversity }.prefix(3))
        let effectiveRecord = record ?? EndgameAfterglowRecord.seeded(from: cycle)
        let priorCycles = archivedAssault.filter { $0.id != cycle.id && $0.opens < cycle.opens }

        var beats: [EndgameAfterglowBeat] = []
        var baselineRunsByKey = effectiveRecord.baselineRuns
        var finalStarsList: [Int] = []

        for boss in primaryBosses {
            let key = EndgameAfterglowRecord.bossKey(boss.name)
            let run = boss.run
            let currentStars = run?.stars ?? 0
            let currentScore = run?.score ?? 0
            finalStarsList.append(currentStars)

            let baseline = effectiveRecord.baselineRuns[key]
            let prevStars = baseline?.stars ?? 0
            let prevScore = baseline?.score ?? 0
            let isFirstAttemptInKnownCycle = record != nil && baseline == nil && (currentStars > 0 || currentScore > 0)
            let hasJump = (currentStars > prevStars || currentScore > prevScore) && (baseline != nil || isFirstAttemptInKnownCycle)

            let historicalBest = priorCycles.flatMap(\.runs)
                .filter { EndgameAfterglowRecord.bossKey($0.boss) == key }
                .map(\.score)
                .max()
            let priorRecord = [historicalBest, prevScore > 0 ? prevScore : nil].compactMap { $0 }.max()
            let beatsAllTime = currentScore > 0 && priorRecord.map { currentScore > $0 } ?? false

            let beatKind: EndgameAfterglowBeat.Kind?
            if hasJump && beatsAllTime {
                beatKind = .newBest
            } else if hasJump && currentStars >= 3 && prevStars < 3 {
                beatKind = .thirdStar
            } else if hasJump && currentStars > prevStars {
                beatKind = .starUp
            } else {
                beatKind = nil
            }

            if let beatKind {
                let orderedAgents = cycle.runs
                    .first { EndgameAfterglowRecord.bossKey($0.boss) == key }?
                    .team?.agents.map(\.id) ?? []
                beats.append(EndgameAfterglowBeat(
                    id: key,
                    boss: boss,
                    kind: beatKind,
                    previousStars: prevStars,
                    newStars: currentStars,
                    previousScore: prevScore,
                    newScore: currentScore,
                    allTimePriorBest: historicalBest,
                    agentIDs: orderedAgents
                ))
            }
        }

        beats.sort { lhs, rhs in
            if lhs.kind != rhs.kind { return lhs.kind < rhs.kind }
            if lhs.deltaScore != rhs.deltaScore { return lhs.deltaScore > rhs.deltaScore }
            return lhs.newScore > rhs.newScore
        }

        let alreadyAcknowledgedBestScore = effectiveRecord.newBestBosses
            .compactMap { effectiveRecord.baselineRuns[$0]?.score }
            .max() ?? 0
        var assignedHeadlineNewBest = false
        beats = beats.compactMap { beat in
            guard beat.kind == .newBest else { return beat }
            if !assignedHeadlineNewBest, beat.newScore >= alreadyAcknowledgedBestScore {
                assignedHeadlineNewBest = true
                return beat
            }
            let downgradedKind: EndgameAfterglowBeat.Kind?
            if beat.newStars >= 3 && beat.previousStars < 3 {
                downgradedKind = .thirdStar
            } else if beat.newStars > beat.previousStars {
                downgradedKind = .starUp
            } else {
                downgradedKind = nil
            }
            guard let downgradedKind else { return nil }
            return EndgameAfterglowBeat(
                id: beat.id,
                boss: beat.boss,
                kind: downgradedKind,
                previousStars: beat.previousStars,
                newStars: beat.newStars,
                previousScore: beat.previousScore,
                newScore: beat.newScore,
                allTimePriorBest: beat.allTimePriorBest,
                agentIDs: beat.agentIDs
            )
        }

        let sealedKeys = Set(beats.map(\.id))
        var baselineStarsList: [Int] = []
        var baselineScoreTotal = 0
        for boss in primaryBosses {
            let key = EndgameAfterglowRecord.bossKey(boss.name)
            if let beat = beats.first(where: { $0.id == key }) {
                baselineRunsByKey[key] = EndgameAfterglowRecord.RunBaseline(stars: beat.previousStars, score: beat.previousScore)
                baselineStarsList.append(beat.previousStars)
                baselineScoreTotal += beat.previousScore
            } else {
                baselineStarsList.append(boss.run?.stars ?? 0)
                baselineScoreTotal += boss.run?.score ?? 0
            }
        }

        let includesCycleComplete = cycle.stars >= AssaultCycle.maxStars && !effectiveRecord.cycleCompleteRevealed
        let newBestKeys = effectiveRecord.newBestBosses.union(beats.filter(\.isNewBest).map(\.id))
        var newBestDeltas = effectiveRecord.newBestDeltas
        for beat in beats where beat.isNewBest && beat.deltaScore > 0 {
            newBestDeltas[beat.id] = max(newBestDeltas[beat.id] ?? 0, beat.deltaScore)
        }

        let spotlight = beats.first(where: \.isNewBest)?.boss
            ?? primaryBosses.first { effectiveRecord.newBestBosses.contains(EndgameAfterglowRecord.bossKey($0.name)) }
            ?? beats.first?.boss
            ?? primaryBosses.max { ($0.run?.score ?? 0) < ($1.run?.score ?? 0) }
        let spotlightKey = spotlight.map { EndgameAfterglowRecord.bossKey($0.name) }
        let spotlightAgents = spotlightKey.flatMap { key in
            cycle.runs.first { EndgameAfterglowRecord.bossKey($0.boss) == key }?.team?.agents.map(\.id)
        } ?? []

        let currentEntry = EndgameTrophyShelfEntry(id: cycle.id, stars: cycle.stars, score: cycle.score,
                                                   opens: cycle.opens, closes: cycle.closes, isCurrent: true)
        let priorEntries = priorCycles
            .sorted { ($0.opens, $0.id) > ($1.opens, $1.id) }
            .prefix(2)
            .map {
                EndgameTrophyShelfEntry(id: $0.id, stars: $0.stars, score: $0.score,
                                        opens: $0.opens, closes: $0.closes, isCurrent: false)
            }
        let priorNineCount = priorCycles.count { $0.stars >= AssaultCycle.maxStars }
        let shelfSummary: String
        if cycle.stars >= AssaultCycle.maxStars {
            shelfSummary = priorNineCount == 0
                ? "First 9 of 9 on the shelf"
                : "\(ordinal(priorNineCount + 1)) 9 of 9 on the shelf"
        } else if priorEntries.isEmpty {
            shelfSummary = "First cycle on the shelf"
        } else {
            shelfSummary = "Kept on this phone"
        }

        return EndgameAfterglowPlan(
            cycleID: cycle.id,
            opens: cycle.opens,
            closes: cycle.closes,
            bosses: primaryBosses,
            beats: beats,
            includesCycleComplete: includesCycleComplete,
            baselineCycleScore: baselineScoreTotal,
            finalCycleScore: cycle.score,
            baselineBossStars: baselineStarsList,
            finalBossStars: finalStarsList,
            lastCycleChange: last?.score.map { cycle.score - $0 },
            spotlightBoss: spotlight,
            spotlightAgentIDs: spotlightAgents,
            shelfEntries: [currentEntry] + priorEntries,
            shelfSummary: shelfSummary,
            newBestKeys: newBestKeys,
            newBestDeltasByKey: newBestDeltas,
            sealedBossKeys: sealedKeys,
            baselineRunsByKey: baselineRunsByKey
        )
    }

    private static func ordinal(_ n: Int) -> String {
        let mod100 = n % 100
        if (11...13).contains(mod100) { return "\(n)th" }
        switch n % 10 {
        case 1: return "\(n)st"
        case 2: return "\(n)nd"
        case 3: return "\(n)rd"
        default: return "\(n)th"
        }
    }
}

extension AssaultCycle {
    func revealed(by plan: EndgameAfterglowPlan) -> AssaultCycle {
        let visible = runs.compactMap { run -> Run? in
            guard let beat = plan.beat(for: run.boss) else { return run }
            guard beat.previousStars > 0 || beat.previousScore > 0 else { return nil }
            // The baseline has no team or rank. The new run's lineup may be different.
            return Run(boss: run.boss, stars: beat.previousStars, score: beat.previousScore,
                       bossIcon: run.bossIcon, bossArt: run.bossArt, maxScore: run.maxScore,
                       bossArtCandidates: run.bossArtCandidates)
        }
        return AssaultCycle(id: id, opens: opens, closes: closes, stars: plan.revealedCycleStars,
                            score: plan.revealedCycleScore, runs: visible, totalMaxScore: totalMaxScore,
                            roomMaxScore: roomMaxScore, hasHard: hasHard, hardChallenges: hardChallenges,
                            hardRankPercent: hardRankPercent)
    }
}
