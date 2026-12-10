import Foundation
import StationCore

/// What the On Deck slab (02.1, 02.7) and its collapsed strip (02.6) say about one agent or Bangboo.
struct AgentsOnDeck: Hashable, Sendable {
    enum Subject: Hashable, Sendable {
        case agent(AgentID)
        case bangboo(Int)
    }

    /// One chyron tag: an official icon, when there is one, and its words.
    struct Tag: Hashable, Sendable {
        let icon: URL?
        let text: String
    }

    /// A round portrait: an agent framed by its face box, or a Bangboo drawn whole.
    struct Avatar: Hashable, Sendable {
        let art: URL?
        let face: AgentArtFace?
    }

    /// The grade cell: the tier's letters, then a lead over a note. The lead is the change since the baseline
    /// snapshot ("+3.3" over "SINCE NOV 18") or, with no change to show, where the grade comes from ("Enka" over
    /// "EXACT ROLLS").
    struct Grade: Hashable, Sendable {
        enum Tone: Hashable, Sendable {
            case up, down, source
        }

        let tier: String
        let lead: String?
        let tone: Tone
        let note: String?
    }

    /// The engine cell. The agent's own signature engine reads SIG in amber; any other reads ENGINE; none, "—".
    struct Engine: Hashable, Sendable {
        let isSignature: Bool
        let icon: URL?
        let refinement: String?

        var label: String { isSignature ? "SIG" : "ENGINE" }
        var value: String { refinement ?? "—" }
    }

    /// Owned agents sharing the Bangboo's attribute.
    struct Partners: Hashable, Sendable {
        let count: Int
        let attribute: String?
        let avatars: [Avatar]

        var line: String { attribute.map { "\(count) \($0)" } ?? "—" }
    }

    enum Cells: Hashable, Sendable {
        case agent(grade: Grade, mind: String, engine: Engine)
        case bangboo(rank: Int, partners: Partners)
    }

    /// The strip's right column: a big lead, an optional signed delta beside it, and a line under them.
    struct Strip: Hashable, Sendable {
        let lead: String
        let delta: String?
        let isDown: Bool
        let line: String
    }

    let subject: Subject
    let kicker: String
    let name: String
    let tags: [Tag]
    /// "★ 1/3" for a starred agent, else "01 / 14".
    let position: String
    let art: URL?
    let face: AgentArtFace?
    /// Tints the CRT's glow.
    let attribute: Attribute?
    let subAttribute: CatalogAgent.SubAttribute?
    let level: String
    let cells: Cells

    var isBangboo: Bool { if case .bangboo = subject { true } else { false } }

    var strip: Strip {
        switch cells {
        case .agent(let grade, let mind, let engine):
            let delta = grade.tone == .source ? nil : grade.lead
            return Strip(lead: grade.tier, delta: delta, isDown: grade.tone == .down,
                         line: ([level, mind] + (engine.refinement.map { [$0] } ?? [])).joined(separator: " · "))
        case .bangboo(let rank, let partners):
            return Strip(lead: "R\(rank)", delta: nil, isDown: false, line: "\(level) · \(partners.line)")
        }
    }
}

extension AgentsOnDeck {
    /// The agent on deck: the first starred agent, else the first agent in the page's section order. Nil with no
    /// roster read: the catalog's kits are not on deck, and the cold-start card (08.1) takes the CRT.
    init?(agentsIn board: AgentsBoard, sections: [AgentsBoard.Section], inputs: PublicInputs) {
        guard board.source != .none else { return nil }
        let order = Self.flattened(sections)
        let starred = board.starredAgents
        guard let agent = starred.first ?? order.first else { return nil }
        let position = agent.isStarred && !starred.isEmpty
            ? "★ 1/\(starred.count)"
            : Self.position(1, of: order.count)
        self.init(agent: agent, position: position, inputs: inputs)
    }

    init(agent: AgentsBoard.Agent, position: String, inputs: PublicInputs) {
        let catalog = inputs.catalog
        let known = catalog.agent(agent.id)
        var tags: [Tag] = []
        if let attribute = agent.attribute {
            tags.append(Tag(icon: CodexArtwork.icon(for: attribute, subAttribute: agent.subAttribute),
                            text: agent.subAttribute?.rawValue ?? attribute.rawValue))
        }
        if let specialty = agent.specialty {
            tags.append(Tag(icon: CodexArtwork.icon(for: specialty), text: specialty.rawValue))
        }
        let equipped = agent.build?.value.engine
        let engine = Engine(
            isSignature: equipped.map { AgentsBoard.signatureEngine(of: agent.id, in: catalog) == $0.id } ?? false,
            icon: inputs.remoteArt ? equipped.flatMap { engine in catalog.wEngines.first { $0.id == engine.id }?.icon } : nil,
            refinement: equipped.map { "R\($0.refinement)" })
        self.init(subject: .agent(agent.id),
                  kicker: (known?.faction ?? agent.rarity.map { "\($0.rawValue)-rank agent" } ?? "Agent").uppercased(),
                  name: agent.name, tags: tags, position: position, art: agent.art, face: agent.face,
                  attribute: agent.attribute, subAttribute: agent.subAttribute, level: Self.level(agent.level),
                  cells: .agent(grade: Self.grade(agent, inputs: inputs), mind: "M\(agent.mindscape)", engine: engine))
    }

    /// The Bangboo on deck: the first in the Bangboo list's order, level then rank.
    init?(bangboosIn board: AgentsBoard, agentSections: [AgentsBoard.Section], inputs: PublicInputs) {
        let order = Self.bangboos(board)
        guard let bangboo = order.first else { return nil }
        let known = inputs.catalog.bangboos.first { $0.id == bangboo.id }
        let attribute = known?.attribute
        let partners = attribute.map { attribute in Self.flattened(agentSections).filter { $0.attribute == attribute } }
        self.init(subject: .bangboo(bangboo.id),
                  kicker: "\(bangboo.rarity.map { "\($0.rawValue)-rank " } ?? "")Bangboo".uppercased(),
                  name: bangboo.name,
                  tags: (attribute.map { [Tag(icon: CodexArtwork.icon(for: $0), text: $0.rawValue)] } ?? [])
                      + [Tag(icon: nil, text: "Bangboo")],
                  position: Self.position(1, of: order.count), art: Self.art(bangboo, known, inputs), face: nil,
                  attribute: attribute, subAttribute: nil, level: Self.level(bangboo.level),
                  cells: .bangboo(rank: bangboo.rank,
                                  partners: Partners(count: partners?.count ?? 0, attribute: attribute?.rawValue,
                                                     avatars: (partners ?? []).prefix(2).map(Self.avatar))))
    }

    static func flattened(_ sections: [AgentsBoard.Section]) -> [AgentsBoard.Agent] {
        var seen = Set<AgentID>()
        return sections.flatMap(\.agents).filter { seen.insert($0.id).inserted }
    }

    static func bangboos(_ board: AgentsBoard) -> [AgentsBoard.Bangboo] {
        board.bangbooSections(matching: "").flatMap(\.bangboos)
    }

    static func avatar(_ agent: AgentsBoard.Agent) -> Avatar { Avatar(art: agent.art, face: agent.face) }

    static func art(_ bangboo: AgentsBoard.Bangboo, _ known: CatalogBangboo?, _ inputs: PublicInputs) -> URL? {
        inputs.remoteArt ? known.flatMap(CodexArtwork.bangbooPortrait) ?? bangboo.art : nil
    }

    private static func position(_ index: Int, of count: Int) -> String {
        "\(String(format: "%02d", index)) / \(String(format: "%02d", count))"
    }

    private static func level(_ level: Int) -> String { level > 0 ? "\(level)" : "–" }

    private static func grade(_ agent: AgentsBoard.Agent, inputs: PublicInputs) -> Grade {
        let tier = agent.tier?.rawValue ?? "—"
        if let since = BuildBoard.sinceBaseline(of: agent.id, in: inputs), since.delta.magnitude >= 0.05 {
            return Grade(tier: tier, lead: BuildFormat.delta(since.delta), tone: since.delta > 0 ? .up : .down,
                         note: "SINCE \(EventsFormat(region: inputs.region).day(since.since).uppercased())")
        }
        let source: (lead: String, note: String)? = switch agent.grade {
        case .graded(let report)?: Self.source(BuildFormat.precision(report.precision))
        case .ungraded?: Self.source(BuildFormat.precision(.ungradedHoYoLABOnly))
        case .unbuilt(let discs, _)?: ("\(discs) of \(DiscSlot.allCases.count)", "DISCS")
        case .noProfile?, nil: nil
        }
        return Grade(tier: tier, lead: source?.lead, tone: .source, note: source?.note)
    }

    /// "Enka · exact rolls" reads "Enka" over "EXACT ROLLS".
    private static func source(_ precision: String) -> (lead: String, note: String) {
        let parts = precision.components(separatedBy: " · ")
        return (parts[0], parts.dropFirst().joined(separator: " ").uppercased())
    }
}

/// The tab tucked under the slab, naming the other list: BANGBOOS under an agent, AGENTS under a Bangboo.
struct AgentsDeckTab: Hashable, Sendable {
    let title: String
    let line: String
    /// The other list's On Deck subject, the one a swap brings up.
    let last: String?
    let avatars: [AgentsOnDeck.Avatar]

    /// Under the agents' slab: "BANGBOOS", "14 · 3 AT 60", the first three Bangboos.
    init(bangboosIn board: AgentsBoard, inputs: PublicInputs) {
        let order = AgentsOnDeck.bangboos(board)
        title = "BANGBOOS"
        line = "\(board.bangboos.count) · \(board.bangboosAtSixty) AT 60"
        last = order.first?.name.uppercased()
        avatars = order.prefix(3).map { bangboo in
            AgentsOnDeck.Avatar(art: AgentsOnDeck.art(bangboo, inputs.catalog.bangboos.first { $0.id == bangboo.id },
                                                      inputs),
                                face: nil)
        }
    }

    /// Under a Bangboo's slab: "AGENTS", "36 · 17 AT 60", the agent on deck and the next two in order.
    init(agentsIn board: AgentsBoard, sections: [AgentsBoard.Section]) {
        let order = AgentsOnDeck.flattened(sections)
        let lead = board.starredAgents.first ?? order.first
        let rest = order.filter { $0.id != lead?.id }
        title = "AGENTS"
        line = "\(board.count) · \(board.atSixty) AT 60"
        last = lead?.name.uppercased()
        avatars = ((lead.map { [$0] } ?? []) + rest).prefix(3).map(AgentsOnDeck.avatar)
    }
}
