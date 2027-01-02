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
        let indices = scoring.activeSlots
        let unpinned = indices.filter { scoring.units[$0].id.map(pinned.contains) != true }
        let pins = encounters.map { encounter in
            indices.filter { scoring.units[$0].id.map(encounter.pins.contains) == true }
        }
        let stages = encounters.map { scoring.prepare($0.profile) }
        let canUseBitmask = scoring.canUseBitmask
        var legalCache: [[Int]: [ScoringRoster.LegalTeam]] = [:]
        var unusedBestByCarry: [Int] = []
        var roomLegalTeams: [[ScoringRoster.LegalTeam]] = []
        roomLegalTeams.reserveCapacity(stages.count)
        var topLists: [[Candidate]] = []
        topLists.reserveCapacity(stages.count)
        var creativeExtras: [[Candidate]] = []
        creativeExtras.reserveCapacity(stages.count)
        var fullCounts: [Int] = []
        fullCounts.reserveCapacity(stages.count)
        var maxGraded: [Int] = []
        maxGraded.reserveCapacity(stages.count)
        let windowMargin = 20
        let scanMargin: Int = switch mode {
        case .ranked: windowMargin
        case .creative(let scoreFloor): scoreFloor == nil ? max(windowMargin, 12 * encounters.count + 16) : windowMargin
        }

        for room in stages.indices {
            guard !Task.isCancelled else { throw .cancelled }
            let roomPins = pins[room]
            guard roomPins.count + unpinned.count >= 3 else {
                roomLegalTeams.append([])
                topLists.append([])
                creativeExtras.append([])
                fullCounts.append(0)
                maxGraded.append(Int.min)
                continue
            }
            let legalTeams: [ScoringRoster.LegalTeam]
            if let cached = legalCache[roomPins] {
                legalTeams = cached
            } else {
                var computed: [ScoringRoster.LegalTeam] = []
                scoring.structurallyLegalTeams(
                    pins: roomPins, available: unpinned, canUseBitmask: canUseBitmask,
                    neutral: nil, bestByCarry: &unusedBestByCarry, into: &computed
                )
                legalCache[roomPins] = computed
                legalTeams = computed
            }
            roomLegalTeams.append(legalTeams)
            let stage = stages[room]
            let useWindow = legalTeams.count > 512
            var window: [Candidate] = []
            window.reserveCapacity(useWindow ? 512 : legalTeams.count)
            let summary = scoring.scoreStrictLegal(
                legalTeams, against: stage,
                slidingMargin: useWindow ? scanMargin : nil
            ) { slots, mask, graded, score, tier, primary in
                window.append(Candidate(
                    slots: slots, mask: mask, graded: graded, score: score,
                    tier: tier, archetype: scoring.archetype(at: primary)
                ))
            }
            var extras: [Candidate] = []
            if useWindow && summary.fullCount > 0 {
                let topCutoff = summary.maxGraded &- windowMargin
                if scanMargin > windowMargin {
                    let scanCutoff = summary.maxGraded &- scanMargin
                    var topOnly: [Candidate] = []
                    topOnly.reserveCapacity(min(window.count, 256))
                    extras.reserveCapacity(window.count)
                    for candidate in window {
                        if candidate.graded >= topCutoff {
                            topOnly.append(candidate)
                        } else if candidate.graded >= scanCutoff {
                            extras.append(candidate)
                        }
                    }
                    window = topOnly
                } else {
                    window.removeAll { $0.graded < topCutoff }
                }
            }
            window.sort(by: Candidate.precedes)
            topLists.append(window)
            creativeExtras.append(extras)
            fullCounts.append(summary.fullCount)
            maxGraded.append(summary.maxGraded)
        }

        let allRoomsHaveCandidates = fullCounts.allSatisfy { $0 > 0 }

        func resolveOrderAndRanked(targetLimit: Int) -> (order: [Int], combos: [Combination]) {
            guard allRoomsHaveCandidates else { return ([], []) }
            let sumMax = maxGraded.reduce(0, +)
            if let order = Self.trySearchOrder(topLists, fullCounts: fullCounts, encounters: encounters) {
                let orderedTop = order.map { topLists[$0] }
                let combos = Self.bestCombinations(orderedTop, limit: targetLimit, useBitmask: canUseBitmask)
                let allComplete = topLists.indices.allSatisfy { topLists[$0].count == fullCounts[$0] }
                if allComplete || (combos.count == targetLimit && combos[targetLimit &- 1].graded >= sumMax &- windowMargin) {
                    return (order, combos)
                }
            }
            var fullLists: [[Candidate]] = []
            fullLists.reserveCapacity(stages.count)
            for room in stages.indices {
                var all: [Candidate] = []
                all.reserveCapacity(fullCounts[room])
                _ = scoring.scoreStrictLegal(roomLegalTeams[room], against: stages[room]) { slots, mask, graded, score, tier, primary in
                    all.append(Candidate(
                        slots: slots, mask: mask, graded: graded, score: score,
                        tier: tier, archetype: scoring.archetype(at: primary)
                    ))
                }
                all.sort(by: Candidate.precedes)
                fullLists.append(all)
            }
            let order = Self.searchOrder(fullLists, encounters: encounters)
            let combos = Self.bestCombinations(order.map { fullLists[$0] }, limit: targetLimit, useBitmask: canUseBitmask)
            return (order, combos)
        }

        let searchOrder: [Int]
        let strict: [Combination]
        let strictExists: Bool
        switch mode {
        case .ranked:
            let resolved = resolveOrderAndRanked(targetLimit: limit)
            searchOrder = resolved.order
            strict = resolved.combos
            strictExists = !strict.isEmpty
        case let .creative(scoreFloor):
            let resolved = resolveOrderAndRanked(targetLimit: 1)
            if let best = resolved.combos.first {
                searchOrder = resolved.order
                strictExists = true
                let floor = scoreFloor ?? best.graded - 12 * encounters.count
                let sumMax = maxGraded.reduce(0, +)
                var buckets: [[[Candidate]]] = []
                buckets.reserveCapacity(searchOrder.count)
                var roomMaxGraded: [Int] = []
                roomMaxGraded.reserveCapacity(searchOrder.count)
                var emptyRoom = false
                for room in searchOrder {
                    let rMax = maxGraded[room]
                    roomMaxGraded.append(rMax)
                    let minNeeded = Int(clamping: Int128(floor) - Int128(sumMax - rMax))
                    var byArch: [[Candidate]] = Array(repeating: [], count: 7)
                    var needsBucketSort: UInt8 = 0
                    let topCovers = topLists[room].count == fullCounts[room] || minNeeded >= rMax &- windowMargin
                    if topCovers {
                        for candidate in topLists[room] where candidate.graded >= minNeeded {
                            byArch[Self.archetypeBucketIndex(candidate.archetype)].append(candidate)
                        }
                    } else if scanMargin > windowMargin && minNeeded >= rMax &- scanMargin {
                        for candidate in topLists[room] where candidate.graded >= minNeeded {
                            byArch[Self.archetypeBucketIndex(candidate.archetype)].append(candidate)
                        }
                        for candidate in creativeExtras[room] where candidate.graded >= minNeeded {
                            let idx = Self.archetypeBucketIndex(candidate.archetype)
                            byArch[idx].append(candidate)
                            needsBucketSort |= 1 &<< idx
                        }
                    } else {
                        _ = scoring.scoreStrictLegal(roomLegalTeams[room], against: stages[room], minGraded: minNeeded) { slots, mask, graded, score, tier, primary in
                            let arch = scoring.archetype(at: primary)
                            byArch[Self.archetypeBucketIndex(arch)].append(Candidate(
                                slots: slots, mask: mask, graded: graded, score: score,
                                tier: tier, archetype: arch
                            ))
                        }
                        needsBucketSort = 0x7F
                    }
                    var roomBuckets: [[Candidate]] = []
                    roomBuckets.reserveCapacity(7)
                    for idx in 0..<7 where !byArch[idx].isEmpty {
                        if (needsBucketSort & (1 &<< idx)) != 0 {
                            byArch[idx].sort(by: Candidate.precedes)
                        }
                        roomBuckets.append(byArch[idx])
                    }
                    if roomBuckets.isEmpty {
                        emptyRoom = true
                        break
                    }
                    roomBuckets.sort { Candidate.precedes($0[0], $1[0]) }
                    buckets.append(roomBuckets)
                }
                strict = emptyRoom ? [] : Self.creativeCombinations(
                    buckets: buckets, roomMaxGraded: roomMaxGraded, sumMax: sumMax,
                    limit: limit, floor: floor, useBitmask: canUseBitmask
                )
            } else {
                searchOrder = resolved.order
                strictExists = false
                strict = []
            }
        }

        guard !Task.isCancelled else { throw .cancelled }
        if strictExists {
            struct TeamKey: Hashable { let room: Int; let slots: TeamSlots }
            var teamCache: [TeamKey: Team] = [:]
            teamCache.reserveCapacity(strict.count * encounters.count)
            let options = strict.enumerated().map { offset, combination in
                let teams = zip(searchOrder, combination.teams).map { room, candidate in
                    let key = TeamKey(room: room, slots: candidate.slots)
                    let team: Team
                    if let cached = teamCache[key] {
                        team = cached
                    } else {
                        let built = Self.team(candidate.slots, room: room, encounters: encounters,
                                              scoring: scoring, stages: stages, mode: .strict)
                        teamCache[key] = built
                        team = built
                    }
                    return (room, team)
                }
                return Option(rank: offset + 1, teams: teams.sorted { $0.0 < $1.0 }.map(\.1), score: combination.score)
            }
            return Result(source: .strict, options: options, unknownRosterAgents: unknown)
        }

        let fallback = Self.sharedPlan(encounters, pins: pins, available: unpinned, scoring: scoring, stages: stages)
        guard !Task.isCancelled else { throw .cancelled }
        let teams = fallback.enumerated().map { room, slots in
            Self.team(slots, room: room, encounters: encounters, scoring: scoring, stages: stages, mode: .lenient)
        }
        let option = Option(rank: 1, teams: teams, score: teams.reduce(0) { $0 + $1.breakdown.score })
        return Result(source: .greedyFallback, options: [option], unknownRosterAgents: unknown)
    }

    private struct Candidate {
        let slots: TeamSlots
        let mask: RosterMask
        let graded: Int
        let score: Int
        /// Breaks a tied score in favor of the stronger agents.
        let tier: Int16
        let archetype: AgentCombatProfile.Archetype?

        @inline(__always)
        static func precedes(_ lhs: Self, _ rhs: Self) -> Bool {
            if lhs.graded != rhs.graded { return lhs.graded > rhs.graded }
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            if lhs.tier != rhs.tier { return lhs.tier > rhs.tier }
            return lhs.slots < rhs.slots
        }
    }

    private struct Combination {
        let teams: [Candidate]
        let graded: Int
        let score: Int

        static func precedes(_ lhs: Self, _ rhs: Self) -> Bool {
            if lhs.graded != rhs.graded { return lhs.graded > rhs.graded }
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            return lhs.teams.lexicographicallyPrecedes(rhs.teams, by: Candidate.precedes)
        }
    }

    private static func bestSingleCombination(
        _ lists: [[Candidate]], floor: Int, useBitmask: Bool
    ) -> Combination? {
        let count = lists.count
        if count == 1 {
            guard let c0 = lists[0].first, c0.graded >= floor else { return nil }
            return Combination(teams: [c0], graded: c0.graded, score: c0.score)
        }
        if count == 2 {
            let l0 = lists[0], l1 = lists[1]
            guard !l0.isEmpty, !l1.isEmpty else { return nil }
            let top1G = l1[0].graded, top1S = l1[0].score
            var hasBest = false
            var bestG = floor
            var bestS = Int.min
            var b0 = l0[0], b1 = l1[0]
            var visits = 0
            for c0 in l0 {
                let up0G = c0.graded &+ top1G
                if up0G < floor { break }
                if hasBest && (up0G < bestG || (up0G == bestG && (c0.score &+ top1S) <= bestS)) { break }
                let m0 = c0.mask
                for c1 in l1 {
                    visits &+= 1
                    if (visits & 255) == 0 && Task.isCancelled {
                        return hasBest ? Combination(teams: [b0, b1], graded: bestG, score: bestS) : nil
                    }
                    let g = c0.graded &+ c1.graded
                    if g < floor { break }
                    let s = c0.score &+ c1.score
                    if hasBest && (g < bestG || (g == bestG && s <= bestS)) { break }
                    if useBitmask {
                        if m0.intersects(c1.mask) { continue }
                    } else if c1.slots.overlaps(c0.slots) {
                        continue
                    }
                    hasBest = true; bestG = g; bestS = s; b0 = c0; b1 = c1
                    break
                }
            }
            return hasBest ? Combination(teams: [b0, b1], graded: bestG, score: bestS) : nil
        }
        if count == 3 {
            let l0 = lists[0], l1 = lists[1], l2 = lists[2]
            guard !l0.isEmpty, !l1.isEmpty, !l2.isEmpty else { return nil }
            let top2G = l2[0].graded, top2S = l2[0].score
            let rem1G = l1[0].graded &+ top2G, rem1S = l1[0].score &+ top2S
            var hasBest = false
            var bestG = floor
            var bestS = Int.min
            var b0 = l0[0], b1 = l1[0], b2 = l2[0]
            var visits = 0
            for c0 in l0 {
                let up0G = c0.graded &+ rem1G
                if up0G < floor { break }
                if hasBest && (up0G < bestG || (up0G == bestG && (c0.score &+ rem1S) <= bestS)) { break }
                let m0 = c0.mask
                let g0 = c0.graded, s0 = c0.score
                for c1 in l1 {
                    visits &+= 1
                    if (visits & 255) == 0 && Task.isCancelled {
                        return hasBest ? Combination(teams: [b0, b1, b2], graded: bestG, score: bestS) : nil
                    }
                    let g01 = g0 &+ c1.graded
                    let up1G = g01 &+ top2G
                    if up1G < floor { break }
                    let s01 = s0 &+ c1.score
                    if hasBest && (up1G < bestG || (up1G == bestG && (s01 &+ top2S) <= bestS)) { break }
                    if useBitmask {
                        if m0.intersects(c1.mask) { continue }
                    } else if c1.slots.overlaps(c0.slots) {
                        continue
                    }
                    let m01 = useBitmask ? m0.union(c1.mask) : .empty
                    for c2 in l2 {
                        visits &+= 1
                        if (visits & 255) == 0 && Task.isCancelled {
                            return hasBest ? Combination(teams: [b0, b1, b2], graded: bestG, score: bestS) : nil
                        }
                        let g = g01 &+ c2.graded
                        if g < floor { break }
                        let s = s01 &+ c2.score
                        if hasBest && (g < bestG || (g == bestG && s <= bestS)) { break }
                        if useBitmask {
                            if m01.intersects(c2.mask) { continue }
                        } else if c2.slots.overlaps(c0.slots) || c2.slots.overlaps(c1.slots) {
                            continue
                        }
                        hasBest = true; bestG = g; bestS = s; b0 = c0; b1 = c1; b2 = c2
                        break
                    }
                }
            }
            return hasBest ? Combination(teams: [b0, b1, b2], graded: bestG, score: bestS) : nil
        }
        return nil
    }

    private static func bestCombinations(_ lists: [[Candidate]], limit: Int, floor: Int = Int.min,
                                         useBitmask: Bool = false) -> [Combination] {
        guard limit > 0, lists.allSatisfy({ !$0.isEmpty }) else { return [] }
        if limit == 1 && lists.count <= 3 {
            return bestSingleCombination(lists, floor: floor, useBitmask: useBitmask).map { [$0] } ?? []
        }
        let count = lists.count
        var best: [Combination] = []
        best.reserveCapacity(min(limit, 32))
        @inline(__always)
        func insertBest(_ teams: [Candidate], graded: Int, score: Int,
                        full: inout Bool, worstG: inout Int, worstS: inout Int) {
            let combination = Combination(teams: teams, graded: graded, score: score)
            let position = best.firstIndex {
                graded != $0.graded ? graded > $0.graded : score > $0.score
            } ?? best.endIndex
            best.insert(combination, at: position)
            if best.count > limit { best.removeLast() }
            if best.count == limit {
                full = true
                let w = best[limit &- 1]
                worstG = w.graded
                worstS = w.score
            }
        }
        if count == 1 {
            for c0 in lists[0] {
                if c0.graded < floor { break }
                best.append(Combination(teams: [c0], graded: c0.graded, score: c0.score))
                if best.count == limit { break }
            }
            return best
        }
        if count == 2 {
            let l0 = lists[0], l1 = lists[1]
            let top1G = l1[0].graded, top1S = l1[0].score
            var full = false
            var worstG = Int.min
            var worstS = Int.min
            var visits = 0
            for c0 in l0 {
                let up0G = c0.graded &+ top1G
                if up0G < floor { break }
                if full && (up0G < worstG || (up0G == worstG && (c0.score &+ top1S) <= worstS)) { break }
                let m0 = c0.mask
                let g0 = c0.graded, s0 = c0.score
                for c1 in l1 {
                    visits &+= 1
                    if (visits & 255) == 0 && Task.isCancelled { return best }
                    let g = g0 &+ c1.graded
                    if g < floor { break }
                    let s = s0 &+ c1.score
                    if full && (g < worstG || (g == worstG && s <= worstS)) { break }
                    if useBitmask {
                        if m0.intersects(c1.mask) { continue }
                    } else if c1.slots.overlaps(c0.slots) {
                        continue
                    }
                    insertBest([c0, c1], graded: g, score: s, full: &full, worstG: &worstG, worstS: &worstS)
                }
            }
            return best
        }
        if count == 3 {
            let l0 = lists[0], l1 = lists[1], l2 = lists[2]
            let top2G = l2[0].graded, top2S = l2[0].score
            let rem1G = l1[0].graded &+ top2G, rem1S = l1[0].score &+ top2S
            var full = false
            var worstG = Int.min
            var worstS = Int.min
            var visits = 0
            for c0 in l0 {
                let up0G = c0.graded &+ rem1G
                if up0G < floor { break }
                if full && (up0G < worstG || (up0G == worstG && (c0.score &+ rem1S) <= worstS)) { break }
                let m0 = c0.mask
                let g0 = c0.graded, s0 = c0.score
                for c1 in l1 {
                    visits &+= 1
                    if (visits & 255) == 0 && Task.isCancelled { return best }
                    let g01 = g0 &+ c1.graded
                    let up1G = g01 &+ top2G
                    if up1G < floor { break }
                    let s01 = s0 &+ c1.score
                    if full && (up1G < worstG || (up1G == worstG && (s01 &+ top2S) <= worstS)) { break }
                    if useBitmask {
                        if m0.intersects(c1.mask) { continue }
                    } else if c1.slots.overlaps(c0.slots) {
                        continue
                    }
                    let m01 = useBitmask ? m0.union(c1.mask) : .empty
                    for c2 in l2 {
                        visits &+= 1
                        if (visits & 255) == 0 && Task.isCancelled { return best }
                        let g = g01 &+ c2.graded
                        if g < floor { break }
                        let s = s01 &+ c2.score
                        if full && (g < worstG || (g == worstG && s <= worstS)) { break }
                        if useBitmask {
                            if m01.intersects(c2.mask) { continue }
                        } else if c2.slots.overlaps(c0.slots) || c2.slots.overlaps(c1.slots) {
                            continue
                        }
                        insertBest([c0, c1, c2], graded: g, score: s, full: &full, worstG: &worstG, worstS: &worstS)
                    }
                }
            }
            return best
        }
        return best
    }

    @inline(__always)
    private static func archetypeBucketIndex(_ archetype: AgentCombatProfile.Archetype?) -> Int {
        switch archetype {
        case nil: 0
        case .attack: 1
        case .aftershock: 2
        case .stunBurst: 3
        case .anomaly: 4
        case .rupture: 5
        case .armorer: 6
        }
    }

    private static func creativeCombinations(
        buckets: [[[Candidate]]],
        roomMaxGraded: [Int],
        sumMax: Int,
        limit: Int,
        floor: Int,
        useBitmask: Bool
    ) -> [Combination] {
        var chosen: [[Candidate]] = []
        chosen.reserveCapacity(buckets.count)
        var best: [Combination] = []

        func search(_ depth: Int, upperGraded: Int) {
            if depth == buckets.count {
                let cutoff = best.count == limit ? max(floor, best[best.count - 1].graded) : floor
                if let match = bestCombinations(chosen, limit: 1, floor: cutoff, useBitmask: useBitmask).first {
                    let position = best.firstIndex { Combination.precedes(match, $0) } ?? best.endIndex
                    best.insert(match, at: position)
                    if best.count > limit { best.removeLast() }
                }
                return
            }
            let topGraded = roomMaxGraded[depth]
            for bucket in buckets[depth] {
                if Task.isCancelled { return }
                let bound = upperGraded &- topGraded &+ bucket[0].graded
                let cutoff = best.count == limit ? max(floor, best[best.count - 1].graded) : floor
                if bound < cutoff { break }
                chosen.append(bucket)
                search(depth + 1, upperGraded: bound)
                chosen.removeLast()
            }
        }
        search(0, upperGraded: sumMax)
        return best
    }

    /// Resolves `searchOrder` using full candidate counts and sorted top prefixes. Returns `nil` only if two rooms
    /// tie on `(fullCount, -pins.count)` and have indistinguishable truncated prefixes.
    private static func trySearchOrder(_ topLists: [[Candidate]], fullCounts: [Int],
                                       encounters: [Encounter]) -> [Int]? {
        var ambiguous = false
        let order = topLists.indices.sorted { left, right in
            let lKey = (fullCounts[left], -encounters[left].pins.count)
            let rKey = (fullCounts[right], -encounters[right].pins.count)
            if lKey != rKey { return lKey < rKey }
            let lTop = topLists[left]
            let rTop = topLists[right]
            let shared = min(lTop.count, rTop.count)
            for i in 0..<shared {
                if Candidate.precedes(lTop[i], rTop[i]) { return true }
                if Candidate.precedes(rTop[i], lTop[i]) { return false }
            }
            if lTop.count == fullCounts[left] && rTop.count == fullCounts[right] {
                return encounters[left].id < encounters[right].id
            }
            ambiguous = true
            return encounters[left].id < encounters[right].id
        }
        return ambiguous ? nil : order
    }

    /// Rooms with the fewest candidates come first. The candidates and then the IDs break ties, so the order the
    /// encounters arrive in never decides which boss gets which squad.
    private static func searchOrder(_ lists: [[Candidate]], encounters: [Encounter]) -> [Int] {
        lists.indices.sorted { left, right in
            let lKey = (lists[left].count, -encounters[left].pins.count)
            let rKey = (lists[right].count, -encounters[right].pins.count)
            if lKey != rKey { return lKey < rKey }
            if lists[left].lexicographicallyPrecedes(lists[right], by: Candidate.precedes) { return true }
            if lists[right].lexicographicallyPrecedes(lists[left], by: Candidate.precedes) { return false }
            return encounters[left].id < encounters[right].id
        }
    }

    /// The best plan that keeps every pin and fills the rooms evenly until the roster runs out.
    /// When the last round has fewer agents than open rooms, the split with the best total takes them.
    private static func sharedPlan(_ encounters: [Encounter], pins: [[Int]], available: [Int], scoring: ScoringRoster,
                                   stages: [ScoringRoster.Stage]) -> [TeamSlots] {
        var sizes = pins.map(\.count)
        var unclaimed = available.count
        var open: [Int] = []
        for size in 1...3 {
            open = sizes.indices.filter { sizes[$0] < size }
            guard open.count <= unclaimed else { break }
            for room in open { sizes[room] += 1 }
            unclaimed -= open.count
            open = []
        }
        let canUseBitmask = scoring.canUseBitmask
        func candidates(_ room: Int, size: Int) -> [Candidate] {
            var list: [Candidate] = []
            TeamSlots.forEach(pins: pins[room], available: available, size: size) { slots in
                let mask: RosterMask = canUseBitmask ? RosterMask.of(slots) : .empty
                let score = scoring.evaluate(slots, against: stages[room]).score
                list.append(Candidate(slots: slots, mask: mask, graded: score, score: score,
                                      tier: scoring.tier(of: slots, against: stages[room]), archetype: nil))
            }
            return list.sorted(by: Candidate.precedes)
        }
        let even = sizes.indices.map { candidates($0, size: sizes[$0]) }
        let larger = sizes.indices.map { open.contains($0) ? candidates($0, size: sizes[$0] + 1) : [] }
        let order = searchOrder(zip(even, larger).map(+), encounters: encounters)
        let contenders = order.filter(open.contains)
        var best: Combination?
        for split in 0..<(1 << contenders.count) where split.nonzeroBitCount == (open.isEmpty ? 0 : unclaimed) {
            let lists = order.map { room in
                contenders.firstIndex(of: room).map { split & (1 << $0) != 0 } == true ? larger[room] : even[room]
            }
            best = bestCombinations(lists, limit: 1, floor: best.map { $0.graded + 1 } ?? .min,
                                    useBitmask: canUseBitmask).first ?? best
        }
        var teams = Array(repeating: TeamSlots(0, 0, 0), count: pins.count)
        for (room, candidate) in zip(order, best?.teams ?? []) { teams[room] = candidate.slots }
        return teams
    }

    private static func team(_ slots: TeamSlots, room: Int, encounters: [Encounter], scoring: ScoringRoster,
                             stages: [ScoringRoster.Stage], mode: TeamScoringMode) -> Team {
        let order = scoring.deploymentOrder(slots, against: stages[room])
        return Team(encounterID: encounters[room].id, agents: order.compactMap { scoring.units[$0].id },
                    breakdown: scoring.breakdown(slots, against: stages[room], mode: mode, deployment: order))
    }
}
