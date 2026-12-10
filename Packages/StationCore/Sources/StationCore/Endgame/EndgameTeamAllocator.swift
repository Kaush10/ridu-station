public struct EndgameTeamAllocator: Sendable {
    public struct Encounter: Hashable, Sendable {
        public let id: String
        public let profile: BossMatchupProfile
        public let pins: Set<AgentID>

        public init(id: String, profile: BossMatchupProfile, pins: Set<AgentID> = []) {
            self.id = id
            self.profile = profile
            self.pins = pins
        }
    }

    public enum Mode: Sendable {
        case ranked
        case creative(scoreFloor: Int? = nil)
    }

    public enum InputError: Error, Equatable, Sendable {
        case cancelled
        case invalidEncounterCount(Int)
        case duplicateEncounter(String)
        case tooManyPins(encounterID: String)
        case pinUnavailable(AgentID)
        case reusedPin(AgentID)
        case invalidCycleID
        case unknownPinRoom(Int)
        case missingShiyuHalves(frontier: Int)
    }

    public struct Team: Hashable, Sendable {
        public let encounterID: String
        public let agents: [AgentID]
        public let breakdown: TeamScoreBreakdown
    }

    public struct Option: Hashable, Sendable {
        public let rank: Int
        public let teams: [Team]
        public let score: Int
    }

    public struct Result: Hashable, Sendable {
        public enum Source: String, Sendable {
            case strict, greedyFallback
        }

        public let source: Source
        public let options: [Option]
        public let unknownRosterAgents: [AgentID]
    }

    let scorer: TeamScoringEngine

    public init(scorer: TeamScoringEngine = .init()) { self.scorer = scorer }

    public func allocate(roster: AgentRoster, encounters: [Encounter], limit: Int = 10,
                         mode: Mode = .ranked) throws(InputError) -> Result {
        try allocate(roster: roster.ownedIDs, levels: roster.levels, encounters: encounters, limit: limit, mode: mode)
    }

    /// With levels, agents below the roster's highest level score lower, so built agents win ties of fit.
    public func allocate(roster: Set<AgentID>, levels: [AgentID: Int] = [:], encounters: [Encounter], limit: Int = 10,
                         mode: Mode = .ranked) throws(InputError) -> Result {
        guard !Task.isCancelled else { throw .cancelled }
        guard (1...3).contains(encounters.count) else { throw .invalidEncounterCount(encounters.count) }
        var encounterIDs: Set<String> = []
        var pinned: Set<AgentID> = []
        for encounter in encounters {
            guard encounterIDs.insert(encounter.id).inserted else { throw .duplicateEncounter(encounter.id) }
            guard encounter.pins.count <= 3 else { throw .tooManyPins(encounterID: encounter.id) }
            for pin in encounter.pins.sorted() {
                guard roster.contains(pin), scorer.contains(pin) else { throw .pinUnavailable(pin) }
                guard pinned.insert(pin).inserted else { throw .reusedPin(pin) }
            }
        }

        let unknown = roster.filter { !scorer.contains($0) }.sorted()
        guard limit > 0 else { return Result(source: .strict, options: [], unknownRosterAgents: unknown) }

        let scoring = scorer.prepare(roster, levels: levels)
        let indices = scoring.units.indices.dropFirst()
        let unpinned = indices.filter { scoring.units[$0].id.map(pinned.contains) != true }
        let pins = encounters.map { encounter in
            indices.filter { scoring.units[$0].id.map(encounter.pins.contains) == true }
        }
        let stages = encounters.map { scoring.prepare($0.profile) }
        let strictLists: [[Candidate]] = try stages.indices.map { room throws(InputError) in
            guard !Task.isCancelled else { throw .cancelled }
            var candidates: [Candidate] = []
            if pins[room].count + unpinned.count >= 3 {
                TeamSlots.forEach(pins: pins[room], available: unpinned, size: 3) { slots in
                    let evaluation = scoring.evaluate(slots, against: stages[room], strictOnly: true)
                    if evaluation.violations == 0 {
                        candidates.append(Candidate(slots: slots, score: evaluation.score,
                                                    archetype: scoring.archetype(at: evaluation.primary)))
                    }
                }
            }
            return candidates.sorted(by: Candidate.precedes)
        }

        let searchOrder = stages.indices.sorted {
            (strictLists[$0].count, -pins[$0].count, $0) < (strictLists[$1].count, -pins[$1].count, $1)
        }
        let lists = searchOrder.map { strictLists[$0] }
        let strict: [Combination]
        let strictExists: Bool
        switch mode {
        case .ranked:
            strict = Self.bestCombinations(lists, limit: limit)
            strictExists = !strict.isEmpty
        case let .creative(scoreFloor):
            if let best = Self.bestCombinations(lists, limit: 1).first {
                strictExists = true
                let floor = scoreFloor ?? best.score - 12 * encounters.count
                strict = Self.creativeCombinations(lists, limit: limit, floor: floor)
            } else {
                strictExists = false
                strict = []
            }
        }

        guard !Task.isCancelled else { throw .cancelled }
        if strictExists {
            let options = strict.enumerated().map { offset, combination in
                let teams = zip(searchOrder, combination.teams).map { room, candidate in
                    (room, Self.team(candidate.slots, room: room, encounters: encounters,
                                     scoring: scoring, stages: stages, mode: .strict))
                }
                return Option(rank: offset + 1, teams: teams.sorted { $0.0 < $1.0 }.map(\.1), score: combination.score)
            }
            return Result(source: .strict, options: options, unknownRosterAgents: unknown)
        }

        let order = stages.indices.sorted {
            (-pins[$0].count, strictLists[$0].count, $0) < (-pins[$1].count, strictLists[$1].count, $1)
        }
        let fallback = Self.greedy(pins: pins, available: unpinned, order: order, scoring: scoring, stages: stages)
        guard !Task.isCancelled else { throw .cancelled }
        let teams = fallback.enumerated().map { room, slots in
            Self.team(slots, room: room, encounters: encounters, scoring: scoring, stages: stages, mode: .lenient)
        }
        let option = Option(rank: 1, teams: teams, score: teams.reduce(0) { $0 + $1.breakdown.score })
        return Result(source: .greedyFallback, options: [option], unknownRosterAgents: unknown)
    }

    private struct Candidate {
        let slots: TeamSlots
        let score: Int
        let archetype: AgentCombatProfile.Archetype?

        static func precedes(_ lhs: Self, _ rhs: Self) -> Bool {
            lhs.score == rhs.score ? lhs.slots < rhs.slots : lhs.score > rhs.score
        }
    }

    private struct Combination {
        let teams: [Candidate]
        let score: Int

        static func precedes(_ lhs: Self, _ rhs: Self) -> Bool {
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            return lhs.teams.lexicographicallyPrecedes(rhs.teams, by: Candidate.precedes)
        }
    }

    private static func bestCombinations(_ lists: [[Candidate]], limit: Int, floor: Int = Int.min) -> [Combination] {
        guard lists.allSatisfy({ !$0.isEmpty }) else { return [] }
        var best: [Combination] = []
        var chosen: [Candidate] = []
        var remainingBest = Array(repeating: 0, count: lists.count + 1)
        for depth in lists.indices.reversed() {
            remainingBest[depth] = remainingBest[depth + 1] + lists[depth][0].score
        }

        func search(depth: Int, score: Int) {
            if depth == lists.count {
                let combination = Combination(teams: chosen, score: score)
                let position = best.firstIndex { combination.score > $0.score } ?? best.endIndex
                best.insert(combination, at: position)
                if best.count > limit { best.removeLast() }
                return
            }
            for candidate in lists[depth] {
                if Task.isCancelled { return }
                let upperBound = score + candidate.score + remainingBest[depth + 1]
                if upperBound < floor || (best.count == limit && upperBound <= best[best.count - 1].score) { break }
                if chosen.contains(where: { candidate.slots.overlaps($0.slots) }) { continue }
                chosen.append(candidate)
                search(depth: depth + 1, score: score + candidate.score)
                chosen.removeLast()
            }
        }

        search(depth: 0, score: 0)
        return best
    }

    private static func creativeCombinations(_ lists: [[Candidate]], limit: Int, floor: Int) -> [Combination] {
        let buckets = lists.map { list in
            Dictionary(grouping: list, by: \.archetype).values.sorted { Candidate.precedes($0[0], $1[0]) }
        }
        var chosen: [[Candidate]] = []
        var best: [Combination] = []

        func search(_ depth: Int, upperBound: Int) {
            if depth == buckets.count {
                let cutoff = best.count == limit ? max(floor, best[best.count - 1].score) : floor
                if let match = bestCombinations(chosen, limit: 1, floor: cutoff).first {
                    let position = best.firstIndex { Combination.precedes(match, $0) } ?? best.endIndex
                    best.insert(match, at: position)
                    if best.count > limit { best.removeLast() }
                }
                return
            }
            for bucket in buckets[depth] {
                if Task.isCancelled { return }
                let bound = upperBound - lists[depth][0].score + bucket[0].score
                let cutoff = best.count == limit ? max(floor, best[best.count - 1].score) : floor
                if bound < cutoff { break }
                chosen.append(bucket)
                search(depth + 1, upperBound: bound)
                chosen.removeLast()
            }
        }
        search(0, upperBound: lists.reduce(0) { $0 + $1[0].score })
        return best
    }

    private static func greedy(pins: [[Int]], available: [Int], order: [Int], scoring: ScoringRoster,
                               stages: [ScoringRoster.Stage]) -> [TeamSlots] {
        var slotsByRoom = pins.map(\.count)
        var unclaimed = available.count
        for fill in 1...3 {
            for room in order where slotsByRoom[room] < fill && unclaimed > 0 {
                slotsByRoom[room] += 1
                unclaimed -= 1
            }
        }
        var remaining = available
        var teams = Array(repeating: TeamSlots(0, 0, 0), count: order.count)
        for room in order {
            if Task.isCancelled { break }
            var bestScore = Int.min
            TeamSlots.forEach(pins: pins[room], available: remaining, size: slotsByRoom[room]) { slots in
                let score = scoring.evaluate(slots, against: stages[room]).score
                if score > bestScore || (score == bestScore && slots < teams[room]) {
                    bestScore = score
                    teams[room] = slots
                }
            }
            let used = teams[room].members
            remaining.removeAll(where: used.contains)
        }
        // Reassign unpinned agents or whole squads while the total improves.
        func total(_ plan: [TeamSlots]) -> Int {
            plan.indices.reduce(0) { $0 + scoring.evaluate(plan[$1], against: stages[$1]).score }
        }
        var score = total(teams)
        while !Task.isCancelled {
            let movable = teams.indices.flatMap { room in
                teams[room].members.filter { !pins[room].contains($0) }.map { (room: room, member: $0) }
            }
            var best = teams
            let previous = score
            for left in teams.indices where pins[left].isEmpty {
                for right in teams.indices.dropFirst(left + 1)
                    where pins[right].isEmpty && slotsByRoom[left] == slotsByRoom[right] {
                    var trial = teams
                    trial.swapAt(left, right)
                    let value = total(trial)
                    if value > score {
                        best = trial
                        score = value
                    }
                }
            }
            for (offset, left) in movable.enumerated() {
                for right in movable.dropFirst(offset + 1) where left.room != right.room {
                    var trial = teams
                    trial[left.room] = teams[left.room].replacing(left.member, with: right.member)
                    trial[right.room] = teams[right.room].replacing(right.member, with: left.member)
                    let value = total(trial)
                    if value > score {
                        best = trial
                        score = value
                    }
                }
            }
            guard score > previous else { break }
            teams = best
        }
        return teams
    }

    private static func team(_ slots: TeamSlots, room: Int, encounters: [Encounter], scoring: ScoringRoster,
                             stages: [ScoringRoster.Stage], mode: TeamScoringMode) -> Team {
        let order = scoring.deploymentOrder(slots, against: stages[room])
        return Team(encounterID: encounters[room].id, agents: order.compactMap { scoring.units[$0].id },
                    breakdown: scoring.breakdown(slots, against: stages[room], mode: mode, deployment: order))
    }
}
