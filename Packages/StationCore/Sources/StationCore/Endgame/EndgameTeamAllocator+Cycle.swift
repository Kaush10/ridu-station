import Foundation

extension EndgameTeamAllocator {
    /// Pins use one-based positions in the selected stage list. Use stageMode for cycles with more than three stages.
    public func scan(assault cycle: DeadlyAssaultCycleBrief, roster: AgentRoster, patch: String? = nil,
                     stageMode: DeadlyAssaultStageBrief.Mode? = nil, pins: [Int: Set<AgentID>] = [:],
                     mode: Mode = .ranked, scannedAt: Date = .now) throws(InputError) -> EndgameScanRecord {
        let stages = stageMode.map { selected in cycle.stages.filter { $0.mode == selected } } ?? cycle.stages
        return try scan(assaultStages: stages, cycleID: cycle.cycleId, roster: roster, patch: patch, pins: pins,
                        mode: mode, scannedAt: scannedAt)
    }

    /// Scans the supplied lineup in order using the live weaknesses, resistances, and suggested specialties.
    public func scan(assaultStages stages: [DeadlyAssaultStageBrief], cycleID: String, roster: AgentRoster,
                     patch: String? = nil, pins: [Int: Set<AgentID>] = [:],
                     mode: Mode = .ranked, scannedAt: Date = .now) throws(InputError) -> EndgameScanRecord {
        let cycle = EndgameScanRecord.Cycle(kind: .deadlyAssault, id: cycleID, patch: patch, frontier: nil)
        let lineup = stages.map { stage in
            (names: [stage.bossName], profile: scorer.boss(for: stage))
        }
        return try scan(cycle: cycle, lineup: lineup, roster: roster, pins: pins, mode: mode, scannedAt: scannedAt)
    }

    /// Scans a resolved or custom Deadly Assault lineup in order.
    public func scan(assaultLineup lineup: [(bossName: String, profile: BossMatchupProfile)], cycleID: String,
                     roster: AgentRoster, patch: String? = nil, pins: [Int: Set<AgentID>] = [:],
                     mode: Mode = .ranked, scannedAt: Date = .now) throws(InputError) -> EndgameScanRecord {
        let cycle = EndgameScanRecord.Cycle(kind: .deadlyAssault, id: cycleID, patch: patch, frontier: nil)
        return try scan(cycle: cycle, lineup: lineup.map { (names: [$0.bossName], profile: $0.profile) },
                        roster: roster, pins: pins, mode: mode, scannedAt: scannedAt)
    }

    /// Scans both halves of the selected frontier. Pins use half numbers 1 and 2.
    public func scan(shiyu cycle: ShiyuCycleBrief, frontier: Int, roster: AgentRoster, patch: String? = nil,
                     pins: [Int: Set<AgentID>] = [:], mode: Mode = .ranked,
                     scannedAt: Date = .now) throws(InputError) -> EndgameScanRecord {
        guard let stage = cycle.stages.first(where: { $0.number == frontier }),
              let first = stage.firstHalf, let second = stage.secondHalf else {
            throw .missingShiyuHalves(frontier: frontier)
        }
        let identity = EndgameScanRecord.Cycle(kind: .shiyu, id: cycle.cycleId, patch: patch, frontier: frontier)
        let lineup = [first, second].map { half in
            let known = half.enemyNames.count == 1 ? half.enemyNames.first.flatMap(scorer.boss(named:)) : nil
            let profile = (known ?? .init()).forRotation(weaknesses: Set(half.weaknesses),
                                                         resistances: Set(half.resistances))
            return (names: half.enemyNames, profile: profile)
        }
        return try scan(cycle: identity, lineup: lineup, roster: roster, pins: pins, mode: mode, scannedAt: scannedAt)
    }

    private func scan(cycle: EndgameScanRecord.Cycle, lineup: [(names: [String], profile: BossMatchupProfile)],
                      roster: AgentRoster, pins: [Int: Set<AgentID>], mode: Mode,
                      scannedAt: Date) throws(InputError) -> EndgameScanRecord {
        guard !cycle.id.isEmpty else { throw .invalidCycleID }
        if let unknown = pins.keys.filter({ $0 < 1 || $0 > lineup.count }).min() {
            throw .unknownPinRoom(unknown)
        }
        let rooms: [EndgameScanRecord.Room] = lineup.enumerated().map { index, stage in
            let bossID = stage.names.map(TeamCombatCatalog.bossKey).joined(separator: ",")
            return .init(id: String(index + 1), bossID: bossID, bossName: stage.names.joined(separator: ", "),
                         pins: pins[index + 1] ?? [])
        }
        let encounters = zip(rooms, lineup).map { room, stage in
            Encounter(id: room.id, profile: stage.profile, pins: room.pins)
        }
        let result = try allocate(roster: roster, encounters: encounters, limit: EndgameScanRecord.optionLimit, mode: mode)
        return result.record(cycle: cycle, rooms: rooms, mode: mode, scannedAt: scannedAt)
    }
}

extension EndgameTeamAllocator.Result {
    public func assaultRecord(cycleID: String, lineup: [(id: String, bossName: String, pins: Set<AgentID>)],
                              mode: EndgameTeamAllocator.Mode, scannedAt: Date) -> EndgameScanRecord? {
        let rooms = lineup.map { room in
            EndgameScanRecord.Room(id: room.id, bossID: TeamCombatCatalog.bossKey(room.bossName),
                                   bossName: room.bossName, pins: room.pins)
        }
        return assaultRecord(cycleID: cycleID, rooms: rooms, mode: mode, scannedAt: scannedAt)
    }

    public func assaultRecord(cycleID: String, rooms: [EndgameScanRecord.Room], mode: EndgameTeamAllocator.Mode,
                             scannedAt: Date) -> EndgameScanRecord? {
        guard !cycleID.isEmpty, !options.isEmpty else { return nil }
        let cycle = EndgameScanRecord.Cycle(kind: .deadlyAssault, id: cycleID, patch: nil, frontier: nil)
        return record(cycle: cycle, rooms: rooms, mode: mode, scannedAt: scannedAt)
    }

    fileprivate func record(cycle: EndgameScanRecord.Cycle, rooms: [EndgameScanRecord.Room],
                            mode: EndgameTeamAllocator.Mode, scannedAt: Date) -> EndgameScanRecord {
        let savedOptions = options.prefix(EndgameScanRecord.optionLimit).map { option in
            // A capped team can outscore a better graded one, so the grade decides before the score.
            let weakest = option.teams.map(\.breakdown).min { ($0.grade.rank, $0.score) < ($1.grade.rank, $1.score) }
            let reasons = weakest?.reasons.filter { $0.kind != .primaryCarry } ?? []
            let reason = if weakest?.legality == .legal {
                reasons.max { $0.points < $1.points }
            } else {
                reasons.min { $0.points < $1.points }
            }
            return EndgameScanRecord.Option(rank: option.rank,
                                            teams: option.teams.map { .init(encounterID: $0.encounterID, agents: $0.agents) },
                                            grade: weakest?.grade ?? .weak, reasonSummary: reason?.text)
        }
        let savedMode: EndgameScanRecord.Mode = switch mode {
        case .ranked: .ranked
        case .creative: .creative
        }
        return EndgameScanRecord(cycle: cycle, rooms: rooms, scannedAt: scannedAt, mode: savedMode, options: savedOptions)
    }
}
