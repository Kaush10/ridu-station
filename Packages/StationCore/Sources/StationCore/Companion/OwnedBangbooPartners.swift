import Foundation

public struct OwnedBangbooPartners: Hashable, Sendable {
    public struct Row: Hashable, Identifiable, Sendable {
        public var id: Int { bangboo.id }
        public let bangboo: HoYoLABBangboo
        public let catalogEntry: CatalogBangboo?
        public let factionCount: Int?
        public let attributeCount: Int?
    }

    public let rows: [Row]

    public init(roster: AgentRoster, catalog: PublicCatalog) {
        var seen: Set<Int> = []
        rows = (roster.bangboos?.value ?? []).compactMap { bangboo in
            guard seen.insert(bangboo.id).inserted else { return nil }
            let entry = catalog.bangboos.first { $0.id == bangboo.id } ?? catalog.bangboos.first {
                $0.id == nil && $0.name.caseInsensitiveCompare(bangboo.name) == .orderedSame
            }
            let counts = entry?.ownedPartners(in: roster, catalog: catalog)
            return Row(bangboo: bangboo, catalogEntry: entry, factionCount: counts?.faction, attributeCount: counts?.attribute)
        }
    }
}
