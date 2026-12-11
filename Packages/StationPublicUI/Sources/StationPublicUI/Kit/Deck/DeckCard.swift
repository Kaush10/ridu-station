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
        case .b: PublicColor.muted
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
    /// Nil takes the plate from `nameLines`: one line is the roster's 15 pt name, more is the Codex's 13 pt.
    var plate: DeckPlate?

    var resolvedPlate: DeckPlate { plate ?? (nameLines == 1 ? .roster : .codex) }
    var isRoster: Bool { resolvedPlate == .roster }
}

enum DeckPlate: Hashable, Sendable {
    /// A 15 pt name on one line, plate gap 1 (02.1).
    case roster
    /// A 13 pt name on `nameLines` lines, the chip on its first line, plate gap 3 (05.1, 05.3).
    case codex
    /// One 13 pt line centred on the chip, plate gap 1 (05.9).
    case compact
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
    /// A word in place of a figure, set as a plain detail line: 05.10's "Coming".
    case word(String)
    case pips(filled: Int, of: Int)
    case grade(String?)
    case stat(String, String)
    case chip(DeckRank)
    case yours(String?)
    case res([DeckRes])
    /// Attribute icons with no figure, for a boss whose percentages aren't known (05.2 catalog rows).
    case icons([URL?])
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

    func cell(count: Int) -> DeckCell {
        switch self {
        case .grid(let columns) where columns == 2: .pair
        case .grid(let columns): DeckCell(columns: max(columns, 1))
        case .rail: DeckCell.rail(count: count)
        }
    }
}

/// One card's box in a Gallery band. A nil width shares the band's width between the columns.
nonisolated struct DeckCell: Hashable, Sendable {
    var columns: Int
    var width: CGFloat?
    var height = GlassTileMetric.height
    var object = DeckStyle.object
    var objectTop = DeckStyle.objectTop
    /// The no-art monogram's top in the card; nil centres it a little high (02.x).
    var monogramTop: CGFloat?

    static let grid = DeckCell(columns: 3)
    /// 05.5: a disc pair, two 181 × 198 tiles with the 104 pt flat face 14 from the top.
    static let pair = DeckCell(columns: 2, height: 198, object: 104, objectTop: 14)

    /// 05.1: 150 × 226 cards, the no-art monogram 54 from the top.
    static func rail(count: Int) -> DeckCell {
        DeckCell(columns: max(count, 1), width: 150, height: 226, monogramTop: 54)
    }
}

enum DeckSectionTrailing: Hashable, Sendable {
    case note(String)
    case stageBuffs(icons: [URL?])
}

/// What a page draws around its deck's cards. Agents keeps 02.x's; the Codex draws 05.x's: a 24 pt Gallery header with
/// the count after the title, 8 pt between rows, 22 pt to the next section, and a mono Ledger header.
nonisolated struct DeckChrome: Hashable, Sendable {
    let galleryHeader: CGFloat
    let countFollowsTitle: Bool
    let rowGap: CGFloat
    let sectionGap: CGFloat
    let monoLedger: Bool
    /// The Ledger list's own top pad above its first header, which the Gallery has none of: 02.2 lists from 516 and
    /// pins its first header at 522. Codex keeps 14 above both forms (lead decision 2).
    var ledgerLead: CGFloat = 0

    static let agents = DeckChrome(galleryHeader: DeckStyle.galleryHeaderHeight, countFollowsTitle: false,
                                   rowGap: DeckBand.trail, sectionGap: DeckBand.trail, monoLedger: false, ledgerLead: 6)
    static let codex = DeckChrome(galleryHeader: 24, countFollowsTitle: true, rowGap: DeckBand.gap, sectionGap: 22,
                                  monoLedger: true)

    /// 05.1's header grows to the Stage buffs button; 05.5's disc header is 22 with its 17 pt title.
    func galleryHeight(_ section: DeckSection) -> CGFloat {
        guard countFollowsTitle else { return galleryHeader }
        switch section.trailing {
        case .stageBuffs: return DeckStyle.stageBuffsHeight
        case .note: return DeckStyle.noteHeaderHeight
        case nil: return galleryHeader
        }
    }

    /// Header to first card: 12, but 05.7 and 05.9 set Bangboos and Agents 14 under theirs, and 05.5's disc pairs sit
    /// 8 under their 22 pt header.
    func cardLead(_ section: DeckSection, kind: DeckKind) -> CGFloat {
        guard countFollowsTitle else { return DeckBand.lead }
        if case .note = section.trailing { return DeckBand.gap }
        return kind == .codexBangboos || kind == .codexAgents ? 14 : DeckBand.lead
    }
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
