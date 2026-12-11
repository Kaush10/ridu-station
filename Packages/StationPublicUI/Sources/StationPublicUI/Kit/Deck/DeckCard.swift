import StationCore
import StationDesignKit
import SwiftUI

struct DeckCard: Hashable, Identifiable, Sendable {
    let id: String
    let name: String
    let art: DeckArt
    let mark: URL?
    let edge: Color
    let rarity: DeckRarity
    let tile: DeckTileText
    let row: DeckRowText
    let isComing: Bool
    let accessibilityLabel: String
}

enum DeckArt: Hashable, Sendable {
    case portrait(URL?, AgentArtFace?)
    case contained(URL?)
    case cutout(URL?)
    case object(URL?)
    case discFace(URL?)
    case monogram(String, label: String)
}

enum DeckRank: String, Hashable, Sendable {
    case s = "S", a = "A", b = "B"

    init?(_ rarity: Rarity?) {
        switch rarity {
        case .s: self = .s
        case .a: self = .a
        case .b: self = .b
        default: return nil
        }
    }

    var color: Color {
        switch self {
        case .s: PublicColor.rankS
        case .a: PublicColor.rankA
        case .b: PublicColor.detail
        }
    }
}

enum DeckRarity: Hashable, Sendable {
    case edge(DeckRank)
    case chip(DeckRank)
    case wellChip(DeckRank)
    case none

    var rank: DeckRank? {
        switch self {
        case .edge(let rank), .chip(let rank), .wellChip(let rank): rank
        case .none: nil
        }
    }
}

struct DeckTileText: Hashable, Sendable {
    let nameLines: Int
    let meta: DeckMeta
    let grade: String?
    /// A third line under the meta, such as a disc set's "2pc ATK +10%".
    var detail: String?

    var isRoster: Bool { nameLines == 1 }
}

struct DeckMeta: Hashable, Sendable {
    enum Lead: Hashable, Sendable {
        case none
        case lamp
        case hollowLamp
        case icon(URL?)
    }

    let text: String
    let lead: Lead
    let isDim: Bool

    static func plain(_ text: String) -> DeckMeta { DeckMeta(text: text, lead: .none, isDim: false) }
    static func yours(_ text: String) -> DeckMeta { DeckMeta(text: text, lead: .lamp, isDim: false) }
    static func catalog(_ text: String, icon: URL? = nil) -> DeckMeta {
        DeckMeta(text: text, lead: icon.map { .icon($0) } ?? .none, isDim: true)
    }
}

struct DeckRowText: Hashable, Sendable {
    let sub: DeckSubLine
    let lanes: [DeckLaneValue]
}

enum DeckSubLine: Hashable, Sendable {
    case none
    case icons([URL?], String)
    case lamp(String)
    case hollowLamp(String)
    case plain(String)
}

enum DeckLaneValue: Hashable, Sendable {
    case figure(String)
    case unit(String)
    case pips(filled: Int, of: Int)
    case grade(String?)
    case stat(String, String)
    case chip(DeckRank)
    case yours(String?)
    case res([DeckRes])
    case dash
}

struct DeckRes: Hashable, Sendable {
    let icon: URL?
    let value: String
    let isWeak: Bool
}

enum DeckSectionIcon: Hashable, Sendable {
    case star
    case icon(URL?)
    case lamp
}

enum DeckSectionForm: Hashable, Sendable {
    case grid(columns: Int)
    /// One horizontal row of wide cards, as the bosses of this cycle. The Ledger draws it as rows.
    case rail
}

enum DeckSectionTrailing: Hashable, Sendable {
    case note(String)
    case stageBuffs(icons: [URL?])
}

struct DeckSection: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let count: String
    let icon: DeckSectionIcon?
    let cards: [DeckCard]
    var note: String?
    var form = DeckSectionForm.grid(columns: 3)
    var trailing: DeckSectionTrailing?
}

struct DeckLane: Hashable, Sendable {
    enum Edge: Hashable, Sendable { case leading, trailing }

    let label: String
    let width: CGFloat
    let edge: Edge

    var alignment: Alignment { edge == .leading ? .leading : .trailing }
}

enum DeckKind: String, CaseIterable, Hashable, Sendable {
    case agents, bangboos, wEngines, bosses, driveDiscs, codexBangboos, codexAgents

    var lanes: [DeckLane] {
        switch self {
        case .agents:
            [DeckLane(label: "LV", width: 24, edge: .trailing), DeckLane(label: "MIND", width: 26, edge: .leading),
             DeckLane(label: "DISCS", width: 40, edge: .leading), DeckLane(label: "GRADE", width: 48, edge: .trailing)]
        case .bangboos:
            [DeckLane(label: "LV", width: 24, edge: .trailing), DeckLane(label: "RANK", width: 28, edge: .leading)]
        case .wEngines:
            [DeckLane(label: "BASE ATK", width: 48, edge: .trailing), DeckLane(label: "2ND STAT", width: 60, edge: .trailing),
             DeckLane(label: "RANK", width: 28, edge: .trailing)]
        case .bosses:
            [DeckLane(label: "WEAK", width: 56, edge: .leading), DeckLane(label: "RESISTS", width: 56, edge: .leading)]
        case .driveDiscs:
            [DeckLane(label: "2-PIECE", width: 64, edge: .trailing)]
        case .codexBangboos, .codexAgents:
            [DeckLane(label: "YOURS", width: 84, edge: .trailing), DeckLane(label: "RANK", width: 28, edge: .trailing)]
        }
    }

    var rowHeight: CGFloat { self == .bosses ? 64 : 56 }

    var scope: CodexListScope {
        switch self {
        case .agents: .agents
        case .bangboos: .bangboos
        case .wEngines: .codex(.wEngines)
        case .bosses: .codex(.bosses)
        case .driveDiscs: .codex(.driveDiscs)
        case .codexBangboos: .codex(.bangboos)
        case .codexAgents: .codex(.agents)
        }
    }
}
