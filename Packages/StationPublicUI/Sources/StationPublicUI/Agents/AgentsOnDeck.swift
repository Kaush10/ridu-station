import Foundation
import StationCore

struct AgentsOnDeck: Hashable, Sendable {
    enum Subject: Hashable, Sendable {
        case agent(AgentID)
        case bangboo(Int)
    }

    struct Tag: Hashable, Sendable {
        let icon: URL?
        let text: String
    }

    struct Avatar: Hashable, Sendable {
        let art: URL?
        let face: AgentArtFace?
    }

    struct Grade: Hashable, Sendable {
        enum Tone: Hashable, Sendable {
            case up, down, source
        }

        let tier: String
        let lead: String?
        let tone: Tone
        let note: String?
    }

    struct Engine: Hashable, Sendable {
        let isSignature: Bool
        let icon: URL?
        let refinement: String?

        var label: String { isSignature ? "SIG" : "ENGINE" }
        var value: String { refinement ?? "—" }
    }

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
    let art: URL?
    let face: AgentArtFace?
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
    init(agent: AgentsBoard.Agent, inputs: PublicInputs) {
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
                  kicker: ((known?.faction).map(BangbooBoard.shortFaction) ?? agent.rarity.map { "\($0.rawValue)-rank agent" } ?? "Agent").uppercased(),
                  name: agent.name, tags: tags, art: agent.art, face: agent.face,
                  attribute: agent.attribute, subAttribute: agent.subAttribute, level: Self.level(agent.level),
                  cells: .agent(grade: Self.grade(agent, inputs: inputs), mind: "M\(agent.mindscape)", engine: engine))
    }

    init(bangboo: AgentsBoard.Bangboo, agents: [AgentsBoard.Agent], inputs: PublicInputs) {
        let known = inputs.catalog.bangboos.first { $0.id == bangboo.id }
        let attribute = known?.attribute
        let partners = attribute.map { attribute in agents.filter { $0.attribute == attribute } }
        self.init(subject: .bangboo(bangboo.id),
                  kicker: "\(bangboo.rarity.map { "\($0.rawValue)-rank " } ?? "")Bangboo".uppercased(),
                  name: bangboo.name,
                  tags: (attribute.map { [Tag(icon: CodexArtwork.icon(for: $0), text: $0.rawValue)] } ?? [])
                      + [Tag(icon: nil, text: "Bangboo")],
                  art: Self.art(bangboo, known, inputs), face: nil,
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

    private static func level(_ level: Int) -> String { level > 0 ? "\(level)" : "–" }

    private static func grade(_ agent: AgentsBoard.Agent, inputs: PublicInputs) -> Grade {
        let tier = agent.tier?.rawValue ?? "—"
        if inputs.roster?.agents != nil, let since = BuildBoard.sinceBaseline(of: agent.id, in: inputs), since.delta.magnitude >= 0.05 {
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

struct AgentsDeckTab: Hashable, Sendable {
    let linksAccount: Bool
    let title: String
    let line: String
    /// The other list's On Deck subject, the one a swap brings up.
    let featured: String?
    let avatars: [AgentsOnDeck.Avatar]

    init(lockedWhileReading reading: Bool, showcase: Bool = false) {
        linksAccount = !reading
        title = showcase ? "BANGBOOS + FULL ROSTER" : "BANGBOOS"
        line = reading ? "READING" : (showcase ? "LINK HOYOLAB" : "LINK HOYOLAB TO READ")
        featured = nil
        avatars = []
    }

    init(bangboosIn board: AgentsBoard, inputs: PublicInputs, order: [AgentsBoard.Bangboo]) {
        linksAccount = false
        title = "BANGBOOS"
        line = "\(board.bangboos.count) · \(board.bangboosAtSixty) AT 60"
        featured = order.first?.name.uppercased()
        avatars = order.prefix(3).map { bangboo in
            let known = inputs.catalog.bangboos.first { $0.id == bangboo.id }
            return AgentsOnDeck.Avatar(art: AgentsOnDeck.art(bangboo, known, inputs), face: nil)
        }
    }

    init(agentsIn board: AgentsBoard, order: [AgentsBoard.Agent]) {
        linksAccount = false
        title = "AGENTS"
        line = "\(board.count) · \(board.atSixty) AT 60"
        featured = order.first?.name.uppercased()
        avatars = order.prefix(3).map(AgentsOnDeck.avatar)
    }
}
