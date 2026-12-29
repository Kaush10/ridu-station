import Foundation
import StationCore
import Testing
@testable import StationPublicUI

struct AgentsDeckTests {
    private func scene() async throws -> (board: AgentsBoard, inputs: PublicInputs) {
        let station = try await openScene(.agents)
        await station.readAgents()
        return (AgentsBoard(station.inputs), station.inputs)
    }

    private func deck(_ search: AgentSearchQuery = AgentSearchQuery(), sort: String = "level",
                      starredFirst: Bool = true, selecting: Bool = false) async throws -> AgentsDeck {
        let (board, inputs) = try await scene()
        return AgentsDeck.agents(board, query: AgentsDeck.query(search, sort: sort, starredFirst: starredFirst),
                                 selecting: selecting, catalog: inputs.catalog)
    }

    private func outline(_ deck: AgentsDeck) -> [String] {
        deck.sections.map { "\($0.title) \($0.count)" }
    }

    @Test func byLevelTheStarredLeadThenTheLevelBandsThenComing() async throws {
        let deck = try await deck()

        #expect(deck.kind == .agents)
        #expect(outline(deck) == ["Starred 3", "Level 60 14", "Level 50–59 4", "Under 50 15", "Coming 2"])
        #expect(deck.sections[0].icon == .star)
        #expect(deck.sections[0].cards.map(\.name) == ["Yixuan", "Miyabi", "\u{4a}ane"])
        #expect(deck.sections[1].cards.prefix(3).map(\.name) == ["Ye Shunguang", "Claret", "Remielle"])
        #expect(deck.sections[4].cards.map(\.name) == ["Sunbringer", "Robin"])
        #expect(deck.summary == nil)
        #expect(deck.codexNote == nil)
    }

    /// Coming rides only the plain page: any other sort or order leaves it out.
    @Test func byGradeAndByChangeTheSectionsFollowTheSort() async throws {
        let grade = try await deck(sort: "grade")
        let changed = try await deck(sort: "changed")

        #expect(outline(grade) == ["Starred 3", "SS 4", "S 4", "A 4", "B 4", "Not graded 17"])
        #expect(grade.sections[1].cards.map(\.name) == ["Ye Shunguang", "Claret", "Remielle", "Dialyn"])
        #expect(outline(changed) == ["Starred 3", "Recently changed 33"])
    }

    @Test func aSortThatMovesABandIntoAnotherSectionDrawsItAsANewBand() async throws {
        let grade = try await deck(sort: "grade")
        let level = try await deck()
        let ss = DeckBandCards.bands(in: grade.sections[1])[0]
        let sixty = DeckBandCards.bands(in: level.sections[1])[0]
        let starred = (DeckBandCards.bands(in: grade.sections[0])[0], DeckBandCards.bands(in: level.sections[0])[0])

        #expect(ss.cards.map(\.name) == ["Ye Shunguang", "Claret", "Remielle"])
        #expect(sixty.cards.map(\.name) == ["Ye Shunguang", "Claret", "Remielle"])
        #expect(ss.id != sixty.id)
        #expect(starred.0.id == starred.1.id)
    }

    @Test func withoutStarredFirstTheStarredReturnToTheirLevel() async throws {
        let deck = try await deck(starredFirst: false)

        #expect(outline(deck) == ["Level 60 17", "Level 50–59 4", "Under 50 15"])
        #expect(deck.sections[0].cards.prefix(2).map(\.name) == ["Yixuan", "Ye Shunguang"])
    }

    @Test func selectingLeavesComingOut() async throws {
        let deck = try await deck(selecting: true)

        #expect(outline(deck) == ["Starred 3", "Level 60 14", "Level 50–59 4", "Under 50 15"])
    }

    @Test func everyCardMapsToWhatItOpens() async throws {
        let deck = try await deck()

        #expect(deck.targets.count == 38)
        #expect(deck.targets["agent-1371"] == .agent(AgentID(1371)))
        #expect(deck.targets["agent-1431"] == .agent(AgentID(1431)))
        #expect(deck.targets["coming-Robin"] == .coming)
        #expect(deck.targets["coming-Sunbringer"] == .coming)
    }

    @Test func aTokenNarrowsTheRosterAndTheSummaryCountsWhatIsLeft() async throws {
        let deck = try await deck(AgentSearchQuery(tokens: [.attribute(.fire)]))

        #expect(deck.kind == .agents)
        #expect(outline(deck) == ["Level 60 2", "Under 50 5"])
        #expect(deck.sections[0].cards.map(\.name) == ["Evelyn", "Ju Fufu"])
        #expect(deck.summary == AgentsDeck.Summary(filters: "Fire", count: "7 of 36 yours"))
        #expect(deck.codexNote == nil)
    }

    @Test func outsideFiltersCanStillOpenAnOwnedAgent() async throws {
        let (board, _) = try await scene()
        let search = AgentSearchQuery(tokens: [.attribute(.fire)])
        let filtered = AgentsDeck.agents(board, query: AgentsDeck.query(search, sort: "level", starredFirst: true))
        let hidden = try #require(board.agents.first { $0.attribute != .fire })
        let id = "agent-\(hidden.id.rawValue)"
        #expect(filtered.targets[id] == nil)
        #expect(filtered.searchTarget(id, in: board) == .agent(hidden.id))
        #expect(filtered.searchTarget("agent--1", in: board) == nil)
    }

    @Test func aRosterMissAnswersFromTheCodex() async throws {
        let deck = try await deck(AgentSearchQuery(tokens: [.attribute(.fire), .specialty(.anomaly)]))

        #expect(deck.kind == .codexAgents)
        #expect(outline(deck) == ["In the Codex 2"])
        #expect(deck.sections[0].id == AgentsDeck.codexSectionID)
        #expect(deck.sections[0].cards.map(\.name) == ["Burnice", "Phoenix"])
        #expect(deck.targets == ["codex-agent-1171": .codexAgent(name: "Burnice White"),
                                 "codex-agent-1641": .codexAgent(name: "Phoenix Reffaella")])
        #expect(deck.summary == AgentsDeck.Summary(filters: "Fire · Anomaly", count: "0 of 36 yours"))
        #expect(deck.codexNote == AgentsDeck.CodexNote(
            title: "Not in your roster",
            gallery: "None of your 36 agents is Fire and Anomaly. 2 are, in the Codex: tap one for its kit.",
            ledger: "None of your 36 agents is Fire and Anomaly. 2 are in the Codex: tap a row for its kit."))
    }

    @Test func wordsNarrowTheCodexAnswerToOne() async throws {
        let deck = try await deck(AgentSearchQuery(text: "bu", tokens: [.attribute(.fire), .specialty(.anomaly)]))

        #expect(deck.sections[0].cards.map(\.name) == ["Burnice"])
        #expect(deck.summary == AgentsDeck.Summary(filters: "Fire · Anomaly", count: "0 of 36 yours · “bu”"))
        #expect(deck.codexNote?.gallery
            == "None of your 36 agents is Fire and Anomaly. Burnice is, in the Codex: tap for the kit.")
        #expect(deck.codexNote?.ledger
            == "None of your 36 agents is Fire and Anomaly. Burnice is in the Codex: tap the row for the kit.")
    }

    /// Seven owned agents are Fire, so "None of your 36 agents is Fire" was false: the miss is the words.
    @Test func filtersThatKeepAgentsLeaveTheMissToTheWords() async throws {
        let deck = try await deck(AgentSearchQuery(text: "bu", tokens: [.attribute(.fire)]))

        #expect(deck.sections[0].cards.map(\.name) == ["Burnice"])
        #expect(deck.summary == AgentsDeck.Summary(filters: "Fire", count: "0 of 36 yours · “bu”"))
        #expect(deck.codexNote?.gallery
            == "None of your 7 Fire agents matches “bu”. Burnice is, in the Codex: tap for the kit.")
        #expect(deck.codexNote?.ledger
            == "None of your 7 Fire agents matches “bu”. Burnice is in the Codex: tap the row for the kit.")
    }

    @Test func wordsAloneNameTheMissInQuotes() async throws {
        let deck = try await deck(AgentSearchQuery(text: "Phoe"))

        #expect(deck.sections[0].cards.map(\.name) == ["Phoenix"])
        #expect(deck.codexNote?.ledger
            == "None of your 36 agents matches “Phoe”. Phoenix is in the Codex: tap the row for the kit.")
    }

    @Test func builtOnlyNeverAnswersFromTheCodex() async throws {
        let deck = try await deck(AgentSearchQuery(text: "zzq", tokens: [.built]))

        #expect(deck.kind == .agents)
        #expect(deck.isEmpty)
        #expect(deck.summary == AgentsDeck.Summary(filters: "Built", count: "0 of 36 yours · “zzq”"))
        #expect(deck.codexNote == nil)
    }

    @Test func filterWordsReadInTheFieldsOrder() {
        let query = AgentsDeck.query(AgentSearchQuery(tokens: [.built, .rank(.a), .specialty(.stun), .attribute(.ice)]),
                                     sort: "level", starredFirst: true)

        #expect(AgentsDeck.filterWords(query) == ["Ice", "Stun", "A-rank", "Built"])
    }

    @Test func theHeadReadoutCountsTheSearchAndNamesItsTokens() async throws {
        let (board, inputs) = try await scene()
        let query = AgentsDeck.query(AgentSearchQuery(tokens: [.attribute(.fire), .specialty(.anomaly)]),
                                     sort: "level", starredFirst: true)

        #expect(AgentsFormat.readout(board, query: query, list: .agents, selected: nil, linked: true, reading: false)
            == "0 OF 36 · FIRE · ANOMALY")
        let deck = AgentsDeck.agents(board, query: query, catalog: inputs.catalog)
        #expect(deck.kind == .codexAgents && !deck.isEmpty)
        #expect(AgentsFormat.readout(board, query: query, list: .agents, selected: nil, linked: true, reading: false,
                                     shownCount: deck.shownCount) == "0 OF 36 · FIRE · ANOMALY")
    }

    @Test func bangbooFiltersAgreeWithTheSearchSuggestions() async throws {
        let (board, inputs) = try await scene()
        func names(_ tokens: [AgentSearchToken], text: String = "") -> [String] {
            let deck = AgentsDeck.bangboos(board, catalog: inputs.catalog.bangboos,
                                           search: AgentSearchQuery(text: text, tokens: tokens), sort: "level")
            return deck.sections.flatMap(\.cards).map(\.name)
        }
        #expect(Set(names([.rank(.s)])) == ["Butler", "Amillion", "Sharkboo", "Officer Cui", "Rocketboo", "Safety"])
        #expect(names([.rank(.a)]).count == 8)
        #expect(names([.rank(.s), .attribute(.ice)]) == ["Sharkboo"])
        let ice = names([], text: "ice")
        #expect(ice.contains("Penguinboo"))
        #expect(ice.contains("Sharkboo"))
        #expect(names([]).count == 14)
    }

    @Test func bangboosSplitAtSixtyByLevelAndReadAsOneListByName() async throws {
        let (board, inputs) = try await scene()
        let level = AgentsDeck.bangboos(board, catalog: inputs.catalog.bangboos, search: AgentSearchQuery(),
                                        sort: "level")
        let name = AgentsDeck.bangboos(board, catalog: inputs.catalog.bangboos, search: AgentSearchQuery(),
                                       sort: "name")
        let ice = AgentsDeck.bangboos(board, catalog: inputs.catalog.bangboos,
                                      search: AgentSearchQuery(tokens: [.attribute(.ice)]), sort: "level")

        #expect(level.kind == .bangboos)
        #expect(outline(level) == ["Level 60 3", "Under 60 11"])
        #expect(level.sections[0].cards.map(\.name) == ["Penguinboo", "Paperboo", "Luckyboo"])
        #expect(level.targets["bangboo-53001"] == .bangboo(53001))
        #expect(outline(name) == ["Bangboos 14"])
        #expect(name.sections[0].cards.prefix(3).map(\.name) == ["Amillion", "Avocaboo", "Bagboo"])
        #expect(ice.sections.flatMap(\.cards).map(\.name) == ["Penguinboo", "Sharkboo"])
    }
}
