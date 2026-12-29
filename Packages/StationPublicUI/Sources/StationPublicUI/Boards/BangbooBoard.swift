import Foundation
import StationCore

public struct BangbooBoard: Hashable, Sendable {
    public struct Partners: Hashable, Sendable {
        public enum Basis: Hashable, Sendable {
            case faction(String)
            case attribute(Attribute)
        }

        public let basis: Basis
        /// Owned agents who share the basis, best graded first.
        public let agents: [AgentsBoard.Agent]

        public var label: String {
            switch basis {
            case .faction(let faction): BangbooBoard.shortFaction(faction)
            case .attribute(let attribute): attribute.rawValue
            }
        }

        public var owned: String { "\(agents.count) \(label) agent\(agents.count == 1 ? "" : "s") owned" }

        public var names: String {
            let shown = agents.prefix(3).map(\.name).joined(separator: ", ")
            return agents.count > 3 ? "\(shown) +\(agents.count - 3)" : shown
        }
    }

    public let bangboo: AgentsBoard.Bangboo
    /// Owned Bangboos in the Bangboos page's order, for the hero's pager.
    public let order: [Int]
    public let attribute: Attribute?
    public let faction: String?
    public let rarity: Rarity?
    /// HoYoWiki art only: a Fandom URL never reaches this drawer.
    public let portrait: URL?
    let artID: String
    public let factionPartners: Partners?
    public let attributePartners: Partners?

    public init?(_ inputs: PublicInputs, bangboo id: Int, order: [Int] = [], profiles: AgentBuildProfiles? = nil) {
        self.init(inputs, roster: AgentsBoard(inputs, profiles: profiles), bangboo: id, order: order)
    }

    init?(_ inputs: PublicInputs, roster: AgentsBoard, bangboo id: Int, order: [Int] = []) {
        guard let bangboo = roster.bangboos.first(where: { $0.id == id }) else { return nil }
        let known = inputs.catalog.rosterBangboo(id: id, name: bangboo.name)
        self.bangboo = bangboo
        artID = known?.id.map(String.init) ?? CodexKey.normalize(bangboo.name)
        let everyone = AgentsOnDeck.bangboos(roster).map(\.id)
        let listed = order.filter(everyone.contains)
        self.order = listed.contains(id) ? listed : everyone
        attribute = known?.attribute
        faction = known?.faction
        rarity = bangboo.rarity ?? known?.rarity
        portrait = inputs.remoteArt ? known.flatMap(CodexArtwork.bangbooPortrait).flatMap(Self.hoyoWiki) : nil
        let ranked = roster.agents.sorted {
            ($0.report?.score ?? -1, $0.level, $0.id.rawValue) > ($1.report?.score ?? -1, $1.level, $1.id.rawValue)
        }
        factionPartners = known?.faction.map { faction in
            Partners(basis: .faction(faction),
                     agents: ranked.filter { inputs.catalog.agent($0.id)?.faction == faction })
        }
        attributePartners = known?.attribute.map { attribute in
            Partners(basis: .attribute(attribute), agents: ranked.filter { $0.attribute == attribute })
        }
    }

    public var position: Int { (order.firstIndex(of: bangboo.id) ?? 0) + 1 }

    public var pager: String { String(format: "%02d / %02d", position, order.count) }

    public func neighbour(_ step: Int) -> Int? {
        guard let index = order.firstIndex(of: bangboo.id), order.indices.contains(index + step) else { return nil }
        return order[index + step]
    }

    /// The half's one partner row: the faction when there is one, else the attribute.
    public var leadPartners: Partners? { factionPartners ?? attributePartners }

    static func hoyoWiki(_ url: URL) -> URL? {
        guard url.scheme == "https", let host = url.host(), host.hasSuffix(".hoyoverse.com") else { return nil }
        return url
    }

    static func shortFaction(_ faction: String) -> String {
        switch faction {
        case "Victoria Housekeeping Co.": "Victoria"
        case "Belobog Heavy Industries": "Belobog"
        case "Hollow Special Operations Section 6": "Section 6"
        case "Criminal Investigation Special Response Team": "CISRT"
        case "Defense Force - Silver Squad": "Silver Squad"
        default: faction
        }
    }
}

/// One wiki skill as the Full drawer draws it: scaling lines, and the R1–R5 key for a rank-scaled ability.
nonisolated struct BangbooSkillBoard: Hashable, Sendable {
    struct Scale: Hashable, Sendable {
        let label: String
        let low: String
        let high: String
        var scales: Bool { low != high }
    }

    let kind: String
    let skill: BangbooSkill
    let scales: [Scale]
    let levels: ClosedRange<Int>?
    /// Rank → the ability's percentage, when the wiki keys its values by rank R1–R5.
    let ranks: [Int: String]

    init(kind: String, skill: BangbooSkill) {
        self.kind = kind
        self.skill = skill
        let keys = skill.values.keys.sorted()
        let ranked = skill.requirement != nil && keys.count > 1 && keys.allSatisfy((1...5).contains)
        ranks = ranked ? skill.values.compactMapValues { Self.cells(in: $0).first { $0.value.hasSuffix("%") }?.value } : [:]
        if let low = keys.first, let high = keys.last, low < high, !ranked {
            levels = low...high
            let lows = Self.cells(in: skill.values[low] ?? "")
            let highs = Dictionary(Self.cells(in: skill.values[high] ?? "").map { ($0.label, $0.value) },
                                   uniquingKeysWith: { first, _ in first })
            scales = lows.compactMap { cell in
                highs[cell.label].map { Scale(label: Self.shortLabel(cell.label), low: cell.value, high: $0) }
            }
        } else {
            levels = nil
            scales = []
        }
    }

    /// The effect with every X% filled for `rank`, or as a range; a placeholder left unresolved reads as a dash.
    func effect(rank: Int) -> StructuredMechanic {
        let resolved = skill.effect(atRank: ranks.isEmpty ? nil : rank)
        return StructuredMechanic(paragraphs: resolved.paragraphs.map { paragraph in
            StructuredMechanic.Paragraph(spans: paragraph.spans.map { span in
                guard span.text.contains(Self.placeholder) else { return span }
                return StructuredMechanic.Span(text: span.text.replacing(Self.placeholder, with: "–"), style: span.style)
            })
        })
    }

    nonisolated(unsafe) private static let placeholder = /\b[XYZ]%/

    private static func cells(in column: String) -> [(label: String, value: String)] {
        column.split(separator: "\n").compactMap { line in
            let parts = line.split(separator: ":", maxSplits: 1)
            guard parts.count == 2 else { return nil }
            let label = String(parts[0]).trimmingCharacters(in: .whitespaces)
            let value = String(parts[1]).trimmingCharacters(in: .whitespaces)
            let numeric = Double(value.replacingOccurrences(of: ",", with: "")) != nil
            return (label, label.contains("(%)") && numeric ? value + "%" : value)
        }
    }

    private static func shortLabel(_ label: String) -> String {
        label.replacingOccurrences(of: " Multiplier", with: "").replacingOccurrences(of: " (%)", with: "")
            .replacingOccurrences(of: " Generation (+ Bangboo Level * 0.08)", with: "")
            .replacingOccurrences(of: " Generated", with: "")
    }
}
