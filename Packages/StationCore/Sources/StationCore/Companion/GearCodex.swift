import Foundation

public enum GearCodexCategory: String, CaseIterable, Sendable {
    case wEngines = "W-Engines"
    case driveDiscs = "Drive_Discs"

    var infobox: String {
        switch self {
        case .wEngines: "W-Engine Infobox"
        case .driveDiscs: "Drive Disc Infobox"
        }
    }
}

public enum WEngineRefinement: Int, CaseIterable, Codable, Sendable {
    case r1 = 1, r2, r3, r4, r5
}

public struct WEngineCodexEntry: Identifiable, Hashable, Codable, Sendable {
    public struct SecondaryStat: Hashable, Codable, Sendable {
        public let name: String
        public let values: ClosedRange<Double>
        public let isPercent: Bool
    }

    public struct Passive: Hashable, Codable, Sendable {
        public let mechanic: StructuredMechanic
        /// The Wiki's supplied values keyed by placeholder number.
        public let values: [Int: String]
    }

    public let id: Int
    public let name: String
    public let rarity: Rarity?
    public let specialty: Specialty?
    public let iconURL: URL?
    public let baseATK: ClosedRange<Int>?
    public let secondaryStat: SecondaryStat?
    public let passiveName: String?
    public let passives: [WEngineRefinement: Passive]
    public let savedAt: Date?

    public func equippedBy(in roster: AgentRoster) -> [AgentID] {
        roster.builtAgents.filter { roster.build(of: $0)?.value.engine?.id == id }
    }
}

public struct DriveDiscCodexEntry: Identifiable, Hashable, Codable, Sendable {
    public let id: Int
    public let name: String
    public let twoPiece: StructuredMechanic
    public let twoPieceStat: StatAmount?
    public let fourPiece: StructuredMechanic
    public let iconURL: URL?
    public let domain: DiscSet.CleanupDomain?
    public let savedAt: Date?

    /// An agent appears once even when they wear several discs from the set.
    public func equippedBy(in roster: AgentRoster) -> [AgentID] {
        roster.builtAgents.filter { agent in
            roster.build(of: agent)?.value.discs.contains { $0.setID == id } == true
        }
    }
}
