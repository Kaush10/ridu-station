import Foundation
import StationCore

nonisolated public enum EndgameSquadScanGrade: String, CaseIterable, Hashable, Sendable {
    case excellent
    case great
    case good
    case ok

    public init(_ grade: TeamScoreBreakdown.Grade) {
        switch grade {
        case .excellent: self = .excellent
        case .great: self = .great
        case .good: self = .good
        case .ok, .weak: self = .ok
        }
    }

    public var word: String {
        switch self {
        case .excellent: "EXCELLENT"
        case .great: "GREAT"
        case .good: "GOOD"
        case .ok: "OK"
        }
    }

    public var accessibilityLabel: String {
        switch self {
        case .excellent: "Excellent fit"
        case .great: "Great fit"
        case .good: "Good fit"
        case .ok: "OK fit"
        }
    }
}

nonisolated public enum EndgameSquadScanMode: String, CaseIterable, Hashable, Identifiable, Sendable {
    case ranked
    case creative

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .ranked: "Ranked"
        case .creative: "Creative"
        }
    }

    public var allocatorMode: EndgameTeamAllocator.Mode {
        switch self {
        case .ranked: .ranked
        case .creative: .creative()
        }
    }

    public init(_ mode: EndgameScanRecord.Mode) {
        switch mode {
        case .ranked: self = .ranked
        case .creative: self = .creative
        }
    }
}

nonisolated public struct EndgameSquadScanBoss: Hashable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let shortName: String
    public let weaknesses: [Attribute]
    public let resistances: [Attribute]
    public let art: URL?
    public let suggestedSpecialty: Specialty?
    public let profile: BossMatchupProfile

    public var primaryWeakness: Attribute? { weaknesses.first }

    public var rackLabel: String {
        EndgameBossCard.compactBossLabel(name: name, shortName: shortName)
    }
}

nonisolated public struct EndgameSquadScanWhySentence: Hashable, Identifiable, Sendable {
    public enum Icon: Hashable, Sendable {
        case element(Attribute)
        case rhythm
        case synergy
    }

    public let id: String
    public let icon: Icon
    public let lead: String
    public let detail: String

    public var fullText: String {
        detail.isEmpty ? lead : "\(lead) \(detail)"
    }
}

nonisolated public struct EndgameSquadScanSquad: Hashable, Identifiable, Sendable {
    public let id: String
    public let boss: EndgameSquadScanBoss
    public let agents: [EndgameFace]
    public let agentIDs: [AgentID]
    public let pinnedAgentIDs: Set<AgentID>
    public let grade: EndgameSquadScanGrade
    public let breakdown: TeamScoreBreakdown
    public let whySentences: [EndgameSquadScanWhySentence]

    public var namesLine: String {
        if agents.isEmpty { return "Open squad" }
        return agents.map(\.name).joined(separator: " · ")
    }

    public var pinnedNames: [String] {
        agents.filter { pinnedAgentIDs.contains(AgentID($0.id)) }.map(\.name)
    }
}

nonisolated public struct EndgameSquadScanOption: Hashable, Identifiable, Sendable {
    public let id: Int
    public let rank: Int
    public let squads: [EndgameSquadScanSquad]
}

nonisolated public struct EndgameSquadScanDeck: Hashable, Sendable {
    public let cycleID: String
    public let mode: EndgameSquadScanMode
    public let source: EndgameTeamAllocator.Result.Source
    public let bosses: [EndgameSquadScanBoss]
    public let options: [EndgameSquadScanOption]
    public let pinsByEncounter: [String: Set<AgentID>]
    public let unknownAgentNames: [String]
    public let scannedAt: Date
    public let isRestoredFromHistory: Bool

    public var isThinRoster: Bool { source == .greedyFallback }

    public var pinnedCount: Int {
        pinsByEncounter.values.reduce(0) { $0 + $1.count }
    }

    public func subtitle(for option: EndgameSquadScanOption) -> String {
        let pinnedNames = option.squads.flatMap(\.pinnedNames)
        if let first = pinnedNames.first {
            if pinnedNames.count == 1 {
                return "Rebuilt around \(first)"
            }
            return "Rebuilt around \(first) +\(pinnedNames.count - 1)"
        }
        if isRestoredFromHistory {
            return options.count == 1 ? "Saved option" : "Saved · Best of \(options.count)"
        }
        return options.count == 1 ? "Best fit" : "Best of \(options.count)"
    }
}

nonisolated public struct EndgameSquadScanSavedGroups: Hashable, Sendable {
    public let thisCycle: [EndgameScanRecord]
    public let earlierCycles: [EndgameScanRecord]

    public var isEmpty: Bool { thisCycle.isEmpty && earlierCycles.isEmpty }
    public var totalCount: Int { thisCycle.count + earlierCycles.count }
}

nonisolated public struct EndgameSquadScanSolveContext: Equatable, Sendable {
    public let cycleID: String
    public let catalog: PublicCatalog
    public let roster: AgentRoster
    public let bossesByKey: [String: BossIntel]
    public let remoteArt: Bool
    public let now: Date

    public init(cycleID: String, catalog: PublicCatalog, roster: AgentRoster,
                bossesByKey: [String: BossIntel], remoteArt: Bool, now: Date) {
        self.cycleID = cycleID
        self.catalog = catalog
        self.roster = roster
        self.bossesByKey = bossesByKey
        self.remoteArt = remoteArt
        self.now = now
    }

    @MainActor
    public init(inputs: PublicInputs, board: EndgameBoard) {
        self.cycleID = EndgameSquadScanPlanner.currentCycleID(board: board, inputs: inputs)
        self.catalog = inputs.catalog
        self.roster = inputs.roster ?? AgentRoster()
        self.bossesByKey = inputs.companion.bossesByKey
        self.remoteArt = inputs.remoteArt
        self.now = inputs.now
    }

    public var rosterAgentIDs: Set<AgentID> {
        let owned = roster.agents.map { $0.value.map(\.id) } ?? roster.builtAgents
        return Set(owned)
    }

    public var rosterCount: Int { rosterAgentIDs.count }

    public var rosterReadAt: Date? { roster.agents?.readAt }
}

public enum EndgameSquadScanPlanner {
    public struct SolveOutput: Hashable, Sendable {
        public let deck: EndgameSquadScanDeck
        public let record: EndgameScanRecord?
    }

    public static func isFolded(board: EndgameBoard) -> Bool {
        guard case .live(let live) = board.assault else { return false }
        return live.afterglow.revealedCycleStars >= AssaultCycle.maxStars
    }

    public static func canShowEntry(board: EndgameBoard) -> Bool {
        !primaryBossCards(from: board).isEmpty
    }

    public static func primaryBossCards(from board: EndgameBoard) -> [EndgameBossCard] {
        switch board.assault {
        case .live(let live):
            return Array(live.bosses.filter { !$0.isAdversity }.prefix(3))
        case .unlinked(_, _, let bosses):
            return Array(bosses.filter { !$0.isAdversity }.prefix(3))
        case .tallying, .unknown:
            return []
        }
    }

    public static func closesAt(from board: EndgameBoard) -> Date? {
        switch board.assault {
        case .live(let live): live.cycle.closes
        case .unlinked(_, let closes, _): closes
        case .tallying, .unknown: nil
        }
    }

    public static func currentCycleID(board: EndgameBoard, inputs: PublicInputs) -> String {
        if case .live(let live) = board.assault {
            return String(live.cycle.id)
        }
        if let briefID = inputs.companion.currentAssaultBrief?.cycleId, !briefID.isEmpty {
            return briefID
        }
        return "current"
    }

    public static func savedGroups(inputs: PublicInputs, board: EndgameBoard) -> EndgameSquadScanSavedGroups {
        let currentID = currentCycleID(board: board, inputs: inputs)
        let records = inputs.uid.flatMap { inputs.archive.scanHistory?.records(for: $0) } ?? []
        let assaultRecords = records.filter { $0.cycle.kind == .deadlyAssault && !$0.options.isEmpty }
        let current = assaultRecords.filter { $0.cycle.id == currentID }
        let earlier = assaultRecords.filter { $0.cycle.id != currentID }
        return EndgameSquadScanSavedGroups(thisCycle: current, earlierCycles: earlier)
    }

    public static func defaultBosses(inputs: PublicInputs, board: EndgameBoard) -> [EndgameSquadScanBoss] {
        let engine = TeamScoringEngine(catalog: inputs.catalog)
        let cards = primaryBossCards(from: board)
        return cards.enumerated().map { index, card in
            makeBoss(id: String(index + 1), card: card, inputs: inputs, engine: engine)
        }
    }

    public static func availableBosses(inputs: PublicInputs, board: EndgameBoard) -> [EndgameSquadScanBoss] {
        let engine = TeamScoringEngine(catalog: inputs.catalog)
        var seen: Set<String> = []
        var list: [EndgameSquadScanBoss] = []

        for card in primaryBossCards(from: board) {
            let key = CodexKey.normalize(card.name)
            guard seen.insert(key).inserted else { continue }
            list.append(makeBoss(id: key, card: card, inputs: inputs, engine: engine))
        }
        for entry in inputs.catalog.endgame.bosses {
            let key = CodexKey.normalize(entry.name)
            guard seen.insert(key).inserted else { continue }
            let intel = inputs.companion.bossIntel(named: entry.name)
            let art = inputs.remoteArt ? inputs.catalog.bossPortrait(named: entry.name, intel: intel) : nil
            let profile = engine.boss(named: entry.name)
                ?? BossMatchupProfile(weaknesses: Set(entry.weaknesses))
            list.append(EndgameSquadScanBoss(
                id: key,
                name: entry.name,
                shortName: entry.shortName ?? entry.name,
                weaknesses: entry.weaknesses,
                resistances: Array(profile.resistances),
                art: art,
                suggestedSpecialty: nil,
                profile: profile
            ))
        }
        return list
    }

    public static func ownedAgents(context: EndgameSquadScanSolveContext) -> [EndgameFace] {
        let summaryByID = Dictionary((context.roster.agents?.value ?? []).map { ($0.id, $0) },
                                     uniquingKeysWith: { _, last in last })
        return context.rosterAgentIDs.sorted().compactMap { id -> EndgameFace? in
            guard let known = context.catalog.agent(id) else { return nil }
            let summary = summaryByID[id]
            return EndgameFace(
                id: id.rawValue,
                name: known.name,
                rarity: summary?.rarity ?? known.rarity,
                attribute: summary?.attribute ?? known.attribute,
                art: context.remoteArt ? known.circleIcon : nil
            )
        }
        .sorted { lhs, rhs in
            if lhs.rarity != rhs.rarity { return (lhs.rarity == .s) && (rhs.rarity != .s) }
            return lhs.name < rhs.name
        }
    }

    public static func canPin(_ agentID: AgentID, to encounterID: String,
                              pinsByEncounter: [String: Set<AgentID>],
                              availableIDs: Set<AgentID>) -> Bool {
        guard availableIDs.contains(agentID) else { return false }
        let currentPins = pinsByEncounter[encounterID] ?? []
        if currentPins.contains(agentID) { return true }
        if currentPins.count >= 3 { return false }
        for (otherID, pins) in pinsByEncounter where otherID != encounterID {
            if pins.contains(agentID) { return false }
        }
        return true
    }

    public static func toggledPins(agentID: AgentID, encounterID: String,
                                   in current: [String: Set<AgentID>],
                                   availableIDs: Set<AgentID>) -> [String: Set<AgentID>] {
        var next = current
        var roomPins = next[encounterID] ?? []
        if roomPins.contains(agentID) {
            roomPins.remove(agentID)
            if roomPins.isEmpty {
                next.removeValue(forKey: encounterID)
            } else {
                next[encounterID] = roomPins
            }
            return next
        }
        guard canPin(agentID, to: encounterID, pinsByEncounter: current, availableIDs: availableIDs) else {
            return current
        }
        roomPins.insert(agentID)
        next[encounterID] = roomPins
        return next
    }

    static func recordTitle(_ record: EndgameScanRecord, format: EndgameFormat) -> String {
        let bosses = record.rooms.map { EndgameBossCard.compactBossLabel(name: $0.bossName, shortName: $0.bossName) }
            .joined(separator: " · ")
        let modeTitle = EndgameSquadScanMode(record.mode).title
        let gradeWord = record.grade.map { EndgameSquadScanGrade($0).word }
        let timeLabel = format.day(record.scannedAt)
        if let gradeWord {
            return "\(bosses) · \(modeTitle) · \(gradeWord) (\(timeLabel))"
        }
        return "\(bosses) · \(modeTitle) (\(timeLabel))"
    }

    nonisolated public static func solve(
        bosses: [EndgameSquadScanBoss],
        pinsByEncounter: [String: Set<AgentID>],
        mode: EndgameSquadScanMode,
        context: EndgameSquadScanSolveContext,
        limit: Int = 10
    ) -> SolveOutput {
        let clampedBosses = Array(bosses.prefix(3))
        let engine = TeamScoringEngine(catalog: context.catalog)
        let allocator = EndgameTeamAllocator(scorer: engine)
        let validRosterIDs = context.rosterAgentIDs.filter { context.catalog.agent($0) != nil }

        var sanitizedPins: [String: Set<AgentID>] = [:]
        var claimedPins: Set<AgentID> = []
        for boss in clampedBosses {
            let roomPins = (pinsByEncounter[boss.id] ?? [])
                .sorted()
                .filter { validRosterIDs.contains($0) && !claimedPins.contains($0) }
                .prefix(3)
            if !roomPins.isEmpty {
                sanitizedPins[boss.id] = Set(roomPins)
                claimedPins.formUnion(roomPins)
            }
        }

        let encounters = clampedBosses.map { boss in
            EndgameTeamAllocator.Encounter(id: boss.id, profile: boss.profile, pins: sanitizedPins[boss.id] ?? [])
        }
        let bossByID = Dictionary(clampedBosses.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        let summaryByID = Dictionary((context.roster.agents?.value ?? []).map { ($0.id, $0) },
                                     uniquingKeysWith: { _, last in last })

        let solved: EndgameTeamAllocator.Result? = encounters.isEmpty
            ? nil
            : try? allocator.allocate(roster: context.roster, encounters: encounters,
                                      limit: max(1, limit), mode: mode.allocatorMode)
        let source = solved?.source ?? .greedyFallback
        let allocatedOptions = solved?.options ?? []
        let unknownIDs = solved?.unknownRosterAgents ?? []

        let options: [EndgameSquadScanOption] = allocatedOptions.map { option in
            let squads = option.teams.compactMap { team -> EndgameSquadScanSquad? in
                guard let boss = bossByID[team.encounterID] else { return nil }
                let faces = team.agents.map { face(for: $0, catalog: context.catalog, summaryByID: summaryByID, remoteArt: context.remoteArt) }
                let roomPins = sanitizedPins[team.encounterID] ?? []
                let sentences = buildWhySentences(boss: boss, agents: team.agents, breakdown: team.breakdown,
                                                  catalog: context.catalog, summaryByID: summaryByID)
                return EndgameSquadScanSquad(
                    id: team.encounterID,
                    boss: boss,
                    agents: faces,
                    agentIDs: team.agents,
                    pinnedAgentIDs: roomPins,
                    grade: EndgameSquadScanGrade(team.breakdown.grade),
                    breakdown: team.breakdown,
                    whySentences: sentences
                )
            }
            return EndgameSquadScanOption(id: option.rank, rank: option.rank, squads: squads)
        }

        let unknownNames = unknownIDs.map { id in
            summaryByID[id]?.name ?? "Agent \(id.rawValue)"
        }

        var pinsByRoomNumber: [Int: Set<AgentID>] = [:]
        for (index, boss) in clampedBosses.enumerated() {
            if let pins = sanitizedPins[boss.id], !pins.isEmpty {
                pinsByRoomNumber[index + 1] = pins
            }
        }
        let lineup = clampedBosses.map { (bossName: $0.name, profile: $0.profile) }
        let record: EndgameScanRecord? = if !lineup.isEmpty {
            try? allocator.scan(
                assaultLineup: lineup,
                cycleID: context.cycleID,
                roster: context.roster,
                pins: pinsByRoomNumber,
                mode: mode.allocatorMode,
                scannedAt: context.now
            )
        } else {
            nil
        }

        let deck = EndgameSquadScanDeck(
            cycleID: context.cycleID,
            mode: mode,
            source: source,
            bosses: clampedBosses,
            options: options,
            pinsByEncounter: sanitizedPins,
            unknownAgentNames: unknownNames,
            scannedAt: context.now,
            isRestoredFromHistory: false
        )
        return SolveOutput(deck: deck, record: record)
    }

    nonisolated public static func restore(
        record: EndgameScanRecord,
        context: EndgameSquadScanSolveContext
    ) -> EndgameSquadScanDeck {
        let engine = TeamScoringEngine(catalog: context.catalog)
        let summaryByID = Dictionary((context.roster.agents?.value ?? []).map { ($0.id, $0) },
                                     uniquingKeysWith: { _, last in last })

        let bosses: [EndgameSquadScanBoss] = record.rooms.map { room in
            let known = context.catalog.endgame.boss(named: room.bossName)
            let intel = context.bossesByKey[CodexKey.normalize(room.bossName)]
            let profile = engine.boss(named: room.bossName)
                ?? BossMatchupProfile(weaknesses: Set(known?.weaknesses ?? []))
            let weaknesses = known?.weaknesses ?? Array(profile.weaknesses)
            let art = context.remoteArt ? context.catalog.bossPortrait(named: room.bossName, intel: intel) : nil
            return EndgameSquadScanBoss(
                id: room.id,
                name: room.bossName,
                shortName: known?.shortName ?? room.bossName,
                weaknesses: weaknesses,
                resistances: Array(profile.resistances),
                art: art,
                suggestedSpecialty: nil,
                profile: profile
            )
        }
        let bossByID = Dictionary(bosses.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        let pinsByEncounter = Dictionary(record.rooms.compactMap { room in
            room.pins.isEmpty ? nil : (room.id, room.pins)
        }, uniquingKeysWith: { _, last in last })

        var sawLenient = false
        let options: [EndgameSquadScanOption] = record.options.map { option in
            let squads = option.teams.compactMap { team -> EndgameSquadScanSquad? in
                guard let boss = bossByID[team.encounterID] else { return nil }
                let breakdown = engine.score(team.agents, against: boss.profile, mode: .lenient)
                if breakdown.legality != .legal { sawLenient = true }
                let faces = team.agents.map { face(for: $0, catalog: context.catalog, summaryByID: summaryByID, remoteArt: context.remoteArt) }
                let sentences = buildWhySentences(boss: boss, agents: team.agents, breakdown: breakdown,
                                                  catalog: context.catalog, summaryByID: summaryByID)
                return EndgameSquadScanSquad(
                    id: team.encounterID,
                    boss: boss,
                    agents: faces,
                    agentIDs: team.agents,
                    pinnedAgentIDs: pinsByEncounter[team.encounterID] ?? [],
                    grade: EndgameSquadScanGrade(breakdown.grade),
                    breakdown: breakdown,
                    whySentences: sentences
                )
            }
            return EndgameSquadScanOption(id: option.rank, rank: option.rank, squads: squads)
        }

        return EndgameSquadScanDeck(
            cycleID: record.cycle.id,
            mode: EndgameSquadScanMode(record.mode),
            source: sawLenient ? .greedyFallback : .strict,
            bosses: bosses,
            options: options,
            pinsByEncounter: pinsByEncounter,
            unknownAgentNames: [],
            scannedAt: record.scannedAt,
            isRestoredFromHistory: true
        )
    }

    private static func makeBoss(id: String, card: EndgameBossCard, inputs: PublicInputs,
                                 engine: TeamScoringEngine) -> EndgameSquadScanBoss {
        let profile: BossMatchupProfile
        if let stage = inputs.companion.stageBrief(for: card.name)?.stage {
            profile = engine.boss(for: stage)
        } else if let known = engine.boss(named: card.name) {
            var shill = known.shill
            if let specialty = card.suggestedSpecialty,
               let archetype = archetype(for: specialty),
               shill[archetype] == nil {
                shill[archetype] = .favors
            }
            profile = BossMatchupProfile(
                weaknesses: card.weaknesses.isEmpty ? known.weaknesses : Set(card.weaknesses),
                resistances: card.resistances.isEmpty ? known.resistances : Set(card.resistances),
                shill: shill,
                minimumDefensiveAssists: known.minimumDefensiveAssists,
                openings: known.openings,
                debuffs: known.debuffs,
                freezable: known.freezable,
                elementalStates: known.elementalStates
            )
        } else {
            profile = BossMatchupProfile(
                weaknesses: Set(card.weaknesses),
                resistances: Set(card.resistances)
            )
        }
        return EndgameSquadScanBoss(
            id: id,
            name: card.name,
            shortName: card.shortName,
            weaknesses: card.weaknesses,
            resistances: card.resistances,
            art: card.art,
            suggestedSpecialty: card.suggestedSpecialty,
            profile: profile
        )
    }

    nonisolated private static func archetype(for specialty: Specialty) -> AgentCombatProfile.Archetype? {
        switch specialty {
        case .attack: .attack
        case .anomaly: .anomaly
        case .rupture: .rupture
        default: nil
        }
    }

    nonisolated private static func face(for id: AgentID, catalog: PublicCatalog,
                                         summaryByID: [AgentID: HoYoLABAgentSummary],
                                         remoteArt: Bool) -> EndgameFace {
        let known = catalog.agent(id)
        let summary = summaryByID[id]
        return EndgameFace(
            id: id.rawValue,
            name: known?.name ?? summary?.name ?? "Agent",
            rarity: summary?.rarity ?? known?.rarity,
            attribute: summary?.attribute ?? known?.attribute,
            art: remoteArt ? known?.circleIcon : nil
        )
    }

    nonisolated static func buildWhySentences(
        boss: EndgameSquadScanBoss,
        agents: [AgentID],
        breakdown: TeamScoreBreakdown,
        catalog: PublicCatalog,
        summaryByID: [AgentID: HoYoLABAgentSummary]
    ) -> [EndgameSquadScanWhySentence] {
        let resolved: [(id: AgentID, name: String, attribute: Attribute?, specialty: Specialty?)] = agents.map { id in
            let known = catalog.agent(id)
            let summary = summaryByID[id]
            return (id, known?.name ?? summary?.name ?? "This agent",
                    summary?.attribute ?? known?.attribute,
                    summary?.specialty ?? known?.specialty)
        }
        let carry = resolved.first { $0.id == breakdown.primaryCarry } ?? resolved.first
        let carryName = carry?.name ?? "This squad"
        let bossLabel = boss.rackLabel
        let reasons = breakdown.reasons

        // 1. Element / Matchup sentence
        let weakness = boss.primaryWeakness
        let matchingWeakness = resolved.filter { item in
            guard let attr = item.attribute else { return false }
            return boss.weaknesses.contains(attr)
        }
        let elementSentence: EndgameSquadScanWhySentence
        if let primaryAttr = weakness, !matchingWeakness.isEmpty {
            let attrName = attributeName(primaryAttr)
            let bringers = joinNames(matchingWeakness.map(\.name))
            let verb = matchingWeakness.count > 1 ? "both bring it." : "brings it."
            let detail = matchingWeakness.count > 2 ? "and \(bringers) all bring it." : "and \(bringers) \(verb)"
            elementSentence = EndgameSquadScanWhySentence(
                id: "element",
                icon: .element(primaryAttr),
                lead: "\(attrName) hits \(bossLabel) hardest,",
                detail: detail
            )
        } else if reasons.contains(where: { $0.kind == .resistedCarry }) {
            let attr = carry?.attribute ?? .physical
            elementSentence = EndgameSquadScanWhySentence(
                id: "element",
                icon: .element(attr),
                lead: "\(bossLabel) resists \(carryName)'s attribute,",
                detail: "so buffs and timing do the heavy lifting."
            )
        } else if reasons.contains(where: { $0.kind == .offElement }) {
            let attr = weakness ?? carry?.attribute ?? .physical
            elementSentence = EndgameSquadScanWhySentence(
                id: "element",
                icon: .element(attr),
                lead: "\(carryName) runs off-element here,",
                detail: "relying on team synergy over weakness breaks."
            )
        } else {
            let attr = weakness ?? carry?.attribute ?? .physical
            elementSentence = EndgameSquadScanWhySentence(
                id: "element",
                icon: .element(attr),
                lead: "\(carryName) leads the damage,",
                detail: "with a clean matchup into \(bossLabel)."
            )
        }

        // 2. Rhythm / Timing / Role pairing sentence
        let stunner = resolved.first { $0.specialty == .stun && $0.id != carry?.id }
        let anomalyPair = resolved.filter { $0.specialty == .anomaly }
        let rhythmSentence: EndgameSquadScanWhySentence
        if let stunner, let carry, stunner.id != carry.id {
            rhythmSentence = EndgameSquadScanWhySentence(
                id: "rhythm",
                icon: .rhythm,
                lead: "\(stunner.name) stuns, \(carry.name) finishes.",
                detail: "Their timing lines up cleanly."
            )
        } else if anomalyPair.count >= 2 {
            rhythmSentence = EndgameSquadScanWhySentence(
                id: "rhythm",
                icon: .rhythm,
                lead: "\(anomalyPair[0].name) and \(anomalyPair[1].name) trigger Disorder.",
                detail: "Their buildup cycles flow smoothly together."
            )
        } else if reasons.contains(where: { $0.kind == .bossOpening }) {
            rhythmSentence = EndgameSquadScanWhySentence(
                id: "rhythm",
                icon: .rhythm,
                lead: "The squad exploits \(bossLabel)'s openings,",
                detail: "turning parries and windows into clean bursts."
            )
        } else if reasons.contains(where: { $0.kind == .archetypeMatchup && $0.points > 0 }) {
            rhythmSentence = EndgameSquadScanWhySentence(
                id: "rhythm",
                icon: .rhythm,
                lead: "The fight favors \(carryName)'s style,",
                detail: "keeping the rotation steady from start to finish."
            )
        } else if reasons.contains(where: { $0.kind == .fieldTimeCompetition }) {
            rhythmSentence = EndgameSquadScanWhySentence(
                id: "rhythm",
                icon: .rhythm,
                lead: "Two agents share field time,",
                detail: "so swap cleanly between burst windows."
            )
        } else if reasons.contains(where: { $0.kind == .stunnerless }) {
            rhythmSentence = EndgameSquadScanWhySentence(
                id: "rhythm",
                icon: .rhythm,
                lead: "No stunner anchors the burst window,",
                detail: "so damage stays steady across the fight."
            )
        } else {
            rhythmSentence = EndgameSquadScanWhySentence(
                id: "rhythm",
                icon: .rhythm,
                lead: "\(carryName) gets the field time needed,",
                detail: "with teammates rotating in cleanly."
            )
        }

        // 3. Support / Synergy / Bonus abilities sentence
        let supporter = resolved.first { ($0.specialty == .support || $0.specialty == .defense) && $0.id != carry?.id }
        let hasInactiveBonus = reasons.contains { $0.kind == .inactiveAdditionalAbility }
        let hasIncomplete = reasons.contains { $0.kind == .incompleteTeam }
        let synergySentence: EndgameSquadScanWhySentence
        if hasIncomplete {
            synergySentence = EndgameSquadScanWhySentence(
                id: "synergy",
                icon: .synergy,
                lead: "A stand-in slot covers this lineup,",
                detail: "keeping your other bosses staffed without overlap."
            )
        } else if hasInactiveBonus {
            synergySentence = EndgameSquadScanWhySentence(
                id: "synergy",
                icon: .synergy,
                lead: "Not every bonus ability switches on,",
                detail: "a fair trade to keep all three squads separate."
            )
        } else if let supporter {
            synergySentence = EndgameSquadScanWhySentence(
                id: "synergy",
                icon: .synergy,
                lead: "\(supporter.name) lifts them both,",
                detail: "and every bonus ability switches on."
            )
        } else if reasons.contains(where: { $0.kind == .supportless }) {
            synergySentence = EndgameSquadScanWhySentence(
                id: "synergy",
                icon: .synergy,
                lead: "Built for direct damage here,",
                detail: "saving your supports for the other fights."
            )
        } else {
            synergySentence = EndgameSquadScanWhySentence(
                id: "synergy",
                icon: .synergy,
                lead: "Team buffs pass cleanly to \(carryName),",
                detail: "and every bonus ability switches on."
            )
        }

        return [elementSentence, rhythmSentence, synergySentence]
    }

    nonisolated private static func attributeName(_ attribute: Attribute) -> String {
        switch attribute {
        case .fire: "Fire"
        case .ice: "Ice"
        case .electric: "Electric"
        case .ether: "Ether"
        case .physical: "Physical"
        case .wind: "Wind"
        default: attribute.rawValue.capitalized
        }
    }

    nonisolated private static func joinNames(_ names: [String]) -> String {
        switch names.count {
        case 0: ""
        case 1: names[0]
        case 2: "\(names[0]) and \(names[1])"
        default: "\(names[0]), \(names[1]), and \(names[2])"
        }
    }
}
