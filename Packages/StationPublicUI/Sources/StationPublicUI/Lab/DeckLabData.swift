#if DEBUG
import StationCore
import StationDesignKit
import SwiftUI

@MainActor
struct DeckLabData {
    let agents: AgentsBoard
    let codex: CodexBoard
    let catalog: PublicCatalog
    let remoteArt: Bool
    private let inputs: PublicInputs

    init(_ station: PublicStation) {
        agents = station.agentsBoard
        codex = station.codexBoard
        inputs = station.inputs
        catalog = inputs.catalog
        remoteArt = inputs.remoteArt
    }

    var agentSurfaceWithBurnice: AgentSearchSurface {
        var roster = agents.agents.compactMap { catalog.agent($0.id) }
        if let burnice = catalog.agent(AgentID(1171)), !roster.contains(where: { $0.id == burnice.id }) {
            roster.append(burnice)
        }
        return AgentSearchSurface(agents: roster, builtAgentIDs: Set(agents.agents.filter(\.isBuilt).map(\.id)),
                                  remoteArt: remoteArt)
    }

    var codexSurface: CodexSearchSurface {
        CodexSearchSurface(engine: CodexSearchEngine(inputs), remoteArt: remoteArt)
    }

    struct Options {
        var sort: String
        var group: String
        var agentTokens: [AgentSearchToken]
        var codexTokens: [CodexSearchToken]
        var starredFirst: Bool
        var equippedOnly: Bool
        var text: String
    }

    func card(bangboo: AgentsBoard.Bangboo) -> DeckCard {
        DeckCard(bangboo: bangboo, catalog: catalog.bangboos.first { $0.id == bangboo.id })
    }

    func card(disc: CodexBoard.DriveDiscRow) -> DeckCard {
        let set = catalog.discSets.first { $0.id == disc.id }
        let face = remoteArt ? set.flatMap { DiscFace.url(for: $0, detail: nil, size: DeckStyle.object) } : nil
        return DeckCard(disc: disc, face: disc.icon ?? face)
    }

    func card(codexAgent row: CodexBoard.AgentRow) -> DeckCard {
        let known = catalog.agent(row.id)
        return DeckCard(codexAgent: row, rarity: known?.rarity, portrait: remoteArt ? known?.portrait : nil,
                        face: remoteArt ? catalog.artFace(for: row.id) : nil, owned: agents.agent(row.id))
    }

    func sections(_ kind: DeckKind, _ options: Options) -> [DeckSection] {
        let sections: [DeckSection] = switch kind {
        case .agents: agentSections(options)
        case .bangboos: bangbooSections(options)
        case .bosses: bossSections(options)
        case .wEngines: wEngineSections(options)
        case .driveDiscs: discSections(options)
        case .codexBangboos: codexBangbooSections(options)
        case .codexAgents: codexAgentSections(options)
        }
        guard !options.text.isEmpty else { return sections }
        return sections.compactMap { section in
            let cards = section.cards.filter { $0.name.localizedStandardContains(options.text) }
            return cards.isEmpty ? nil : DeckSection(id: section.id, title: section.title, count: "\(cards.count)",
                                                    icon: section.icon, cards: cards)
        }
    }

    private func agentSections(_ options: Options) -> [DeckSection] {
        var query = AgentsQuery()
        query.sort = AgentsQuery.Sort(rawValue: options.sort) ?? .level
        query.starredFirst = options.starredFirst
        for token in options.agentTokens {
            switch token {
            case .attribute(let attribute): query.attributes.insert(attribute)
            case .specialty(let specialty): query.specialties.insert(specialty)
            case .rank(let rarity): query.rarities.insert(rarity)
            case .built: query.builtOnly = true
            }
        }
        var sections = agents.sections(query).map { section in
            Self.section("agents-\(AgentsFormat.sectionTitle(section.kind))", AgentsFormat.sectionTitle(section.kind),
                         icon: section.kind == .starred ? .star : nil, section.agents.map(DeckCard.init(agent:)))
        }
        if !agents.coming.isEmpty, !query.isFiltered {
            sections.append(Self.section("agents-coming", "Coming", icon: nil, agents.coming.map(DeckCard.init(coming:))))
        }
        return sections
    }

    private func bangbooSections(_ options: Options) -> [DeckSection] {
        let attributes = Set(options.agentTokens.compactMap { if case .attribute(let a) = $0 { a } else { nil } })
        let rows = agents.bangboos
            .filter { row in
                attributes.isEmpty || catalog.bangboos.first { $0.id == row.id }?.attribute.map(attributes.contains) == true
            }
            .sorted { options.sort == "name" ? $0.name < $1.name : ($0.level, $0.rank) > ($1.level, $1.rank) }
        return [Self.section("bangboos", "Bangboos", icon: nil, rows.map(card(bangboo:)))].filter { !$0.cards.isEmpty }
    }

    private func bossSections(_ options: Options) -> [DeckSection] {
        let matching = codex.bosses.filter { row in
            options.codexTokens.allSatisfy { token in
                switch token {
                case .weakness(let attribute): row.weaknesses.contains(attribute)
                case .resists(let attribute): row.resistances.contains(attribute)
                default: true
                }
            }
        }
        let rows = switch options.sort {
        case "name": matching.sorted { DeckFormat.bossName($0.name) < DeckFormat.bossName($1.name) }
        case "hp": matching.sorted { ($0.hp ?? .min) > ($1.hp ?? .min) }
        default: matching
        }
        if options.group == "tier" {
            var seen = Set<String>()
            let tiers = rows.map { $0.tier ?? "Other" }.filter { seen.insert($0).inserted }
            return tiers.map { tier in
                Self.section("bosses-\(tier)", tier, icon: nil,
                             rows.filter { ($0.tier ?? "Other") == tier }.map(DeckCard.init(boss:)))
            }
        }
        return [Self.section("bosses-cycle", "This cycle", icon: .lamp,
                             rows.filter(\.isInCurrentCycle).map(DeckCard.init(boss:))),
                Self.section("bosses-all", "All bosses", icon: nil,
                             rows.filter { !$0.isInCurrentCycle }.map(DeckCard.init(boss:)))]
            .filter { !$0.cards.isEmpty }
    }

    var hasHP: Bool { codex.bosses.contains { $0.hp != nil } }

    var hasBaseATK: Bool { codex.wEngines.contains { $0.baseATK != nil } }

    private func wEngineSections(_ options: Options) -> [DeckSection] {
        let rows = codex.wEngines
            .filter { row in
                (!options.equippedOnly || row.equippedCount > 0) && options.codexTokens.allSatisfy { token in
                    switch token {
                    case .rank(let rarity): row.rarity == rarity
                    case .specialty(let specialty): row.specialty == specialty
                    default: true
                    }
                }
            }
            .sorted { a, b in
                switch options.sort {
                case "name": a.name < b.name
                case "baseATK": (a.baseATK?.upperBound ?? 0) > (b.baseATK?.upperBound ?? 0)
                default: (a.rarity, b.name) > (b.rarity, a.name)
                }
            }
        switch options.group {
        case "rank":
            return [Rarity.s, .a, .b].map { rarity in
                Self.section("wengines-\(rarity.rawValue)", "\(rarity.rawValue)-Rank", icon: nil,
                             rows.filter { $0.rarity == rarity }.map(DeckCard.init(wEngine:)))
            }
            .filter { !$0.cards.isEmpty }
        case "none":
            return [Self.section("wengines", "W-Engines", icon: nil, rows.map(DeckCard.init(wEngine:)))]
        default:
            return CodexStyle.filterSpecialties.map { specialty in
                Self.section("wengines-\(specialty.rawValue)", specialty.rawValue,
                             icon: .icon(CodexArtwork.icon(for: specialty)),
                             rows.filter { $0.specialty == specialty }.map(DeckCard.init(wEngine:)))
            }
            .filter { !$0.cards.isEmpty }
        }
    }

    var domains: [String] { Array(Set(codex.driveDiscs.map(\.domainName))).sorted() }

    private func discSections(_ options: Options) -> [DeckSection] {
        let domains = Set(options.codexTokens.compactMap { if case .domain(let d) = $0 { d } else { nil } })
        let rows = codex.driveDiscs.filter { domains.isEmpty || domains.contains($0.domainName) }
            .sorted { $0.name < $1.name }
        guard options.sort == "domain" else {
            return [Self.section("discs", "Drive Discs", icon: nil, rows.map(card(disc:)))].filter { !$0.cards.isEmpty }
        }
        return self.domains.map { domain in
            Self.section("discs-\(domain)", domain, icon: nil, rows.filter { $0.domainName == domain }.map(card(disc:)))
        }
        .filter { !$0.cards.isEmpty }
    }

    var factions: [String] { Array(Set(codex.bangboos.compactMap(\.faction))).sorted() }

    private func codexBangbooSections(_ options: Options) -> [DeckSection] {
        let rows = codex.bangboos
            .filter { row in
                options.codexTokens.allSatisfy { token in
                    switch token {
                    case .attribute(let attribute): row.attribute == attribute
                    case .faction(let faction): row.faction == faction
                    default: true
                    }
                }
            }
            .sorted { options.sort == "name" ? $0.name < $1.name : ($0.rarity, $1.name) > ($1.rarity, $0.name) }
        let attributes = AgentsStyle.attributes.filter { attribute in rows.contains { $0.attribute == attribute } }
        return attributes.map { attribute in
            Self.section("codex-bangboos-\(attribute.rawValue)", attribute.rawValue,
                         icon: .icon(CodexArtwork.icon(for: attribute)),
                         rows.filter { $0.attribute == attribute }.map(DeckCard.init(codexBangboo:)))
        } + [Self.section("codex-bangboos-other", "Other", icon: nil,
                          rows.filter { $0.attribute.map(attributes.contains) != true }.map(DeckCard.init(codexBangboo:)))]
            .filter { !$0.cards.isEmpty }
    }

    private func codexAgentSections(_ options: Options) -> [DeckSection] {
        let rows = codex.agents
            .filter { row in
                options.codexTokens.allSatisfy { token in
                    switch token {
                    case .specialty(let specialty): row.specialty == specialty
                    case .attribute(let attribute): row.attribute == attribute
                    case .rank(let rarity): catalog.agent(row.id)?.rarity == rarity
                    default: true
                    }
                }
            }
            .sorted { a, b in
                guard options.sort == "rank" else { return a.name < b.name }
                return (catalog.agent(a.id)?.rarity ?? .unknown, b.name) > (catalog.agent(b.id)?.rarity ?? .unknown, a.name)
            }
        return CodexStyle.filterSpecialties.map { specialty in
            Self.section("codex-agents-\(specialty.rawValue)", specialty.rawValue,
                         icon: .icon(CodexArtwork.icon(for: specialty)),
                         rows.filter { $0.specialty == specialty }.map(card(codexAgent:)))
        }
        .filter { !$0.cards.isEmpty }
    }

    private static func section(_ id: String, _ title: String, icon: DeckSectionIcon?, _ cards: [DeckCard]) -> DeckSection {
        DeckSection(id: id, title: title, count: "\(cards.count)", icon: icon, cards: cards)
    }
}
#endif
