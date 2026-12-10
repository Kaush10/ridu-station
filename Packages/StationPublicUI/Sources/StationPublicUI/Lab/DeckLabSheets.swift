#if DEBUG
import StationCore
import StationDesignKit
import SwiftUI

struct DeckLabFamily: View {
    let data: DeckLabData

    var body: some View {
        let agents = Array(data.agents.agents.prefix(3)).map(DeckCard.init(agent:))
        let coming = data.agents.coming.prefix(2).map { DeckCard(coming: $0) }
            + data.agents.coming.prefix(1).map { DeckCard(coming: AgentsBoard.Coming(
                name: "Hugie Hermond", rarity: $0.rarity, attribute: .ice, art: nil, face: nil, opens: $0.opens)) }
        let bangboos = data.agents.bangboos.prefix(2).map(data.card(bangboo:))
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                group("STARRED · 3-UP", agents)
                group("SELECT MODE · 2 PICKED · REST 0.42", agents, picked: [agents.first?.id, agents.last?.id])
                group("COMING · NO ART", coming)
                group("BANGBOO · OWNED", bangboos)
                group("CODEX TILES", codexTiles)
            }
            .padding(.vertical, 12)
        }
        .scrollIndicators(.hidden)
    }

    private var codexTiles: [DeckCard] {
        let codex = data.codex
        let engines = [codex.wEngines.first { $0.equippedCount > 0 }, codex.wEngines.first { $0.equippedCount == 0 }]
        let bosses = codex.bosses.first { $0.isInCurrentCycle && $0.art != nil } ?? codex.bosses.first
        let noArt = codex.bosses.first { $0.art == nil }.map(DeckCard.init(boss:))
            ?? codex.bosses.last.map { DeckCard(boss: $0).withArt(.monogram(AgentsPortrait.monogram(DeckFormat.bossName($0.name)),
                                                                             label: "NO ART PUBLISHED")) }
        let disc = codex.driveDiscs.first { $0.equippedCount > 0 } ?? codex.driveDiscs.first
        let bangboos = [codex.bangboos.first { $0.ownedLevel != nil }, codex.bangboos.first { $0.ownedLevel == nil }]
        let agents = [codex.agents.first { data.agents.agent($0.id) != nil },
                      codex.agents.first { data.agents.agent($0.id) == nil }]
        return engines.compactMap { $0.map(DeckCard.init(wEngine:)) }
            + [bosses.map(DeckCard.init(boss:)), noArt, disc.map(data.card(disc:))].compactMap { $0 }
            + bangboos.compactMap { $0.map(DeckCard.init(codexBangboo:)) }
            + agents.compactMap { $0.map(data.card(codexAgent:)) }
    }

    private func group(_ title: String, _ cards: [DeckCard], picked: [String?] = []) -> some View {
        let picked = Set(picked.compactMap { $0 })
        return VStack(alignment: .leading, spacing: 10) {
            Text(title).publicText(DeckLabStyle.slot).padding(.horizontal, 16)
            GlassEffectContainer {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 20) {
                    ForEach(cards) { card in
                        DeckTile(card: card, isSelected: picked.contains(card.id))
                            .opacity(!picked.isEmpty && !picked.contains(card.id) ? DeckStyle.dim : 1)
                    }
                }
            }
            .padding(.horizontal, 16)
        }
    }
}

struct DeckLabLedger: View {
    let data: DeckLabData

    var body: some View {
        let codex = data.codex
        let starred = Array(data.agents.agents.prefix(3)).map(DeckCard.init(agent:))
        let options = DeckLabData.Options(sort: "", group: "", agentTokens: [], codexTokens: [], starredFirst: true,
                                          equippedOnly: false, text: "")
        let candidates: [(String, DeckKind, DeckSection?)] = [
            ("01.3a AGENTS", .agents, DeckSection(id: "a", title: "Starred", count: "\(starred.count)", icon: .star,
                                                 cards: starred)),
            ("01.3b BANGBOOS", .bangboos, data.sections(.bangboos, options).first),
            ("01.3c W-ENGINES", .wEngines, Self.pair(data.sections(.wEngines, DeckLabData.Options(
                sort: "rank", group: "specialty", agentTokens: [], codexTokens: [], starredFirst: true,
                equippedOnly: false, text: "")))),
            ("01.3d BOSSES", .bosses, Self.first(DeckSection(id: "d", title: "This cycle",
                                                             count: "\(codex.bosses.filter(\.isInCurrentCycle).count)",
                                                             icon: .lamp, cards: codex.bosses.prefix(3).map(DeckCard.init(boss:))))),
            ("01.3e DRIVE DISCS", .driveDiscs, Self.first(data.sections(.driveDiscs, DeckLabData.Options(
                sort: "domain", group: "", agentTokens: [], codexTokens: [], starredFirst: true, equippedOnly: false,
                text: "")).first)),
            ("01.3f CODEX BANGBOOS", .codexBangboos, Self.first(data.sections(.codexBangboos, DeckLabData.Options(
                sort: "rank", group: "", agentTokens: [], codexTokens: [], starredFirst: true, equippedOnly: false,
                text: "")).first)),
            ("01.3g CODEX AGENTS", .codexAgents, Self.first(data.sections(.codexAgents, DeckLabData.Options(
                sort: "name", group: "", agentTokens: [], codexTokens: [], starredFirst: true, equippedOnly: false,
                text: "")).first)),
        ]
        let lists = candidates.compactMap { title, kind, section in section.map { (title, kind, $0) } }
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                ForEach(lists, id: \.0) { title, kind, section in list(title, kind, section) }
                list("01.3h SELECT MODE · 2 SELECTED", .agents,
                     DeckSection(id: "h", title: "Starred", count: "2 of \(starred.count)", icon: .star, cards: starred),
                     picked: [starred.first?.id, starred.last?.id])
            }
            .padding(.vertical, 12)
        }
        .scrollIndicators(.hidden)
    }

    private static func first(_ section: DeckSection?) -> DeckSection? {
        section.map { DeckSection(id: $0.id, title: $0.title, count: $0.count, icon: $0.icon, cards: Array($0.cards.prefix(4))) }
    }

    private static func pair(_ sections: [DeckSection]) -> DeckSection? {
        first(sections.first)
    }

    private func list(_ title: String, _ kind: DeckKind, _ section: DeckSection, picked: [String?] = []) -> some View {
        let picked = Set(picked.compactMap { $0 })
        return VStack(alignment: .leading, spacing: 12) {
            Text(title).publicText(DeckLabStyle.slot).padding(.horizontal, 16)
            VStack(spacing: 0) {
                DeckHeader(section: section, lanes: kind.lanes, showsLanes: true)
                ForEach(section.cards) { card in
                    DeckRow(card: card, kind: kind, isSelected: picked.contains(card.id))
                        .opacity(!picked.isEmpty && !picked.contains(card.id) ? DeckStyle.dim : 1)
                }
            }
        }
    }
}

extension DeckCard {
    func withArt(_ art: DeckArt) -> DeckCard {
        DeckCard(id: id, name: name, art: art, mark: mark, edge: edge, rarity: rarity, tile: tile, row: row,
                 isComing: isComing, accessibilityLabel: accessibilityLabel)
    }
}
#endif
