import Foundation
import StationCore

public struct DomainsBoard: Hashable, Sendable {
    public enum Scope: String, CaseIterable, Hashable, Sendable {
        case starred, sixty
    }

    public struct Unsuited: Hashable, Sendable {
        public let name: String
        public let sets: [DiscSet]
    }

    public let scope: Scope
    public let starred: [AgentsBoard.Agent]
    public let atSixty: [AgentsBoard.Agent]
    /// Domains that serve at least one agent in scope, best first.
    public let domains: [AgentsBoard.Domain]
    public let unsuited: [Unsuited]
    public let doubleDropEnds: Date?

    public init(_ inputs: PublicInputs, scope: Scope? = nil, profiles: AgentBuildProfiles? = nil) {
        self.init(inputs, roster: AgentsBoard(inputs, profiles: profiles), scope: scope, profiles: profiles)
    }

    init(_ inputs: PublicInputs, roster: AgentsBoard, scope: Scope? = nil, profiles: AgentBuildProfiles? = nil) {
        starred = roster.starredAgents
        atSixty = roster.agents.filter { $0.level >= 60 }
        let scope = starred.isEmpty ? .sixty : scope ?? .starred
        self.scope = scope
        domains = roster.domains(for: scope == .starred ? starred : atSixty, profiles: profiles)
        let suited = Set(domains.map(\.name))
        let allDomains = Set(inputs.catalog.discSets.map(\.routineCleanup))
        unsuited = allDomains
            .filter { !suited.contains($0.rawValue) }
            .map { domain in
                Unsuited(name: domain.rawValue,
                         sets: inputs.catalog.discSets(in: domain).sorted { $0.id < $1.id })
            }
            .sorted { $0.name < $1.name }
        doubleDropEnds = Self.doubleDropEnds(inputs)
    }

    /// When the soonest Area Patrol double-drop window closes, while one is open.
    static func doubleDropEnds(_ inputs: PublicInputs) -> Date? {
        inputs.activeDoubleDrops
            .filter { $0.kind == .doubleDrop(.areaPatrol) || $0.kind == .doubleDrop(.routineCleanup) }
            .map { $0.window.interval(on: inputs.region).end }
            .min()
    }

    public var scoped: [AgentsBoard.Agent] { scope == .starred ? starred : atSixty }
}
