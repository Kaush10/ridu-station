import Foundation
import StationCore
import Testing
@testable import StationPublicUI

struct SearchSuggestionsTests {
    private let janeName = "\u{4a}ane"

    private func roster(withBurnice: Bool = false) async throws -> AgentSearchSurface {
        let station = try await openScene(.agents)
        await station.readAgents()
        let catalog = station.inputs.catalog
        var agents = AgentsBoard(station.inputs).agents.compactMap { catalog.agent($0.id) }
        if withBurnice { agents.append(try #require(catalog.agent(AgentID(1171)))) }
        return AgentSearchSurface(agents: agents, remoteArt: false)
    }

    @Test func typingFiSuggestsTheFireTokenFirstWithItsRosterCount() async throws {
        let surface = try await roster()
        let suggestions = surface.suggestions(for: AgentSearchQuery(text: "fi"))
        let fire = try #require(suggestions.filters.first)

        #expect(fire.token == .attribute(.fire))
        #expect(fire.title == "Fire")
        #expect(fire.facet == "Attribute")
        #expect(fire.count == "7 of 36")
        #expect(suggestions.matches.title == "Fire agents")
        #expect(suggestions.matches.count == "7")
        #expect(suggestions.matches.rows.map(\.row.name)
            == ["Ben", "Evelyn", "Ju Fufu", "Koleda", "Lucy", "Manato", "Soldier 11"])
        #expect(suggestions.matches.rows.map(\.matched) == Array(repeating: nil, count: 7))
        #expect(suggestions.matches.rows[1].row.detail == "Fire · Attack")
        #expect(suggestions.outside == nil)
        #expect(suggestions.recovery == nil)
    }

    @Test func fireAnomalyJaOffersTheNearMissAndItsFixKeepsAnomaly() async throws {
        let surface = try await roster(withBurnice: true)
        var query = AgentSearchQuery(text: "ja", tokens: [.attribute(.fire), .specialty(.anomaly)])
        let suggestions = surface.suggestions(for: query)

        #expect(suggestions.matches.title == "Fire · Anomaly agents")
        #expect(suggestions.matches.count == "0 named \u{201C}ja\u{201D}")
        #expect(suggestions.matches.rows.isEmpty)
        let miss = try #require(suggestions.outside)
        #expect(miss.match.row.name == janeName)
        #expect(miss.reason == "Physical, not Fire")
        #expect(miss.fix.label == "Use Physical")
        #expect(miss.fix.icon == .art(CodexArtwork.icon(for: .physical)))
        #expect(miss.match.row.name[try #require(miss.match.matched)] == "Ja")

        let card = try #require(suggestions.recovery)
        #expect(card.kicker == "NO MATCH IN 37")
        #expect(card.title == "No Fire Anomaly agent named \u{201C}ja\u{201D}")
        #expect(card.body == "\(janeName) matches the name, but she is Physical. Burnice is your only Fire Anomaly agent.")
        #expect(card.fixes.map(\.row.name) == [janeName, "Burnice"])
        #expect(card.fixes.map(\.row.detail) == ["Physical · Anomaly", "Fire · Anomaly"])
        #expect(card.fixes.map(\.fix.label) == ["Use Physical", "Clear \u{201C}ja\u{201D}"])
        #expect(card.actions.map(\.label) == ["Clear filters", "Search all 37 for \u{201C}ja\u{201D}"])

        query.apply(miss.fix.action)
        #expect(query.tokens == [.attribute(.physical), .specialty(.anomaly)])
        #expect(query.text == "ja")
        #expect(surface.suggestions(for: query).matches.rows.map(\.row.name) == [janeName])
    }

    @Test func theCardsTextFixKeepsTheFiltersAndSearchAllKeepsTheText() async throws {
        let surface = try await roster(withBurnice: true)
        let tokens: [AgentSearchToken] = [.attribute(.fire), .specialty(.anomaly)]
        var query = AgentSearchQuery(text: "ja", tokens: tokens)
        let card = try #require(surface.suggestions(for: query).recovery)

        query.apply(card.fixes[1].fix.action)
        #expect(query == AgentSearchQuery(tokens: tokens))
        #expect(surface.suggestions(for: query).matches.rows.map(\.row.name) == ["Burnice"])

        query = AgentSearchQuery(text: "ja", tokens: tokens)
        query.apply(try #require(card.actions.last).action)
        #expect(query == AgentSearchQuery(text: "ja"))
        #expect(surface.suggestions(for: query).matches.rows.map(\.row.name) == [janeName])
    }

    @Test func countsNarrowFromTheActiveTokens() async throws {
        let surface = try await roster(withBurnice: true)
        let suggestions = surface.suggestions(for: AgentSearchQuery(text: "an", tokens: [.attribute(.fire)]))

        #expect(suggestions.filters.map(\.title) == ["Anomaly"])
        #expect(suggestions.filters.map(\.count) == ["1 of 37"])
    }

    @Test func fireAndBuGiveTheSameOwnedNameCountInTheDeckAndSuggestions() async throws {
        let station = try await openScene(.agents)
        await station.readAgents()
        let board = AgentsBoard(station.inputs)
        let catalog = station.inputs.catalog
        let surface = AgentSearchSurface(agents: board.agents.compactMap { catalog.agent($0.id) },
                                         builtAgentIDs: Set(board.agents.filter(\.isBuilt).map(\.id)), remoteArt: false)
        let query = AgentSearchQuery(text: "bu", tokens: [.attribute(.fire)])
        let suggestions = surface.suggestions(for: query)
        let deck = AgentsDeck.agents(board, query: AgentsDeck.query(query, sort: "level", starredFirst: true),
                                     catalog: catalog)

        #expect(deck.summary?.count == "0 of 36 yours · “bu”")
        #expect(suggestions.matches.count == "0 named “bu”")
        #expect(suggestions.matches.rows.isEmpty)
        #expect(suggestions.filters.map(\.token) == [.built])
        #expect(deck.codexNote?.title == "Not in your roster")
    }

    @Test func withoutAFireAnomalyAgentTheCardNamesOnlyTheNearMiss() async throws {
        let surface = try await roster()
        let card = try #require(surface.suggestions(for: AgentSearchQuery(text: "ja", tokens: [.attribute(.fire), .specialty(.anomaly)])).recovery)

        #expect(card.body == "\(janeName) matches the name, but she is Physical.")
        #expect(card.fixes.map(\.fix.label) == ["Use Physical"])
        #expect(card.actions.map(\.label) == ["Clear filters", "Search all 36 for \u{201C}ja\u{201D}"])
    }

    @Test(arguments: [("he", "but he is Physical."), ("they", "but they are Physical."),
                      (nil, "but is Physical."), ("xe", "but is Physical.")] as [(String?, String)])
    func theNearMissUsesTheCatalogsPronounAndOmitsOneItLacks(pronoun: String?, ending: String) async throws {
        let station = try await openScene(.agents)
        let agent = try #require(station.inputs.catalog.agent(AgentID(1261)))
        var wire = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(agent)) as? [String: Any])
        wire["pronoun"] = pronoun
        let changed = try JSONDecoder().decode(CatalogAgent.self, from: JSONSerialization.data(withJSONObject: wire))
        let surface = AgentSearchSurface(agents: [changed], remoteArt: false)
        let card = try #require(surface.suggestions(for: AgentSearchQuery(text: "ja", tokens: [.attribute(.fire)])).recovery)
        #expect(card.body == "\(janeName) matches the name, \(ending)")
    }

    @Test func rankTokensReadAsRanksAndDrawTheStamp() async throws {
        let surface = try await roster()
        #expect(surface.title(of: .rank(.s)) == "S-rank")
        #expect(surface.icon(of: .rank(.a)) == .rank(.a))
        #expect(surface.icon(of: .specialty(.anomaly)) == .art(CodexArtwork.icon(for: .anomaly)))
    }

    @Test func theDeckAndSuggestionsSearchOncePerKeystroke() async throws {
        let station = try await openScene(.codex)
        let codex = station.codex
        let memo = CodexDeck.Memo()
        let field = StationSearchFace(codex.surface)
        for (index, text) in ["mi", "miy", "miyabi"].enumerated() {
            let query = CodexSearchQuery(category: .agents, text: text)
            let page = memo.value(codex: codex, query: query, sort: "level",
                                  group: nil, equippedOnly: false, now: station.inputs.now)
            #expect(codex.surface.results.buildCount == index + 1)
            let suggestions = try #require(field.offeredSuggestions(query))
            #expect(page.matches?.count == suggestions.matches.rows.count)
            #expect(suggestions.matches.rows.contains { $0.row.name.contains("Miyabi") })
            #expect(codex.surface.results.buildCount == index + 1)
        }
    }

    @Test func codexBossesIcOffersOneIceTokenAndOnlyTheBossesItKeeps() async throws {
        let station = try await openScene(.agents)
        let surface = CodexSearchSurface(engine: CodexSearchEngine(station.inputs), remoteArt: false)
        let suggestions = surface.suggestions(for: CodexSearchQuery(category: .bosses, text: "ic"))
        let ice = try #require(suggestions.filters.first)

        #expect(suggestions.filters.map(\.token) == [.weakness(.ice)])
        #expect(suggestions.matches.title == "Bosses")
        #expect(suggestions.matches.count == "4")
        #expect(suggestions.matches.rows.map(\.row.name) == ["Clockwork Sentinel", "Dead End Butcher", "Miasmic Fiend - Unfathomable", "Sacrifice - Bringer"])
        #expect(suggestions.matches.rows.allSatisfy { $0.row.icons.isEmpty })
        #expect(ice.token == .weakness(.ice))
        #expect(surface.title(of: ice.token) == "Ice weakness")
        #expect(ice.title == "Ice")
        #expect(ice.facet == "Weakness")
        #expect(ice.icon == .art(CodexArtwork.icon(for: .ice)))
        #expect(suggestions.matches.rows.first { $0.row.name == "Clockwork Sentinel" }?.row.figure?.value == "\u{2212}20")
        #expect(suggestions.matches.rows.first { $0.row.name == "Clockwork Sentinel" }?.row.avatar
            == .tile(nil, fit: false, monogram: "CS"))
        #expect(suggestions.matches.rows.first { $0.row.name == "Clockwork Sentinel" }?.row.detail == "Adversity · Lv 75")

        var query = CodexSearchQuery(category: .bosses)
        query.setTokens([ice.token])
        let weakToIce = surface.suggestions(for: query).matches
        #expect(weakToIce.title == "Bosses weak to Ice")
        #expect(weakToIce.rows.map(\.row.name).contains("Dead End Butcher"))
    }

    @Test func maskedStagesSharingAnOfferedRowIDMatchTheNarrowedSearch() throws {
        func stage(weak: Bool) throws -> DeadlyAssaultStageBrief {
            let json = """
            {"mode":"trial","bossName":"???","enemyLevel":70,"targetScores":[],
             "weaknesses":\(weak ? "[\"Ice\"]" : "[]"),"resistances":\(weak ? "[]" : "[\"Ice\"]"),
             "stageMechanic":{"paragraphs":[]},"performanceRule":{"paragraphs":[]}}
            """
            return try JSONDecoder().decode(DeadlyAssaultStageBrief.self, from: Data(json.utf8))
        }
        let engine = try CodexSearchEngine(catalog: .bundled, bossStages: [stage(weak: true), stage(weak: false)])
        let surface = CodexSearchSurface(engine: engine, remoteArt: false)
        let suggestions = surface.suggestions(for: CodexSearchQuery(category: .bosses, text: "ic"))
        #expect(suggestions.matches.rows.map(\.row.name) == ["???", "???"])
        #expect(Set(suggestions.matches.rows.map(\.id)).count == 2)
        #expect(suggestions.matches.rows.map(\.row.id) == ["boss-???", "boss-???"])

        // Contextual ranking hides the catalog boss for "ic", but both share a key in the empty-text filters.
        let catalog = try PublicCatalog(generatedAt: .distantPast, agents: [], wEngines: [], bangboos: [],
                                        discSets: [], coming: [], codes: [],
                                        endgame: .init(bosses: [.init(name: "???", weaknesses: [.ice])],
                                                       assaultLineups: [], shiyuWindows: []))
        let ranked = try CodexSearchEngine(catalog: catalog, bossStages: [stage(weak: false)])
        let contextual = CodexSearchSurface(engine: ranked, remoteArt: false)
        let rows = contextual.suggestions(for: CodexSearchQuery(category: .bosses, text: "ic")).matches.rows
        #expect(rows.map(\.row.detail) == ["Trial 1 · Lv 70"])

        let conflict = CodexSearchQuery(category: .bosses, text: "ice w", tokens: [.resists(.ice)])
        let fixes = try #require(contextual.suggestions(for: conflict).recovery?.fixes)
        #expect(fixes.map(\.row.id) == ["boss-???", "boss-???"])
        #expect(Set(fixes.map(\.id)).count == 2)
    }

    @Test func anAliasStillOffersItsToken() async throws {
        let surface = try await roster()
        #expect(surface.suggestions(for: AgentSearchQuery(text: "fro")).filters.map(\.token) == [.attribute(.ice)])
    }

    @Test func typingOffersSuggestionsOnlyWhenThereIsSomethingToSuggest() async throws {
        let surface = try await roster()
        let fi = surface.suggestions(for: AgentSearchQuery(text: "fi"))
        #expect(fi.offers)
        #expect(fi.filters.first?.token == .attribute(.fire))

        let nearMiss = try await roster(withBurnice: true)
            .suggestions(for: AgentSearchQuery(text: "ja", tokens: [.attribute(.fire), .specialty(.anomaly)]))
        #expect(nearMiss.offers)
        #expect(nearMiss.outside?.match.row.name == janeName)

        let nothing = surface.suggestions(for: AgentSearchQuery(text: "bu", tokens: [.attribute(.fire), .specialty(.anomaly)]))
        #expect(nothing.filters.isEmpty)
        #expect(nothing.matches.rows.isEmpty)
        #expect(nothing.outside == nil)
        #expect(!nothing.offers)
        #expect(!surface.suggestions(for: AgentSearchQuery(tokens: [.attribute(.fire)])).offers)
    }

    @Test func noArtTilesKeepTheirMonogramAndMaskedNamesStayVerbatim() {
        #expect(CodexSearchSurface.monogram("Clockwork Sentinel") == "CS")
        #expect(CodexSearchSurface.monogram("Newborn Chain - ???") == "???")
    }
}
