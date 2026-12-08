import Foundation
import StationCore
import StationDesignKit

enum AgentsList: String, Hashable, CaseIterable {
    case agents, bangboos
}

enum AgentsHeadFace: String, Hashable, CaseIterable {
    case levels, grades

    var title: String { self == .levels ? "Levels" : "Build grades" }
}

enum AgentsFormat {
    static let compareLimit = 4
    static let ranks: [Rarity] = [.s, .a]

    static func picked(_ names: [String]) -> String {
        switch names.count {
        case 0: "All"
        case 1, 2: names.formatted(.list(type: .and).locale(EventsFormat.locale))
        default: "\(names.count) picked"
        }
    }

    static func rankSummary(_ picked: Set<Rarity>) -> String {
        ranks.filter { picked.isEmpty || picked.contains($0) }.map(\.rawValue)
            .formatted(.list(type: .and).locale(EventsFormat.locale))
    }

    static func headStatus(_ board: AgentsBoard, query: AgentsQuery, list: AgentsList, selected: Int?, linked: Bool,
                           reading: Bool) -> PublicHeadAgentsStatus? {
        guard selected == nil, list == .agents, query.text.isEmpty, !query.isFiltered,
              board.source != .none, !board.agents.isEmpty else { return nil }
        let hasLevels = board.agents.contains { $0.level > 0 }
        let tiers: [PublicHeadAgentsStatus.Tier] = board.agents.map { agent in
            if hasLevels {
                if agent.level >= 60 { return .high }
                if agent.level >= 50 { return .mid }
                return .low
            }
            switch agent.tier {
            case .zero, .god, .sss, .ss, .s: return .high
            case .a, .b: return .mid
            case nil: return .low
            }
        }.sorted { $0.rawValue > $1.rawValue }
        let summary = readout(board, query: query, list: list, selected: selected, linked: linked, reading: reading)
        return PublicHeadAgentsStatus(count: board.count, tiers: tiers, averageGrade: board.averageTier?.rawValue,
                                      accessibilitySummary: summary.lowercased())
    }

    static func readout(_ board: AgentsBoard, query: AgentsQuery, list: AgentsList, selected: Int?, linked: Bool,
                        reading: Bool) -> String {
        if let selected { return "\(selected) SELECTED · UP TO \(compareLimit)" }
        if list == .bangboos {
            guard !board.bangboos.isEmpty else { return "NO BANGBOOS READ" }
            return "\(board.bangboos.count) BANGBOOS · \(board.bangboosAtSixty) AT 60"
        }
        if !query.text.isEmpty || query.isFiltered {
            let shown = board.sections(query).reduce(0) { $0 + $1.agents.count }
            let filter = filterWord(query).map { " · \($0.uppercased())" } ?? ""
            return "\(shown) OF \(board.searchable)\(filter)"
        }
        switch board.source {
        case .none:
            if reading { return "READING AGENTS" }
            return linked ? "KITS ONLY · NOT READ YET" : "KITS ONLY · NO ACCOUNT"
        case .showcase:
            return "\(board.count) SHOWCASE" + (board.averageTier.map { " · AVG \($0.rawValue)" } ?? "")
        case .hoyolab:
            return "\(board.count) AGENTS" + (board.averageTier.map { " · AVG \($0.rawValue)" } ?? "")
        }
    }

    static func filterWord(_ query: AgentsQuery) -> String? {
        let words = query.attributes.map(\.rawValue) + query.specialties.map(\.rawValue)
            + query.rarities.map { "\($0.rawValue)-rank" } + (query.builtOnly ? ["built"] : [])
        return words.count == 1 ? words[0] : nil
    }

    static func sectionTitle(_ kind: AgentsBoard.SectionKind) -> String {
        switch kind {
        case .starred: "Starred"
        case .level60: "Level 60"
        case .fifties: "Level 50–59"
        case .underFifty: "Under 50"
        case .tier(let tier): tier.rawValue
        case .unbuilt: "Not graded"
        case .changed: "Recently changed"
        case .matches: "Matches"
        case .showcase: "Showcase"
        case .kits: "All agents"
        }
    }

    struct Legend: Hashable {
        let figure: Int
        let label: String
        let cell: Int
    }

    static func levelLegend(_ board: AgentsBoard) -> [Legend] {
        [Legend(figure: board.atSixty, label: "at 60", cell: 0), Legend(figure: board.fifties, label: "at 50–59", cell: 1),
         Legend(figure: board.underFifty, label: "under 50", cell: 2)]
    }

    static func gradeLegend(_ board: AgentsBoard) -> [(tier: BuildGrade.Tier?, figure: Int, label: String)] {
        let tiers = BuildGrade.Tier.allCases.reversed().map { tier in
            (tier: Optional(tier), figure: board.count(of: tier), label: tier.rawValue)
        }
        let ungraded = board.agents.filter { $0.tier == nil }
        let label = ungraded.contains(where: \.isBuilt) ? "ungraded" : "unbuilt"
        return tiers.filter { $0.figure > 0 } + (ungraded.isEmpty ? [] : [(nil, ungraded.count, label)])
    }

    static func levelCells(_ board: AgentsBoard) -> [Int] {
        board.agents.map { $0.level >= 60 ? 0 : $0.level >= 50 ? 1 : 2 }.sorted()
    }

    static func gradeCells(_ board: AgentsBoard) -> [BuildGrade.Tier?] {
        let rank = { (tier: BuildGrade.Tier?) in tier.map { BuildGrade.Tier.allCases.firstIndex(of: $0) ?? 0 } ?? -1 }
        return board.agents.map(\.tier).sorted { rank($0) > rank($1) }
    }

    static func domainDetail(_ domain: AgentsBoard.Domain?, starred: Int) -> String {
        guard let domain else { return "Which Area Patrol stage drops each set" }
        return "\(domain.name) · \(domain.suits.count) of \(starred) starred"
    }

    static func opens(_ coming: AgentsBoard.Coming, region: ServerRegion) -> String {
        "From \(EventsFormat(region: region).weekdayDay(coming.opens))"
    }

    static func kitNote(_ agent: AgentsBoard.Agent) -> String {
        agent.rarity.map { "\($0.rawValue)-rank kit" } ?? "Kit"
    }

    static func accessibility(_ agent: AgentsBoard.Agent) -> String {
        var parts = [agent.name]
        if agent.level > 0 { parts.append("level \(agent.level), mindscape \(agent.mindscape)") }
        if let tier = agent.tier { parts.append("build \(tier.rawValue)") }
        if agent.isStarred { parts.append("starred") }
        return parts.joined(separator: ", ")
    }

    static func empty(_ board: AgentsBoard, query: AgentsQuery) -> (title: String, detail: String?) {
        let filter = filterWord(query)
        let excluded = board.excluded(by: query)
        let named = query.text.isEmpty ? "" : " named “\(query.text)”"
        let title = "No \(filter.map { "\($0) " } ?? "")agent\(named)"
        guard let agent = excluded.first, let filter else { return (title, nil) }
        if let attribute = agent.attribute, !query.attributes.isEmpty {
            return (title, "\(agent.name) is \(attribute.rawValue), not \(filter).")
        }
        if let specialty = agent.specialty, !query.specialties.isEmpty {
            return (title, "\(agent.name) is \(specialty.rawValue), not \(filter).")
        }
        return (title, "\(agent.name) isn’t \(filter).")
    }

    struct BuildsErrorCopy: Equatable {
        enum Action: Equatable {
            case retry
            case signIn
            case verify
            case openHoYoLAB
        }

        let title: String
        let detail: String
        let actionTitle: String
        let action: Action
    }

    static func buildsError(_ error: HoYoLABError, singleAgent: Bool = false) -> BuildsErrorCopy {
        switch error {
        case .sessionExpired:
            BuildsErrorCopy(title: "HoYoLAB session expired",
                            detail: singleAgent ? "Sign in again to read this agent’s build."
                                                : "Sign in again to read builds for your full roster.",
                            actionTitle: "Sign in again", action: .signIn)
        case .captchaRequired:
            BuildsErrorCopy(title: "Verify in HoYoLAB",
                            detail: singleAgent ? "HoYoLAB asked for verification before reading this build."
                                                : "HoYoLAB asked for verification before reading agent builds.",
                            actionTitle: "Verify", action: .verify)
        case .chroniclePrivate:
            BuildsErrorCopy(title: "Battle Chronicle is private",
                            detail: "Open Battle Chronicle in HoYoLAB, then try again.",
                            actionTitle: "Open HoYoLAB", action: .openHoYoLAB)
        case .rateLimited:
            BuildsErrorCopy(title: "HoYoLAB is busy",
                            detail: singleAgent ? "Try reading this build again in a moment."
                                                : "Some builds weren’t read yet. Tap any agent to load it or try again shortly.",
                            actionTitle: "Try again", action: .retry)
        case .offline:
            BuildsErrorCopy(title: "Offline",
                            detail: singleAgent ? "Connect to read this build from HoYoLAB."
                                                : "Connect to read builds from HoYoLAB.",
                            actionTitle: "Try again", action: .retry)
        case .maintenance:
            BuildsErrorCopy(title: "HoYoLAB maintenance",
                            detail: "Agent builds will be readable once maintenance ends.",
                            actionTitle: "Try again", action: .retry)
        case .httpError, .decodeError, .cancelled:
            BuildsErrorCopy(title: singleAgent ? "Couldn’t read build" : "Couldn’t read all builds",
                            detail: singleAgent ? "HoYoLAB didn’t return this agent’s build. Try again in a moment."
                                                : "HoYoLAB didn’t return every agent build. Tap any agent to load it or try again.",
                            actionTitle: "Try again", action: .retry)
        }
    }
}
