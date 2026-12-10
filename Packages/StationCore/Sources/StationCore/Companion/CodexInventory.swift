import Foundation

public struct CodexInventory: Sendable {
    public let wEngineIDs: Set<Int>
    public let driveDiscIDs: Set<Int>
    public let bangbooIDs: Set<Int>

    public init(roster: AgentRoster, bangboos: [HoYoLABBangboo]) {
        let builds = Array(roster.preferredBuilds)
        wEngineIDs = Set(builds.compactMap(\.engine?.id))
        driveDiscIDs = Set(builds.flatMap { $0.discs.map(\.setID) })
        bangbooIDs = Set(bangboos.map(\.id))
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
