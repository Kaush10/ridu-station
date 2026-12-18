#if DEBUG && os(iOS)
import StationCore
import StationDesignKit
import SwiftUI

enum ArtworkSample: Identifiable {
    case agent(CodexBoard.AgentRow)
    case bangboo(CodexBoard.BangbooRow)
    case boss(CodexBoard.BossRow)

    var id: String {
        switch self {
        case .agent(let row): String(row.id.rawValue)
        case .bangboo(let row): row.id
        case .boss(let row): row.id
        }
    }

    var name: String {
        switch self {
        case .agent(let row): row.name
        case .bangboo(let row): row.name
        case .boss(let row): row.name
        }
    }

    static func samples(_ kind: ArtworkKind, in board: CodexBoard) -> [Self] {
        switch kind {
        case .agent: board.agents.filter { $0.portrait != nil }.map(Self.agent)
        case .bangboo: board.bangboos.filter { $0.art != nil }.map(Self.bangboo)
        case .boss: board.bosses.filter { $0.art != nil }.map(Self.boss)
        }
    }
}

/// Construct the same screen and card views for owned and unowned subjects alike.
struct ArtworkStage: View {
    let sample: ArtworkSample
    let surface: ArtworkSurface
    @Environment(PublicStation.self) private var station

    var body: some View {
        switch sample {
        case .agent(let row):
            let agent = station.agentsBoard.agent(row.id) ?? AgentsBoard.Agent(
                id: row.id, name: row.name, fullName: row.referenceName, rarity: row.rarity, attribute: row.attribute,
                subAttribute: row.subAttribute, specialty: row.specialty, level: 0, mindscape: 0, art: row.portrait,
                face: row.face, build: nil, grade: nil, isStarred: false, changedAt: nil, preferredFourPiece: [])
            switch surface {
            case .drawer:
                BuildAgentFace(agent: agent, faction: row.faction, height: 216)
                    .background(PublicColor.crtInk)
                    .clipShape(.rect(cornerRadius: 12))
                    .crtGlass(radius: 12, depth: .hero)
            case .tv:
                tv(AgentsOnDeck(agent: agent, inputs: station.inputs))
            case .gallery, .list:
                card(DeckCard(agent: agent))
            }
        case .bangboo(let row):
            let bangboo = AgentsBoard.Bangboo(id: row.catalogID ?? 0, name: row.name, rarity: row.rarity,
                                              level: row.ownedLevel ?? 0, rank: row.ownedRank ?? 1, art: row.art)
            switch surface {
            case .drawer:
                BangbooScreen(id: row.id, name: row.name, portrait: row.art, rarity: row.rarity,
                              faction: row.faction, attribute: row.attribute)
            case .tv:
                tv(AgentsOnDeck(bangboo: bangboo, agents: [], inputs: station.inputs))
            case .gallery, .list:
                card(DeckCard(bangboo: bangboo, catalog: station.inputs.catalog.rosterBangboo(id: bangboo.id, name: row.name)))
            }
        case .boss(let row):
            if surface == .drawer {
                BossDossierScreen(board: BossDossierBoard(station.inputs, bossName: row.name), height: 248)
            } else {
                card(DeckCard(boss: row))
            }
        }
    }

    private func tv(_ deck: AgentsOnDeck) -> some View {
        AgentsOnDeckScreen(deck: deck, on: true)
            .overlay(alignment: .topTrailing) {
                Image(systemName: "ellipsis")
                    .fixedPublicFont(.symbol(15, .semibold))
                    .frame(width: 34, height: 34)
                    .glassEffect(.station, in: .circle)
                    .padding(9)
            }
            .clipShape(.rect(cornerRadius: 10))
    }

    @ViewBuilder private func card(_ card: DeckCard) -> some View {
        if surface == .list {
            DeckArtView(card: card, base: DeckRow.base(card))
        } else {
            DeckTile(card: card)
        }
    }
}
#endif
