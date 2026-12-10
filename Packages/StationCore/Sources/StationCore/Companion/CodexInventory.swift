import Foundation

public struct CodexInventory: Sendable {
    public struct WEngineWearer: Hashable, Sendable {
        public let agentID: AgentID
        public let refinement: Int
        public let level: Int
    }

    public struct DiscSetWearer: Hashable, Sendable {
        public let agentID: AgentID
        public let pieceCount: Int
    }

    public let wEngineIDs: Set<Int>
    public let driveDiscIDs: Set<Int>
    public let bangbooIDs: Set<Int>

    public init(roster: AgentRoster, bangboos: [HoYoLABBangboo]) {
        let builds = Array(roster.preferredBuilds)
        wEngineIDs = Set(builds.compactMap(\.engine?.id))
        driveDiscIDs = Set(builds.flatMap { $0.discs.map(\.setID) })
        bangbooIDs = Set(bangboos.map(\.id))
    }

    public static func wEngineWearers(for engineID: Int, in roster: AgentRoster) -> [WEngineWearer] {
        wEngineWearers(for: engineID, builds: roster.preferredBuilds).sorted { $0.agentID < $1.agentID }
    }

    static func wEngineWearers(for engineID: Int, builds: some Sequence<AgentBuild>) -> [WEngineWearer] {
        builds.compactMap { build -> WEngineWearer? in
            guard let engine = build.engine, engine.id == engineID else { return nil }
            let refinement = min(WEngineRefinement.r5.rawValue, max(WEngineRefinement.r1.rawValue, engine.refinement))
            return WEngineWearer(agentID: build.agentID, refinement: refinement, level: engine.level)
        }
    }

    public static func discSetWearers(for setID: Int, in roster: AgentRoster) -> [DiscSetWearer] {
        discSetWearers(for: setID, in: roster, minimumPieces: 2).sorted {
            ($0.pieceCount >= 4 ? 0 : 1, $0.agentID) < ($1.pieceCount >= 4 ? 0 : 1, $1.agentID)
        }
    }

    static func discSetWearers(for setID: Int, in roster: AgentRoster, minimumPieces: Int) -> [DiscSetWearer] {
        discSetWearers(for: setID, builds: roster.preferredBuilds, minimumPieces: minimumPieces)
    }

    static func discSetWearers(for setID: Int, builds: some Sequence<AgentBuild>, minimumPieces: Int) -> [DiscSetWearer] {
        builds.compactMap { build in
            let count = build.discs.count { $0.setID == setID }
            guard count >= max(1, minimumPieces) else { return nil }
            return DiscSetWearer(agentID: build.agentID, pieceCount: count)
        }
    }
}

extension CatalogBangboo {
    public func ownedPartners(in roster: AgentRoster, catalog: PublicCatalog) -> (faction: Int?, attribute: Int?) {
        let agents = roster.ownedIDs.compactMap(catalog.agent)
        return (faction.map { faction in agents.count { $0.faction == faction } },
                attribute.map { attribute in agents.count { $0.attribute == attribute } })
    }
}

extension PublicCatalog {
    public func fourPieceWearers(in domain: DiscSet.CleanupDomain, roster: AgentRoster) -> Int {
        let sets = Set(discSets(in: domain).map(\.id))
        return roster.preferredBuilds.count { build in
            let pieces = Dictionary(grouping: build.discs, by: \.setID)
            return sets.contains { (pieces[$0]?.count ?? 0) >= 4 }
        }
    }
}
