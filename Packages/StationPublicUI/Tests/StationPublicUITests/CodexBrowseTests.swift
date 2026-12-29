import Foundation
import StationCore
import Testing
@testable import StationPublicUI

struct CodexBrowseTests {
    private func inputs() async throws -> PublicInputs {
        let station = try await openScene(.codex)
        await station.readAgents()
        return station.inputs
    }

    private func deck(_ category: CodexCategory, text: String = "", tokens: [CodexSearchToken] = [],
                      sort: String? = nil, _ inputs: PublicInputs) -> CodexDeck {
        let board = CodexBoard(inputs)
        let surface = CodexSearchSurface(engine: CodexSearchEngine(inputs))
        let query = CodexSearchQuery(category: category.searchCategory, text: text, tokens: tokens)
        return CodexDeck.make(board, query: query,
                              matches: CodexDeck.matches(query, surface: surface, board: board),
                              sort: sort ?? CodexDeck.defaultSort(category), group: nil, equippedOnly: false,
                              now: inputs.now)
    }

    /// The pager of `route`'s sheet after its card was opened from `deck`, or with no deck, as a link opens it.
    private func pager(_ route: CodexSheetRoute, from deck: CodexDeck? = nil, _ inputs: PublicInputs) -> CodexPager {
        let browse = deck.flatMap { CodexBrowse(opening: route, from: $0, catalog: inputs.catalog, uid: inputs.uid) }
        return CodexPager(route, browse: browse, catalog: inputs.catalog, uid: inputs.uid)
    }

    private func build(_ name: String, from deck: CodexDeck, _ inputs: PublicInputs) throws -> BuildBoard {
        let id = try #require(inputs.catalog.agent(named: name)).id
        let browse = AgentsBrowse(opening: id, from: deck, uid: inputs.uid)
        return try #require(BuildBoard(inputs, agent: id, order: browse.order(on: inputs.uid)))
    }

    private func names(_ agents: [AgentID], _ inputs: PublicInputs) -> [String] {
        agents.compactMap { inputs.catalog.agent($0)?.name }
    }

    @Test(arguments: ["level", "rank", "name"])
    func bangboosPageInTheOrderTheirCardsAreDrawn(sort: String) async throws {
        let inputs = try await inputs()
        let deck = deck(.bangboos, sort: sort, inputs)

        #expect(pager(.bangboo(name: "Butler"), from: deck, inputs).pages.map(\.name)
            == deck.sections.flatMap(\.cards).map(\.name))
    }

    @Test func aBangbooPagesToTheCardsBesideItAndOnIntoTheCatalog() async throws {
        let inputs = try await inputs()
        let level = deck(.bangboos, inputs)
        let paperboo = pager(.bangboo(name: "Paperboo"), from: level, inputs)
        let safety = pager(.bangboo(name: "Safety"), from: level, inputs)

        #expect(paperboo.index == 1)
        #expect(paperboo.pages.count == 43)
        #expect(paperboo.step(-1)?.name == "Luckyboo")
        #expect(paperboo.step(1)?.name == "Penguinboo")
        #expect(safety.step(1)?.name == "Agent Gulliver")
        #expect(pager(.bangboo(name: "Luckyboo"), from: level, inputs).step(-1) == nil)
        #expect(pager(.bangboo(name: "Butler"), from: deck(.bangboos, sort: "rank", inputs), inputs).step(1)?.name
            == "Amillion")
    }

    @Test func aFilteredBangbooListPagesOnlyItsMatches() async throws {
        let inputs = try await inputs()
        let fire = deck(.bangboos, tokens: [.attribute(.fire)], inputs)
        let mercury = pager(.bangboo(name: "Mercury"), from: fire, inputs)

        #expect(mercury.pages.map(\.name) == ["Rocketboo", "Mercury", "Ultra Jake", "Baddieboo", "Brawlerboo", "Cryboo"])
        #expect(mercury.index == 1)
        #expect(pager(.bangboo(name: "Cryboo"), from: fire, inputs).step(1) == nil)
    }

    @Test func kitsPageTheAgentsNotOwnedThenThoseComing() async throws {
        let inputs = try await inputs()
        let deck = deck(.agents, inputs)
        let kafka = pager(.agentKit(name: "Kafka"), from: deck, inputs)
        let hugie = pager(.agentKit(name: "Hugie Hermond"), from: deck, inputs)

        #expect(kafka.pages.count == 31)
        #expect(kafka.pages.prefix(4).map(\.name) == ["Alice", "Aria", "Banyue", "Burnice"])
        #expect(!kafka.pages.contains { $0.name == "Evelyn" })
        #expect(kafka.index == 28)
        #expect(kafka.step(-1)?.name == "Zhu Yuan")
        #expect(kafka.step(1)?.name == "Cecilia Lorei")
        #expect(hugie.index == 30)
        #expect(hugie.step(1) == nil)
    }

    @Test func aKitOpenedByItsFullNameIsFoundAmongTheMatches() async throws {
        let inputs = try await inputs()
        let fire = deck(.agents, tokens: [.attribute(.fire)], inputs)
        let burnice = pager(.agentKit(name: "Burnice White"), from: fire, inputs)

        #expect(burnice.pages.map(\.name)
            == ["Banyue", "Burnice", "Lighter", "Norma", "Orphie & Magus", "Phoenix", "Sunbringer"])
        #expect(burnice.index == 1)
        #expect(burnice.step(1)?.name == "Lighter")
    }

    @Test func ownedAgentsPageTheirBuildsInTheDrawnOrderAndNeverReachAKit() async throws {
        let inputs = try await inputs()
        let dialyn = try build("Dialyn", from: deck(.agents, inputs), inputs)
        let fire = try build("Evelyn", from: deck(.agents, tokens: [.attribute(.fire)], inputs), inputs)
        let named = try build("Dialyn", from: deck(.agents, sort: "name", inputs), inputs)

        #expect(dialyn.position == "03 / 36")
        #expect(names([try #require(dialyn.step(1))], inputs) == ["Evelyn"])
        #expect(names(fire.roster, inputs) == ["Evelyn", "Ju Fufu", "Lucy", "Koleda", "Soldier 11", "Ben", "Manato"])
        #expect(names(Array(named.roster.prefix(4)), inputs) == ["Anby", "Anton", "Astra Yao", "Ben"])
    }

    @Test(arguments: [false, true])
    func pagingReturnsToTheVisibleDeckByIdentity(ledger: Bool) async throws {
        let inputs = try await inputs()
        let agents = deck(.agents, inputs)
        let bangboos = deck(.bangboos, inputs)
        let astra = try #require(inputs.catalog.agent(named: "Astra Yao"))
        let seth = try #require(inputs.catalog.agent(named: "Seth"))
        let marks = UnobservedScrollMarks()
        func band(_ deck: CodexDeck, _ opening: CodexDeckTarget, _ shown: CodexPage) -> String? {
            deck.band(returningTo: shown, from: opening, catalog: inputs.catalog, ledger: ledger, marks: marks)
        }
        func names(_ deck: CodexDeck, _ id: String?) -> [String] {
            deck.sections.flatMap { DeckBandCards.bands(in: $0) }.first { $0.id == id }?.cards.map(\.name) ?? []
        }
        let destination = try #require(band(agents, .build(astra.id), CodexPage(seth)))
        #expect(names(agents, destination).contains("Seth"))
        #expect(band(agents, .build(astra.id), CodexPage(astra)) == nil)
        #expect(band(deck(.agents, text: "Astra", inputs), .build(astra.id), CodexPage(seth)) == nil)
        let kit = CodexDeckTarget.route(.agentKit(name: "Alice"))
        let kafka = try #require(CodexPage(.agentKit(name: "Kafka"), in: inputs.catalog))
        #expect(names(agents, band(agents, kit, kafka)).contains("Kafka"))
        #expect(band(agents, kit, CodexPage(seth)) == destination)
        let boo = CodexDeckTarget.route(.bangboo(name: "Luckyboo"))
        let gulliver = try #require(CodexPage(.bangboo(name: "Agent Gulliver"), in: inputs.catalog))
        #expect(names(bangboos, band(bangboos, boo, gulliver)).contains("Agent Gulliver"))
        #expect(band(agents, boo, gulliver) == nil)
        marks.viewport = 600
        marks.bands[destination] = CGRect(x: 0, y: 100, width: 390, height: 180)
        #expect(band(agents, .build(astra.id), CodexPage(seth)) == nil)
    }

    @Test func aSingleResultHasNothingToPageTo() async throws {
        let inputs = try await inputs()
        let kafka = pager(.agentKit(name: "Kafka"), from: deck(.agents, text: "Kafka", inputs), inputs)
        let paperboo = pager(.bangboo(name: "Paperboo"), from: deck(.bangboos, text: "Paperboo", inputs), inputs)
        let dialyn = try build("Dialyn", from: deck(.agents, text: "Dialyn", inputs), inputs)

        for pager in [kafka, paperboo] {
            #expect(pager.pages.count == 1)
            #expect(pager.index == 0)
            #expect(pager.step(1) == nil)
            #expect(pager.step(-1) == nil)
        }
        #expect(dialyn.position == "01 / 01")
        #expect(dialyn.step(1) == nil)
    }

    @Test func withoutADeckASheetPagesTheWholeCatalog() async throws {
        let inputs = try await inputs()
        let paperboo = pager(.bangboo(name: "Paperboo"), inputs)
        let alice = pager(.agentKit(name: "Alice"), inputs)

        #expect(paperboo.pages.count == 43)
        #expect(paperboo.pages.first?.name == "Agent Gulliver")
        #expect(paperboo.step(-1)?.name == "Overtimeboo")
        #expect(alice.pages.map(\.id) == inputs.catalog.agents.map(\.id.rawValue))
        #expect(pager(.agentKit(name: "Cecilia Lorei"), inputs).index == nil)
    }

    @Test func aSyncUnderTheOpenSheetKeepsItsOrder() async throws {
        let inputs = try await inputs()
        let opened = deck(.bangboos, inputs)
        let route = CodexSheetRoute.bangboo(name: "Paperboo")
        let browse = try #require(CodexBrowse(opening: route, from: opened, catalog: inputs.catalog, uid: inputs.uid))
        var synced = inputs
        synced.archive.roster = RosterArchive()
        let after = CodexPager(route, browse: browse, catalog: synced.catalog, uid: synced.uid)

        #expect(deck(.bangboos, synced).order != opened.order)
        #expect(after.pages.map(\.name) == opened.sections.flatMap(\.cards).map(\.name))
        #expect(after.step(1)?.name == "Penguinboo")
    }

    @Test func aBangbooTheCatalogDropsLeavesTheOrder() async throws {
        let inputs = try await inputs()
        let route = CodexSheetRoute.bangboo(name: "Paperboo")
        let browse = try #require(CodexBrowse(opening: route, from: deck(.bangboos, inputs), catalog: inputs.catalog,
                                              uid: inputs.uid))
        let base = inputs.catalog
        let smaller = try PublicCatalog(generatedAt: base.generatedAt, agents: [], wEngines: [],
                                        bangboos: base.bangboos.filter { $0.name != "Penguinboo" },
                                        discSets: [], coming: [], codes: [])
        let after = CodexPager(route, browse: browse, catalog: smaller, uid: inputs.uid)

        #expect(after.pages.count == 42)
        #expect(after.step(1)?.name == "Butler")
    }

    @Test func anotherProfileDropsTheOrder() async throws {
        let inputs = try await inputs()
        let route = CodexSheetRoute.bangboo(name: "Mercury")
        let browse = try #require(CodexBrowse(opening: route, from: deck(.bangboos, tokens: [.attribute(.fire)], inputs),
                                              catalog: inputs.catalog, uid: inputs.uid))

        for uid in [GameUID(rawValue: "1000000043"), nil] {
            #expect(CodexPager(route, browse: browse, catalog: inputs.catalog, uid: uid).pages.count == 43)
        }
    }

    @Test func aSheetOutsideTheOpenedDeckPagesTheWholeCatalog() async throws {
        let inputs = try await inputs()
        let fire = deck(.bangboos, tokens: [.attribute(.fire)], inputs)

        #expect(pager(.bangboo(name: "Paperboo"), from: fire, inputs).pages.count == 43)
        #expect(CodexBrowse(opening: .wEngine(name: "Kraken's Cradle"), from: fire, catalog: inputs.catalog,
                            uid: inputs.uid) == nil)
    }
}
