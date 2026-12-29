import Foundation
import StationCore
import SwiftUI

enum AgentsDeckChoice: Codable, Hashable {
    case bestRated, recentUpgrade, specific(Int)
}

struct AgentsDeckChoices: Codable, Equatable {
    var agents: AgentsDeckChoice = .bestRated
    var bangboos: AgentsDeckChoice = .bestRated

    subscript(list: AgentsList) -> AgentsDeckChoice {
        get { list == .agents ? agents : bangboos }
        set {
            switch list {
            case .agents: agents = newValue
            case .bangboos: bangboos = newValue
            }
        }
    }

    func agent(in board: AgentsBoard, inputs: PublicInputs) -> AgentsBoard.Agent? {
        switch agents {
        case .specific(let id):
            if let agent = board.agent(AgentID(id)) { return agent }
        case .recentUpgrade:
            if let uid = inputs.uid {
                let upgrades = board.agents.compactMap { agent -> Upgrade? in
                    guard agent.report != nil else { return nil }
                    let history = inputs.archive.builds.snapshots(of: agent.id, for: uid)
                    var graded = history.reversed().lazy.filter { $0.numbers != nil }.makeIterator()
                    guard let latest = graded.next(), let score = latest.numbers?.score,
                          let previous = graded.next()?.numbers?.score else { return nil }
                    return Upgrade(agent: agent.id, gain: score - previous, date: latest.takenAt)
                }
                if let id = Self.recentUpgrade(upgrades) { return board.agent(id) }
            }
        case .bestRated: break
        }
        return board.agents.max {
            ($0.report?.score ?? -1, $0.level, $1.name) < ($1.report?.score ?? -1, $1.level, $0.name)
        }
    }

    struct Upgrade {
        let agent: AgentID
        let gain: Double
        let date: Date
    }

    static func recentUpgrade(_ changes: [Upgrade]) -> AgentID? {
        changes.filter { $0.gain > 0 }.max {
            ($0.gain, $0.date, $1.agent) < ($1.gain, $1.date, $0.agent)
        }?.agent
    }
}

/// Both screens stay mounted so the outgoing picture can close while the next one powers on.
struct AgentsDeckFaces {
    let screens: [AgentsOnDeck]
    let agentTab: AgentsDeckTab
    let bangbooTab: AgentsDeckTab?

    init(_ board: AgentsBoard, inputs: PublicInputs, choices: AgentsDeckChoices = .init()) {
        let agent = choices.agent(in: board, inputs: inputs)
        let agents = (agent.map { [$0] } ?? []) + board.agents.filter { $0.id != agent?.id }
        var bangboos = AgentsOnDeck.bangboos(board)
        if case .specific(let id) = choices.bangboos, let index = bangboos.firstIndex(where: { $0.id == id }) {
            let selected = bangboos.remove(at: index)
            bangboos.insert(selected, at: 0)
        }
        screens = [
            agent.map { AgentsOnDeck(agent: $0, inputs: inputs) },
            bangboos.first.map { AgentsOnDeck(bangboo: $0, agents: agents, inputs: inputs) }
        ].compactMap { $0 }
        agentTab = AgentsDeckTab(agentsIn: board, order: agents)
        if board.source == .showcase, agent != nil {
            bangbooTab = AgentsDeckTab(lockedWhileReading: false, showcase: true)
        } else {
            bangbooTab = bangboos.isEmpty ? nil : AgentsDeckTab(bangboosIn: board, inputs: inputs, order: bangboos)
        }
    }

    subscript(list: AgentsList) -> AgentsOnDeck? {
        screens.first { $0.isBangboo == (list == .bangboos) }
    }

    func tab(under list: AgentsList) -> AgentsDeckTab? {
        list == .agents ? bangbooTab : agentTab
    }

    struct MemoInput: Equatable {
        let board: AgentsBoard
        let uid: GameUID?
        let builds: BuildSnapshotHistory
        let catalog: PublicCatalog
        let remoteArt: Bool
        let region: ServerRegion
        let choices: AgentsDeckChoices
    }

    @MainActor final class Memo {
        private var live = StationLiveMemo<MemoInput, AgentsDeckFaces>()

        func value(for board: AgentsBoard, inputs: PublicInputs, choices: AgentsDeckChoices) -> AgentsDeckFaces {
            let input = MemoInput(board: board, uid: inputs.uid, builds: inputs.archive.builds,
                                  catalog: inputs.catalog, remoteArt: inputs.remoteArt,
                                  region: inputs.region, choices: choices)
            return live.value(for: input) {
                AgentsDeckFaces(board, inputs: inputs, choices: choices)
            }
        }
    }
}

struct DeckHighlights: DynamicProperty {
    @AppStorage("agents.onDeck") private var savedChoices = Data()
    @Environment(PublicStation.self) private var station

    private static var decodedCache: (data: Data, decoded: [GameUID: AgentsDeckChoices])?

    static func decodedPreferences(from data: Data) -> [GameUID: AgentsDeckChoices] {
        guard !data.isEmpty else { return [:] }
        if let cached = decodedCache, cached.data == data {
            return cached.decoded
        }
        let decoded = (try? JSONDecoder().decode([GameUID: AgentsDeckChoices].self, from: data)) ?? [:]
        decodedCache = (data, decoded)
        return decoded
    }

    private var preferences: [GameUID: AgentsDeckChoices] {
        Self.decodedPreferences(from: savedChoices)
    }

    func deckChoices(for uid: GameUID?) -> AgentsDeckChoices {
        uid.flatMap { preferences[$0] } ?? AgentsDeckChoices()
    }

    func selection(for list: AgentsList, uid: GameUID?, choices: AgentsDeckChoices) -> Binding<AgentsDeckChoice> {
        Binding(get: { choices[list] }, set: { choice in
            guard let uid, station.inputs.uid == uid else { return }
            var stored = preferences
            stored[uid, default: AgentsDeckChoices()][list] = choice
            if let data = try? JSONEncoder().encode(stored) {
                Self.decodedCache = (data, stored)
                savedChoices = data
            }
        })
    }
}

struct HighlightAgentButton: View {
    let id: AgentID
    private var highlights = DeckHighlights()
    @Environment(PublicStation.self) private var station

    var body: some View {
        let uid = station.inputs.uid
        let choices = highlights.deckChoices(for: uid)
        let highlighted = choices.agents == .specific(id.rawValue)
        if uid != nil {
            Button(highlighted ? "Highlighted" : "Highlight", systemImage: highlighted ? "checkmark" : "tv") {
                highlights.selection(for: .agents, uid: uid, choices: choices).wrappedValue = .specific(id.rawValue)
            }
            .disabled(highlighted)
        }
    }
}
