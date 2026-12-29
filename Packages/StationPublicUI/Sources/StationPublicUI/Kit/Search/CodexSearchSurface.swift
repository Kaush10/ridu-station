import StationCore
import SwiftUI

final class CodexSearchSurface: StationSearchSurface {
    let engine: CodexSearchEngine
    let remoteArt: Bool
    // The deck, suggestions and recovery card share the current query for this board snapshot.
    private(set) var results = StationLiveMemo<CodexSearchQuery, SearchResults<CodexSearchItem, CodexSearchToken>>()

    init(engine: CodexSearchEngine, remoteArt: Bool = true) {
        self.engine = engine
        self.remoteArt = remoteArt
    }

    var prompt: String { "Search the Codex" }
    var owner: String { "the" }

    func nouns(_ query: CodexSearchQuery) -> SearchNouns {
        switch query.category {
        case .bosses: SearchNouns(singular: "boss", plural: "bosses")
        case .wEngines: SearchNouns(singular: "W-Engine", plural: "W-Engines")
        case .driveDiscs: SearchNouns(singular: "Drive Disc", plural: "Drive Discs")
        case .bangboos: SearchNouns(singular: "Bangboo", plural: "Bangboos")
        case .agents: SearchNouns(singular: "agent", plural: "agents")
        }
    }

    func clash(_ results: SearchResults<CodexSearchItem, CodexSearchToken>, query: CodexSearchQuery)
        -> (title: String, detail: String)? {
        results.clash(for: query)
    }

    func search(_ query: CodexSearchQuery) -> SearchResults<CodexSearchItem, CodexSearchToken> {
        results.value(for: query) { engine.search(query) }
    }

    func row(_ item: CodexSearchItem, focus: CodexSearchToken?) -> SearchRowFacts {
        switch item {
        case let .boss(boss):
            var row = SearchRowFacts(id: "boss-\(boss.name)", name: boss.name,
                                     avatar: .tile(remoteArt ? boss.portraitURL : nil, fit: false,
                                                   monogram: Self.monogram(boss.name)),
                                     icons: [],
                                     detail: boss.stageSubtitle ?? (boss.weaknesses.isEmpty ? "No intel yet"
                                         : "Weak · " + boss.weaknesses.map(\.rawValue).joined(separator: ", ")))
            row.sharesID = boss.name.contains("???")
            row.figure = Self.resistance(of: boss, to: focus)
            return row
        case let .wEngine(engine):
            return SearchRowFacts(id: "engine-\(engine.id)", name: engine.name,
                                  avatar: .tile(remoteArt ? engine.icon : nil, fit: true, monogram: Self.monogram(engine.name)),
                                  icons: [CodexArtwork.icon(for: engine.specialty)].compactMap(\.self),
                                  detail: "\(SearchRowFacts.rankTitle(engine.rarity)) · \(engine.specialty.rawValue)")
        case let .driveDisc(disc):
            return SearchRowFacts(id: "disc-\(disc.id)", name: disc.name,
                                  avatar: .tile(remoteArt ? CodexArtwork.discFace(for: disc) : nil, fit: true,
                                                monogram: Self.monogram(disc.name)),
                                  icons: [], detail: disc.routineCleanup.rawValue)
        case let .bangboo(bangboo):
            return SearchRowFacts(id: "bangboo-\(bangboo.id.map(String.init) ?? bangboo.name)", name: bangboo.name,
                                  avatar: .portrait(remoteArt ? CodexArtwork.bangbooPortrait(bangboo) ?? bangboo.portrait : nil,
                                                    tint: bangboo.attribute),
                                  icons: [bangboo.attribute.flatMap { CodexArtwork.icon(for: $0) },
                                          bangboo.faction.flatMap(CodexArtwork.icon(forFaction:))].compactMap(\.self),
                                  detail: [bangboo.attribute?.rawValue, bangboo.faction].compactMap(\.self)
                                      .joined(separator: " · "))
        case let .agent(agent):
            return .agent(agent, remoteArt: remoteArt)
        }
    }

    func title(of token: CodexSearchToken) -> String {
        if case let .rank(rank) = token { return SearchRowFacts.rankTitle(rank) }
        return token.label
    }

    func chipTitle(of token: CodexSearchToken) -> String { Self.shortTitle(token) }

    static func shortTitle(_ token: CodexSearchToken) -> String {
        switch token {
        case let .weakness(attribute), let .resists(attribute): attribute.rawValue
        case let .rank(rank): SearchRowFacts.rankTitle(rank)
        default: token.label
        }
    }

    func facet(of token: CodexSearchToken) -> String {
        switch token {
        case .weakness: "Weakness"
        case .resists: "Resistance"
        case .rank: "Rank"
        case .specialty: "Specialty"
        case .domain: "Domain"
        case .attribute: "Attribute"
        case .faction: "Faction"
        }
    }

    func icon(of token: CodexSearchToken) -> SearchTokenIcon {
        switch token {
        case let .weakness(attribute), let .resists(attribute), let .attribute(attribute):
            .art(CodexArtwork.icon(for: attribute))
        case let .specialty(specialty): .art(CodexArtwork.icon(for: specialty))
        case let .faction(faction): .art(CodexArtwork.icon(forFaction: faction))
        case let .rank(rank): remoteArt ? .art(CodexDrawerArt.rankCoin(rank)) : .rank(rank)
        case .domain: .none
        }
    }

    func trait(of token: CodexSearchToken) -> String {
        switch token {
        case let .weakness(attribute): "weak to \(attribute.rawValue)"
        case let .resists(attribute): "resistant to \(attribute.rawValue)"
        case let .domain(domain): "from \(domain)"
        case let .faction(faction): "from \(faction)"
        default: title(of: token)
        }
    }

    func heading(_ tokens: [CodexSearchToken], in query: CodexSearchQuery) -> String {
        let plural = nouns(query).plural
        let title = plural.prefix(1).uppercased() + plural.dropFirst()
        if tokens.isEmpty { return title }
        if tokens.count == 1, case let .weakness(attribute) = tokens[0] { return "\(title) weak to \(attribute.rawValue)" }
        if tokens.count == 1, case let .resists(attribute) = tokens[0] { return "\(title) resisting \(attribute.rawValue)" }
        return tokens.map(self.title(of:)).joined(separator: " · ") + " " + plural
    }

    static func monogram(_ name: String) -> String {
        if name.contains("???") { return "???" }
        return String(name.split(separator: " ").prefix(2).compactMap(\.first)).uppercased()
    }

    private static func resistance(of boss: CodexSearchBoss, to focus: CodexSearchToken?) -> SearchFigure? {
        let attribute: Attribute? = switch focus {
        case let .weakness(attribute), let .resists(attribute): attribute
        default: nil
        }
        guard let attribute, let value = boss.phaseOneResistances[attribute] else { return nil }
        let whole = Int(value.rounded())
        return SearchFigure(icon: CodexArtwork.icon(for: attribute),
                            value: whole < 0 ? "\u{2212}\(-whole)" : whole > 0 ? "+\(whole)" : "0", isGood: whole < 0)
    }
}

extension CodexSearchEngine {
    init(_ inputs: PublicInputs) {
        let briefs = [inputs.companion.currentAssaultBrief].compactMap(\.self) + inputs.companion.recentAssaultBriefs
        self.init(catalog: inputs.catalog, bossStages: briefs.flatMap(\.stages),
                  bossIntel: inputs.companion.bossesByKey.values.sorted { $0.name < $1.name })
    }
}
