import Testing
@testable import StationCore

struct OwnedBangbooPartnersTests {
    @Test func countsFactionAndAttributeIndependentlyForOwnedBangboos() {
        let catalog = PublicCatalog.bundled
        let corin = summary(1061)
        var roster = AgentRoster()
        roster.recordAgents([corin, summary(1091), summary(1141), summary(1191), corin], readAt: StoreFixtures.now)
        let butler = HoYoLABBangboo(id: 54004, name: "Localized Butler", rarity: .s, level: 60, rank: 2)
        roster.recordBangboos([butler, .init(id: 54001, name: "Sharkboo", rarity: .s, level: 50, rank: 1),
                              .init(id: 54019, name: "Mercury", rarity: .s, level: 50, rank: 1),
                              .init(id: 53012, name: "Booressure", rarity: .a, level: 20, rank: 1),
                              .init(id: 99999, name: "New Bangboo", rarity: nil, level: 10, rank: 1), butler],
                             readAt: StoreFixtures.now)

        let rows = OwnedBangbooPartners(roster: roster, catalog: catalog).rows
        #expect(rows.map(\.id) == [54004, 54001, 54019, 53012, 99999])
        #expect(rows.map(\.catalogEntry?.name) == ["Butler", "Sharkboo", "Mercury", "Booressure", nil])
        #expect(rows.map(\.factionCount) == [3, nil, 0, nil, nil])
        #expect(rows.map(\.attributeCount) == [1, 3, 0, nil, nil])
    }

    @Test func resolvesCatalogEntryWithoutAnIDByNameAndUsesOnlyVerifiedRoster() throws {
        let unnamedID = CatalogBangboo(id: nil, name: "Sharkboo", rarity: .s, attribute: .ice, faction: nil, portrait: nil)
        let catalog = try PublicCatalog(generatedAt: StoreFixtures.now, agents: PublicCatalog.bundled.agents,
                                        wEngines: [], bangboos: [unnamedID], discSets: [], coming: [], codes: [])
        var roster = AgentRoster()
        roster.recordBuild(try GradingFixtures.build(1091), readAt: StoreFixtures.now)
        #expect(OwnedBangbooPartners(roster: roster, catalog: catalog).rows.isEmpty)
        roster.recordBangboos([.init(id: 54001, name: "SHARKBOO", rarity: .s, level: 60, rank: 1)],
                              readAt: StoreFixtures.now)
        #expect(OwnedBangbooPartners(roster: roster, catalog: catalog).rows.first?.attributeCount == 1)
        roster.recordAgents([], readAt: StoreFixtures.now)
        #expect(OwnedBangbooPartners(roster: roster, catalog: catalog).rows.first?.attributeCount == 0)
    }

    private func summary(_ id: Int) -> HoYoLABAgentSummary {
        HoYoLABAgentSummary(id: AgentID(id), name: "Owned Agent", level: 60, mindscape: 0,
                            rarity: nil, attribute: .wind, specialty: nil)
    }
}
