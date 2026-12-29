import StationCore
import StationDesignKit
import SwiftUI

struct DeckCard: Hashable, Identifiable, Sendable {
    let id: String
    let name: String
    let art: DeckArt
    var artID: String? = nil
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
    case bangboo(URL?)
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
    case wellChip(DeckRank)
    case none

    var rank: DeckRank? {
        switch self {
        case .edge(let rank), .wellChip(let rank): rank
        case .none: nil
        }
    }
}

struct DeckTileText: Hashable, Sendable {
    let nameLines: Int
    let meta: DeckMeta
    let grade: String?
    var supportComplete: Bool?
    var detail: String?
    var plate: DeckPlate?

    var resolvedPlate: DeckPlate { plate ?? (nameLines == 1 ? .roster : .codex) }
    var isRoster: Bool { resolvedPlate == .roster }
}

enum DeckPlate: Hashable, Sendable {
    case roster
    case codex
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
    case word(String)
    case pips(filled: Int, of: Int)
    case grade(String?)
    case support(complete: Bool)
    case stat(String, String)
    case chip(DeckRank)
    case yours(String?)
    case res([DeckRes])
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
    case rail

    func cell(count: Int) -> DeckCell {
        switch self {
        case .grid(let columns) where columns == 2: .pair
        case .grid(let columns): DeckCell(columns: max(columns, 1))
        case .rail: DeckCell.rail(count: count)
        }
    }
}

nonisolated struct DeckCell: Hashable, Sendable {
    var columns: Int
    var width: CGFloat?
    var height = GlassTileMetric.height
    var object = DeckStyle.object
    var objectTop = DeckStyle.objectTop
    var monogramTop: CGFloat?

    static let grid = DeckCell(columns: 3)
    static let pair = DeckCell(columns: 2, height: 198, object: 104, objectTop: 14)

    static func rail(count: Int) -> DeckCell {
        DeckCell(columns: max(count, 1), width: 150, height: 226, monogramTop: 54)
    }
}

enum DeckSectionTrailing: Hashable, Sendable {
    case note(String)
    case stageBuffs(icons: [URL?])
}

nonisolated struct DeckChrome: Hashable, Sendable {
    let countFollowsTitle: Bool
    let rowGap: CGFloat
    let sectionGap: CGFloat
    let monoLedger: Bool

    func topSpacing(for layout: CodexListLayout) -> CGFloat {
        if self == .codex { return layout == .ledger ? PublicMetric.sectionGap : 4 }
        return layout == .ledger ? 6 : 0
    }

    static let agents = DeckChrome(countFollowsTitle: false, rowGap: DeckBand.trail, sectionGap: 12, monoLedger: false)
    static let showcase = DeckChrome(countFollowsTitle: false, rowGap: 8, sectionGap: 8, monoLedger: false)
    static let kits = DeckChrome(countFollowsTitle: false, rowGap: 18, sectionGap: 12, monoLedger: false)
    static let codex = DeckChrome(countFollowsTitle: true, rowGap: DeckBand.gap, sectionGap: 10, monoLedger: true)
}

struct DeckSection: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let count: String
    let icon: DeckSectionIcon?
    let cards: [DeckCard]
    var note: String?
    var form: DeckSectionForm {
        didSet {
            if form != oldValue {
                bands = DeckBandCards.build(sectionID: id, cards: cards, form: form)
            }
        }
    }
    var trailing: DeckSectionTrailing?
    private(set) var bands: [DeckBandCards]

    init(id: String, title: String, count: String, icon: DeckSectionIcon?, cards: [DeckCard],
         note: String? = nil, form: DeckSectionForm = .grid(columns: 3), trailing: DeckSectionTrailing? = nil) {
        self.id = id
        self.title = title
        self.count = count
        self.icon = icon
        self.cards = cards
        self.note = note
        self.form = form
        self.trailing = trailing
        self.bands = DeckBandCards.build(sectionID: id, cards: cards, form: form)
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.id == rhs.id && lhs.title == rhs.title && lhs.count == rhs.count && lhs.icon == rhs.icon
            && lhs.cards == rhs.cards && lhs.note == rhs.note && lhs.form == rhs.form && lhs.trailing == rhs.trailing
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
        hasher.combine(title)
        hasher.combine(count)
        hasher.combine(icon)
        hasher.combine(cards)
        hasher.combine(note)
        hasher.combine(form)
        hasher.combine(trailing)
    }
}

struct DeckLane: Hashable, Sendable {
    enum Edge: Hashable, Sendable { case leading, trailing }

    let label: String
    let width: CGFloat
    let edge: Edge
    /// 05.6: a lane whose only neighbour is the name column lets a long stat name keep its size and run into it.
    var spillsIntoName = false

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
            [DeckLane(label: "2-PIECE", width: 64, edge: .trailing, spillsIntoName: true)]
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
