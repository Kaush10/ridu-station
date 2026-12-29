import Foundation
import StationCore

enum CodexDeckTarget: Hashable {
    case route(CodexSheetRoute)
    case build(AgentID)
}

struct CodexCover: Hashable {
    struct Well: Hashable {
        let lead: String
        let trail: String
    }

    let kicker: String
    let figure: Int
    let unit: String
    let sideLabel: String?
    let sideValue: String?
    let well: Well
    var specialty: Specialty?
    var ranks: [Rarity: Int] = [:]
}

struct CodexDeck: Hashable {
    struct MemoInput: Equatable {
        let board: CodexBoard
        let query: CodexSearchQuery
        let sort: String
        let group: String?
        let equippedOnly: Bool
        let bossesCountdown: String?
    }

    struct MemoResult {
        let matches: Set<String>?
        let deck: CodexDeck
    }

    @MainActor final class Memo {
        private var memo = StationLiveMemo<MemoInput, MemoResult>()

        func value(
            codex: CodexBoard.Projection, query: CodexSearchQuery,
            sort: String, group: String?, equippedOnly: Bool, now: Date
        ) -> MemoResult {
            let board = codex.board
            let category = CodexCategory(query.category)
            let countdown = category == .bosses ? board.cycle?.brief.countdown(at: now, region: board.region) : nil
            let input = MemoInput(
                board: board, query: query, sort: sort, group: group,
                equippedOnly: equippedOnly, bossesCountdown: countdown
            )
            return memo.value(for: input) {
                let matches = CodexDeck.matches(query, surface: codex.surface, board: board)
                let deck = CodexDeck.make(board, query: query, matches: matches, sort: sort, group: group,
                                          equippedOnly: equippedOnly, now: now)
                return MemoResult(matches: matches, deck: deck)
            }
        }
    }

    let category: CodexCategory
    let kind: DeckKind
    let sections: [DeckSection]
    let targets: [String: CodexDeckTarget]
    let cover: CodexCover
    let readout: String

    var isEmpty: Bool { sections.allSatisfy(\.cards.isEmpty) }

    /// What each card opens, in the order the Gallery and the Ledger both draw them.
    var order: [CodexDeckTarget] { sections.flatMap(\.cards).compactMap { targets[$0.id] } }

    static func make(_ board: CodexBoard, query: CodexSearchQuery, matches: Set<String>?, sort: String, group: String?,
                     equippedOnly: Bool, now: Date) -> CodexDeck {
        let category = CodexCategory(query.category)
        let options = Options(matches: matches, sort: sort, group: group ?? defaultGroup(category) ?? "",
                              equippedOnly: equippedOnly)
        let built = switch category {
        case .bosses: bosses(board, options, now: now)
        case .wEngines: wEngines(board, options, query: query)
        case .driveDiscs: driveDiscs(board, options)
        case .bangboos: bangboos(board, options)
        case .agents: agents(board, options)
        }
        let shown = Set(built.sections.flatMap { $0.cards.map(\.id) }).count
        var readout = matches == nil ? built.readout
            : "\(shown) \(shown == 1 ? "MATCH" : "MATCHES") · \(noun(category))"
        if shown == 0, matches != nil, !query.tokens.isEmpty {
            let total = CodexScreen.counts(board)[category] ?? 0
            let filters = query.tokens.map { CodexSearchSurface.shortTitle($0).uppercased() }
            readout = (["0 OF \(total)"] + filters).joined(separator: " · ")
        }
        return CodexDeck(category: category, kind: built.kind, sections: built.sections.filter { !$0.cards.isEmpty },
                         targets: built.targets, cover: built.cover, readout: readout)
    }

    static func matches(_ query: CodexSearchQuery, surface: CodexSearchSurface, board: CodexBoard) -> Set<String>? {
        guard !query.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !query.tokens.isEmpty else {
            return nil
        }
        return board.rowIDs(surface.search(query).matches)
    }

    static func defaultSort(_ category: CodexCategory) -> String {
        switch category {
        case .bosses: "cycle"
        case .wEngines: "rank"
        case .driveDiscs: "usage"
        case .bangboos, .agents: "level"
        }
    }

    static func defaultGroup(_ category: CodexCategory) -> String? {
        switch category {
        case .bosses: "cycle"
        case .wEngines: "owned"
        case .driveDiscs: "domain"
        case .bangboos, .agents: nil
        }
    }

    static func noun(_ category: CodexCategory) -> String {
        switch category {
        case .bosses: "BOSSES"
        case .wEngines: "W-ENGINES"
        case .driveDiscs: "DISC SETS"
        case .bangboos: "BANGBOOS"
        case .agents: "AGENTS"
        }
    }

    private struct Options {
        let matches: Set<String>?
        let sort: String
        let group: String
        let equippedOnly: Bool

        func keeps(_ id: String) -> Bool { matches?.contains(id) ?? true }
    }

    private struct Built {
        let kind: DeckKind
        var sections: [DeckSection] = []
        var targets: [String: CodexDeckTarget] = [:]
        let cover: CodexCover
        let readout: String

        init(kind: DeckKind, cover: CodexCover, readout: String) {
            self.kind = kind
            self.cover = cover
            self.readout = readout
        }

        mutating func section(_ id: String, _ title: String, count: String? = nil, icon: DeckSectionIcon? = nil,
                              form: DeckSectionForm = .grid(columns: 3), trailing: DeckSectionTrailing? = nil,
                              cards: [(DeckCard, CodexDeckTarget)]) {
            for (card, target) in cards { targets[card.id] = target }
            sections.append(DeckSection(id: id, title: title, count: count ?? "\(cards.count)", icon: icon,
                                        cards: cards.map(\.0), form: form, trailing: trailing))
        }
    }

    private static func bosses(_ board: CodexBoard, _ options: Options, now: Date) -> Built {
        let inCycle = board.bosses.filter(\.isInCurrentCycle)
        let cycle = board.cycle.flatMap { inCycle.isEmpty ? nil : $0 }
        let format = EndgameFormat(region: board.region)
        let cover = CodexCover(
            kicker: cycle == nil ? "BOSSES · CATALOG" : "BOSSES · CYCLE + CATALOG", figure: board.bosses.count,
            unit: "bosses", sideLabel: cycle.map { _ in "THIS CYCLE · \(inCycle.count)" },
            sideValue: cycle.map { "\(format.day($0.startsAt)) – \(format.day($0.endsAt))" },
            well: cycle.map { cycle in
                CodexCover.Well(lead: cycle.brief.countdown(at: now, region: board.region),
                                trail: "★\(cycle.stars.map(String.init) ?? DeckFormat.ungraded) · "
                                    + (cycle.score.map(EndgameFormat.number) ?? DeckFormat.ungraded))
            } ?? CodexCover.Well(lead: "NO LIVE CYCLE", trail: ""))
        var built = Built(kind: .bosses, cover: cover,
                          readout: cycle == nil ? "\(board.bosses.count) BOSSES"
                              : "\(board.bosses.count) BOSSES · \(inCycle.count) THIS CYCLE")
        let names = DeckFormat.bossNames(board.bosses)
        let rows = sortedBosses(board.bosses.filter { options.keeps($0.id) }, by: options.sort, names: names)
        func cards(_ rows: [CodexBoard.BossRow]) -> [(DeckCard, CodexDeckTarget)] {
            rows.map { (DeckCard(boss: $0, name: names[$0.id, default: $0.name]), .route(.bossDossier(bossName: $0.name))) }
        }
        if options.group == "tier" {
            var tiers: [String] = []
            for row in rows where !tiers.contains(row.tier ?? "Other") { tiers.append(row.tier ?? "Other") }
            for tier in tiers {
                built.section("bosses-tier-\(tier)", tier, cards: cards(rows.filter { ($0.tier ?? "Other") == tier }))
            }
            return built
        }
        if let cycle {
            built.section("bosses-cycle", "This cycle", icon: .lamp, form: .rail,
                          trailing: cycle.buffIcons.isEmpty ? nil : .stageBuffs(icons: cycle.buffIcons),
                          cards: cards(rows.filter(\.isInCurrentCycle)))
        }
        built.section("bosses-catalog", "Catalog", cards: cards(rows.filter { cycle == nil || !$0.isInCurrentCycle }))
        return built
    }

    private static func sortedBosses(_ rows: [CodexBoard.BossRow], by sort: String,
                                     names: [CodexBoard.BossRow.ID: String]) -> [CodexBoard.BossRow] {
        switch sort {
        case "name": rows.sorted { names[$0.id, default: $0.name].localizedStandardCompare(names[$1.id, default: $1.name]) == .orderedAscending }
        case "hp": rows.enumerated().sorted { ($0.element.hp ?? .min, -$0.offset) > ($1.element.hp ?? .min, -$1.offset) }.map(\.element)
        default: rows
        }
    }

    private static func wEngines(_ board: CodexBoard, _ options: Options, query: CodexSearchQuery) -> Built {
        let engines = board.wEngines
        let owned = engines.filter { $0.equippedCount > 0 }
        let wearers = owned.reduce(0) { $0 + $1.equippedCount }
        let cover: CodexCover
        if query.text.isEmpty, query.tokens.count == 1, case let .specialty(specialty) = query.tokens.first {
            let matching = engines.filter { $0.specialty == specialty }
            cover = CodexCover(kicker: "W-ENGINES · \(specialty.rawValue.uppercased())", figure: matching.count,
                               unit: "of \(engines.count)", sideLabel: nil, sideValue: nil,
                               well: .init(lead: rankSplit(matching.map(\.rarity)), trail: ""),
                               specialty: specialty, ranks: Dictionary(grouping: matching, by: \.rarity).mapValues(\.count))
        } else {
            cover = CodexCover(kicker: "W-ENGINES · ALL RANKS", figure: engines.count, unit: "W-Engines",
                               sideLabel: "ON YOUR AGENTS", sideValue: "\(owned.count) of \(engines.count)",
                               well: CodexCover.Well(lead: rankSplit(engines.map(\.rarity)),
                                                     trail: "WORN BY \(wearers) \(wearers == 1 ? "AGENT" : "AGENTS")"))
        }
        var built = Built(kind: .wEngines, cover: cover,
                          readout: "\(engines.count) W-ENGINES · \(owned.count) YOURS")
        let rows = engines
            .filter { options.keeps("\($0.id)") && (!options.equippedOnly || $0.equippedCount > 0) }
            .sorted { a, b in
                switch options.sort {
                case "name": a.name.localizedStandardCompare(b.name) == .orderedAscending
                case "baseATK": (a.baseATK?.upperBound ?? .min, b.name) > (b.baseATK?.upperBound ?? .min, a.name)
                default: (a.rarity, b.name) > (b.rarity, a.name)
                }
            }
        func cards(_ rows: [CodexBoard.WEngineRow]) -> [(DeckCard, CodexDeckTarget)] {
            rows.map { (DeckCard(wEngine: $0), .route(.wEngine(id: $0.id, name: $0.name))) }
        }
        switch options.group {
        case "specialty":
            for specialty in CodexStyle.filterSpecialties {
                built.section("wengines-\(specialty.rawValue)", specialty.rawValue,
                              icon: .icon(CodexArtwork.icon(for: specialty)),
                              cards: cards(rows.filter { $0.specialty == specialty }))
            }
        case "none":
            built.section("wengines-all", "W-Engines", cards: cards(rows))
        default:
            built.section("wengines-owned", "On your agents", cards: cards(rows.filter { $0.equippedCount > 0 }))
            let catalog = rows.filter { $0.equippedCount == 0 }
            let ranks = [Rarity.s, .a, .b].filter { rank in catalog.contains { $0.rarity == rank } }
            if options.sort == "rank", ranks.count > 1 {
                for rank in ranks {
                    built.section("wengines-catalog-\(rank.rawValue)", "Catalog · \(rank.rawValue)-rank",
                                  cards: cards(catalog.filter { $0.rarity == rank }))
                }
            } else {
                built.section("wengines-catalog", "Catalog", cards: cards(catalog))
            }
        }
        return built
    }

    private static func driveDiscs(_ board: CodexBoard, _ options: Options) -> Built {
        let sets = board.driveDiscs
        let inUse = sets.filter { $0.equippedCount > 0 }
        let top = sets.max { ($0.equippedCount, $1.name) < ($1.equippedCount, $0.name) }.flatMap { $0.equippedCount > 0 ? $0 : nil }
        let domains = Set(sets.map(\.domainName))
        let cover = CodexCover(
            kicker: "DRIVE DISCS · BY DOMAIN", figure: sets.count, unit: "sets", sideLabel: "IN USE",
            sideValue: "\(inUse.count) of \(sets.count)",
            well: CodexCover.Well(lead: top.map { "TOP · \(($0.name.split(separator: " ").first.map(String.init) ?? $0.name).uppercased()) ×\($0.equippedCount)" }
                                      ?? "NONE IN USE",
                                  trail: "\(domains.count) DOMAINS"))
        var built = Built(kind: .driveDiscs, cover: cover, readout: "\(sets.count) DISC SETS · \(inUse.count) IN USE")
        let byName = options.sort == "name"
        func ordered(_ rows: [CodexBoard.DriveDiscRow]) -> [CodexBoard.DriveDiscRow] {
            rows.sorted { a, b in
                byName ? a.name.localizedStandardCompare(b.name) == .orderedAscending
                    : (a.equippedCount, b.name) > (b.equippedCount, a.name)
            }
        }
        func cards(_ rows: [CodexBoard.DriveDiscRow]) -> [(DeckCard, CodexDeckTarget)] {
            rows.map { (DeckCard(disc: $0, face: $0.icon ?? $0.face), .route(.driveDisc(id: $0.id, name: $0.name))) }
        }
        let rows = sets.filter { options.keeps("\($0.id)") }
        guard options.group != "none" else {
            built.section("discs-all", "Drive Discs", form: .grid(columns: 2), cards: cards(ordered(rows)))
            return built
        }
        let usage = Dictionary(grouping: sets, by: \.domainName).mapValues { $0.reduce(0) { $0 + $1.equippedCount } }
        let names = usage.keys.sorted { a, b in
            byName ? a.localizedStandardCompare(b) == .orderedAscending : (usage[a] ?? 0, b) > (usage[b] ?? 0, a)
        }
        for name in names {
            built.section("discs-\(name)", name, count: "", form: .grid(columns: 2),
                          trailing: .note("\(usage[name] ?? 0) on agents"),
                          cards: cards(ordered(rows.filter { $0.domainName == name })))
        }
        return built
    }

    private static func bangboos(_ board: CodexBoard, _ options: Options) -> Built {
        let all = board.bangboos
        let owned = all.filter { $0.ownedLevel != nil }
        let topLevel = owned.compactMap(\.ownedLevel).max()
        let cover = CodexCover(
            kicker: "BANGBOOS · S + A", figure: all.count, unit: "Bangboos", sideLabel: "YOURS",
            sideValue: "\(owned.count) of \(all.count)",
            well: CodexCover.Well(lead: rankSplit(all.map(\.rarity)),
                                  trail: topLevel.map { level in "TOP · LV \(level) ×\(owned.count { $0.ownedLevel == level })" }
                                      ?? "NONE YOURS"))
        var built = Built(kind: .codexBangboos, cover: cover, readout: "\(all.count) BANGBOOS · \(owned.count) YOURS")
        let rows = all.filter { options.keeps($0.id) }
        func byName(_ a: CodexBoard.BangbooRow, _ b: CodexBoard.BangbooRow) -> Bool {
            a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
        func ordered(_ rows: [CodexBoard.BangbooRow]) -> [CodexBoard.BangbooRow] {
            rows.sorted { a, b in
                let level = (a.ownedLevel ?? 0, b.ownedLevel ?? 0)
                switch options.sort {
                case "name": return byName(a, b)
                case "rank":
                    if a.rarity != b.rarity { return a.rarity > b.rarity }
                    return level.0 != level.1 ? level.0 > level.1 : byName(a, b)
                default:
                    if level.0 != level.1 { return level.0 > level.1 }
                    return a.rarity != b.rarity ? a.rarity > b.rarity : byName(a, b)
                }
            }
        }
        func cards(_ rows: [CodexBoard.BangbooRow]) -> [(DeckCard, CodexDeckTarget)] {
            rows.map { (DeckCard(codexBangboo: $0), .route(.bangboo(name: $0.name))) }
        }
        built.section("codex-bangboos-yours", "Yours", icon: .lamp, cards: cards(ordered(rows.filter { $0.ownedLevel != nil })))
        built.section("codex-bangboos-catalog", "Catalog", cards: cards(ordered(rows.filter { $0.ownedLevel == nil })))
        return built
    }

    private static func agents(_ board: CodexBoard, _ options: Options) -> Built {
        let all = board.agents
        let owned = all.filter { $0.owned != nil }
        let comingIDs = Set(board.coming.compactMap(\.agentID))
        let coming = board.coming.filter { row in !(row.agentID.map { id in owned.contains { $0.id == id } } ?? false) }
        let cover = CodexCover(kicker: "AGENTS · FULL ROSTER", figure: all.count, unit: "agents", sideLabel: "YOURS",
                               sideValue: "\(owned.count) of \(all.count)",
                               well: CodexCover.Well(lead: rankSplit(all.compactMap(\.rarity)),
                                                     trail: "\(coming.count) COMING"))
        var built = Built(kind: .codexAgents, cover: cover, readout: "\(all.count) AGENTS · \(owned.count) YOURS")
        let rows = all.filter { options.keeps("\($0.id.rawValue)") }
        func byName(_ a: CodexBoard.AgentRow, _ b: CodexBoard.AgentRow) -> Bool {
            a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
        func ordered(_ rows: [CodexBoard.AgentRow]) -> [CodexBoard.AgentRow] {
            rows.sorted { a, b in
                let level = (a.owned?.level ?? 0, b.owned?.level ?? 0)
                let rank = (a.rarity ?? .unknown, b.rarity ?? .unknown)
                switch options.sort {
                case "name": return byName(a, b)
                case "rank":
                    if rank.0 != rank.1 { return rank.0 > rank.1 }
                    return level.0 != level.1 ? level.0 > level.1 : byName(a, b)
                default:
                    if level.0 != level.1 { return level.0 > level.1 }
                    return rank.0 != rank.1 ? rank.0 > rank.1 : byName(a, b)
                }
            }
        }
        built.section("codex-agents-yours", "Yours", icon: .lamp,
                      cards: ordered(rows.filter { $0.owned != nil }).map { (DeckCard(codexAgent: $0), .build($0.id)) })
        built.section("codex-agents-catalog", "Not yours yet",
                      cards: ordered(rows.filter { $0.owned == nil && !comingIDs.contains($0.id) })
                          .map { (DeckCard(codexAgent: $0), .route(.agentKit(name: $0.referenceName))) })
        built.section("codex-agents-coming", "Coming",
                      cards: coming.filter { row in options.matches == nil || row.agentID.map { options.keeps("\($0.rawValue)") } == true }
                          .map { (DeckCard(codexComing: $0), .route(.agentKit(name: $0.name))) })
        return built
    }

    private static func rankSplit(_ ranks: [Rarity]) -> String {
        [Rarity.s, .a, .b].compactMap { rank in
            let count = ranks.count { $0 == rank }
            return count > 0 ? "\(rank.rawValue) \(count)" : nil
        }
        .joined(separator: " · ")
    }
}

extension CodexBoard {
    /// Search can offer a result outside the current filters. Resolve it against the catalog, not just the visible cards.
    func searchTarget(_ id: String) -> CodexDeckTarget? {
        let parts = id.split(separator: "-", maxSplits: 1)
        guard parts.count == 2 else { return nil }
        let key = String(parts[1])
        switch parts[0] {
        case "boss": return .route(.bossDossier(bossName: key))
        case "engine":
            return wEngines.first { $0.id == Int(key) }.map { .route(.wEngine(id: $0.id, name: $0.name)) }
        case "disc":
            return driveDiscs.first { $0.id == Int(key) }.map { .route(.driveDisc(id: $0.id, name: $0.name)) }
        case "bangboo":
            return bangboos.first { $0.id == key || $0.name == key }.map { .route(.bangboo(name: $0.name)) }
        case "agent":
            guard let raw = Int(key) else { return nil }
            let agent = AgentID(raw)
            if let row = agents.first(where: { $0.id == agent }) {
                return row.owned == nil ? .route(.agentKit(name: row.referenceName)) : .build(agent)
            }
            return coming.first { $0.agentID == agent }.map { .route(.agentKit(name: $0.name)) }
        default: return nil
        }
    }

    func rowIDs(_ items: [CodexSearchItem]) -> Set<String> {
        var ids = Set<String>()
        ids.reserveCapacity(items.count)
        var bossIDByKey: [String: String]?
        for item in items {
            switch item {
            case let .boss(boss):
                if bossIDByKey == nil {
                    var map: [String: String] = [:]
                    map.reserveCapacity(bosses.count * 2)
                    for row in bosses {
                        if map[row.id] == nil { map[row.id] = row.id }
                        let norm = CodexKey.normalize(row.name)
                        if map[norm] == nil { map[norm] = row.id }
                    }
                    bossIDByKey = map
                }
                let key = CodexKey.normalize(boss.name)
                if let id = bossIDByKey?[key] { ids.insert(id) }
            case let .wEngine(engine): ids.insert("\(engine.id)")
            case let .driveDisc(disc): ids.insert("\(disc.id)")
            case let .bangboo(bangboo): ids.insert(bangboo.id.map(String.init) ?? CodexKey.normalize(bangboo.name))
            case let .agent(agent): ids.insert("\(agent.id.rawValue)")
            }
        }
        return ids
    }
}
