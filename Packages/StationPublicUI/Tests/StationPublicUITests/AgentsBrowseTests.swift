import Foundation
import StationCore
import Testing
@testable import StationPublicUI

struct AgentsBrowseTests {
    private func openStation() async throws -> PublicStation {
        let station = try await openScene(.agents)
        await station.readAgents()
        return station
    }

    private func id(_ name: String, in station: PublicStation) throws -> AgentID {
        try #require(AgentsBoard(station.inputs).agents.first { $0.name == name }).id
    }

    private func browse(_ station: PublicStation, opening name: String, search: AgentSearchQuery = AgentSearchQuery(),
                        sort: String = "level", starredFirst: Bool = true) throws -> AgentsBrowse {
        AgentsBrowse(opening: try id(name, in: station), from: AgentsBoard(station.inputs),
                     query: AgentsDeck.query(search, sort: sort, starredFirst: starredFirst), uid: station.inputs.uid)
    }

    private func build(_ station: PublicStation, _ name: String, in browse: AgentsBrowse? = nil) throws -> BuildBoard {
        try #require(BuildBoard(station.inputs, agent: try id(name, in: station),
                                order: browse?.order(on: station.inputs.uid) ?? []))
    }

    private func name(_ agent: AgentID?, in station: PublicStation) -> String? {
        agent.flatMap { AgentsBoard(station.inputs).agent($0)?.name }
    }

    @Test func ownedBangboosPageWithinTheDrawnFilterAndReturnToTheLastCard() async throws {
        let station = try await openStation()
        let inputs = station.inputs
        let board = AgentsBoard(inputs)
        let ice = AgentsDeck.bangboos(board, catalog: inputs.catalog.bangboos,
                                      search: AgentSearchQuery(tokens: [.attribute(.ice)]), sort: "level")
        let penguin = try #require(board.bangboos.first { $0.name == "Penguinboo" }).id
        let shark = try #require(board.bangboos.first { $0.name == "Sharkboo" }).id
        let browse = AgentsBrowse(bangboo: penguin, from: ice, uid: inputs.uid)
        let first = try #require(BangbooBoard(inputs, bangboo: penguin, order: browse.bangboos))
        #expect(first.pager == "01 / 02")
        #expect(first.neighbour(1) == shark)
        #expect(first.neighbour(-1) == nil)
        let last = try #require(BangbooBoard(inputs, bangboo: shark, order: browse.bangboos + [-1]))
        #expect(last.pager == "02 / 02")
        #expect(last.neighbour(1) == nil)
        let marks = UnobservedScrollMarks()
        let band = try #require(browse.band(returningTo: .bangboo(shark), on: inputs.uid, in: ice, ledger: false, marks: marks))
        #expect(band == DeckBandCards.bands(in: ice.sections[1]).first?.id)
        #expect(browse.band(returningTo: .bangboo(penguin), on: inputs.uid, in: ice, ledger: true, marks: marks) == nil)
        #expect(browse.band(returningTo: .bangboo(shark), on: nil, in: ice, ledger: true, marks: marks) == nil)
        let sorted = AgentsDeck.bangboos(board, catalog: inputs.catalog.bangboos, search: AgentSearchQuery(), sort: "name")
        let order = AgentsBrowse(bangboo: penguin, from: sorted, uid: inputs.uid).bangboos
        #expect(order.compactMap { id in board.bangboos.first { $0.id == id }?.name } == sorted.sections.flatMap(\.cards).map(\.name))
        #expect(BangbooBoard(inputs, bangboo: penguin, order: [shark])?.pager == "01 / 14")
    }

    @Test func aFilteredListPagesOnlyThroughItsMatchesAndWrapsThere() async throws {
        let station = try await openStation()
        let fire = try browse(station, opening: "Evelyn", search: AgentSearchQuery(tokens: [.attribute(.fire)]))
        let evelyn = try build(station, "Evelyn", in: fire)
        let last = try #require(evelyn.step(-1))

        #expect(evelyn.position == "01 / 07")
        #expect(name(evelyn.step(1), in: station) == "Ju Fufu")
        #expect(AgentsBoard(station.inputs).agent(last)?.attribute == .fire)
        #expect(BuildBoard(station.inputs, agent: last, order: fire.agents)?.position == "07 / 07")
        #expect(BuildBoard(station.inputs, agent: last, order: fire.agents)?.step(1) == evelyn.agent.id)
    }

    @Test func pagingFollowsTheChosenOrder() async throws {
        let station = try await openStation()
        let unpinned = try browse(station, opening: "Yixuan", starredFirst: false)

        #expect(name(try build(station, "Yixuan", in: unpinned).step(1), in: station) == "Ye Shunguang")
        #expect(name(try build(station, "Yixuan").step(1), in: station) == "Miyabi")
    }

    @Test(arguments: ["level", "grade", "changed"], ["", "an"])
    func theOrderIsTheOneTheCardsAreDrawnIn(sort: String, text: String) async throws {
        let station = try await openStation()
        let search = AgentSearchQuery(text: text)
        let deck = AgentsDeck.agents(AgentsBoard(station.inputs),
                                     query: AgentsDeck.query(search, sort: sort, starredFirst: true))
        let drawn = deck.sections.flatMap(\.cards).compactMap { deck.targets[$0.id]?.agent }

        #expect(drawn.count > 1)
        #expect(try browse(station, opening: "Yixuan", search: search, sort: sort).agents == drawn)
    }

    @Test func starringUnderTheOpenSheetKeepsItsOrder() async throws {
        let station = try await openStation()
        let opened = try browse(station, opening: "Ye Shunguang")
        let before = try build(station, "Ye Shunguang", in: opened)
        await station.setStarred(false, agent: try id("Miyabi", in: station))

        #expect(try build(station, "Ye Shunguang", in: opened).roster == before.roster)
        #expect(try build(station, "Ye Shunguang").roster != before.roster)
    }

    @Test func aBuildOpenedWithoutAListKeepsTheDefaultOrder() async throws {
        let station = try await openStation()
        let linked = try build(station, "Evelyn")

        #expect(linked.roster.count == 36)
        #expect(BuildBoard(station.inputs, agent: linked.agent.id, order: [])?.roster == linked.roster)
    }

    @Test func agentsWhoLeftTheRosterAreSkipped() async throws {
        let station = try await openStation()
        let (evelyn, fufu, gone) = (try id("Evelyn", in: station), try id("Ju Fufu", in: station), AgentID(9_999))
        let board = try #require(BuildBoard(station.inputs, agent: evelyn, order: [evelyn, gone, fufu]))

        #expect(board.step(1) == fufu)
        #expect(board.position == "01 / 02")
        #expect(BuildBoard(station.inputs, agent: gone, order: [evelyn, gone]) == nil)
    }

    @Test func anAgentOutsideTheListPagesTheFullRosterFromThenOn() async throws {
        let station = try await openStation()
        let fire = try browse(station, opening: "Evelyn", search: AgentSearchQuery(tokens: [.attribute(.fire)]))

        #expect(try build(station, "Miyabi", in: fire).roster.count == 36)
        #expect(fire.following(try id("Ju Fufu", in: station)) == fire)
        #expect(fire.following(try id("Miyabi", in: station)) == nil)
    }

    @Test func anotherProfileDropsTheOrder() async throws {
        let station = try await openStation()
        let fire = try browse(station, opening: "Evelyn", search: AgentSearchQuery(tokens: [.attribute(.fire)]))

        #expect(fire.order(on: station.inputs.uid).count == 7)
        #expect(fire.order(on: GameUID(rawValue: "1000000043")) == [])
        #expect(fire.order(on: nil) == [])
    }

    @Test func aFilterThatMatchesNobodyLeavesTheFullRosterToPage() async throws {
        let station = try await openStation()
        let none = try browse(station, opening: "Evelyn", search: AgentSearchQuery(text: "zzq"))

        #expect(none.agents == [])
        #expect(try build(station, "Evelyn", in: none).roster.count == 36)
    }

    private func deck(_ station: PublicStation, search: AgentSearchQuery = AgentSearchQuery()) -> AgentsDeck {
        AgentsDeck.agents(AgentsBoard(station.inputs),
                          query: AgentsDeck.query(search, sort: "level", starredFirst: true))
    }

    /// The names in the band the list scrolls to when a build opened on Yixuan closes on `shown`.
    private func returned(_ opened: AgentsBrowse, to shown: AgentID?, on uid: GameUID?, in deck: AgentsDeck,
                          ledger: Bool = false, marks: UnobservedScrollMarks = UnobservedScrollMarks()) -> [String]? {
        opened.band(returningTo: shown.map(AgentsDeckTarget.agent), on: uid, in: deck, ledger: ledger, marks: marks).flatMap { id in
            deck.sections.flatMap { DeckBandCards.bands(in: $0) }.first { $0.id == id }?.cards.map(\.name)
        }
    }

    @Test(arguments: [false, true])
    func closingFarFromTheOpenedAgentReturnsToTheLastOneShown(ledger: Bool) async throws {
        let station = try await openStation()
        let opened = try browse(station, opening: "Yixuan")
        let last = try #require(opened.agents.last)
        let shown = try #require(name(last, in: station))

        #expect(returned(opened, to: last, on: station.inputs.uid, in: deck(station), ledger: ledger)?
            .contains(shown) == true)
        #expect(returned(opened, to: try id("Claret", in: station), on: station.inputs.uid, in: deck(station),
                         ledger: ledger) == ["Ye Shunguang", "Claret", "Remielle"])
    }

    @Test func closingWithoutLeavingTheOpenedAgentKeepsTheListInPlace() async throws {
        let station = try await openStation()
        let opened = try browse(station, opening: "Yixuan")

        #expect(returned(opened, to: nil, on: station.inputs.uid, in: deck(station)) == nil)
        #expect(returned(opened, to: try id("Yixuan", in: station), on: station.inputs.uid, in: deck(station)) == nil)
    }

    @Test func aBandAlreadyInFullViewStaysPut() async throws {
        let station = try await openStation()
        let opened = try browse(station, opening: "Yixuan")
        let claret = try id("Claret", in: station)
        let deck = deck(station)
        let band = try #require(opened.band(returningTo: .agent(claret), on: station.inputs.uid, in: deck, ledger: false,
                                            marks: UnobservedScrollMarks()))
        func moves(top: CGFloat) -> Bool {
            let marks = UnobservedScrollMarks()
            marks.viewport = 600
            marks.bands[band] = CGRect(x: 0, y: top, width: 390, height: 160)
            return returned(opened, to: claret, on: station.inputs.uid, in: deck, marks: marks) != nil
        }

        #expect(!moves(top: 200))
        #expect(moves(top: 4), "behind the pinned header")
        #expect(moves(top: 500), "cut off at the bottom")
    }

    @Test func anotherProfileOrAnAgentTheListNoLongerHoldsKeepsTheListInPlace() async throws {
        let station = try await openStation()
        let opened = try browse(station, opening: "Yixuan")
        let miyabi = try id("Miyabi", in: station)
        let fire = deck(station, search: AgentSearchQuery(tokens: [.attribute(.fire)]))

        #expect(returned(opened, to: miyabi, on: station.inputs.uid, in: deck(station)) != nil)
        #expect(returned(opened, to: miyabi, on: GameUID(rawValue: "1000000043"), in: deck(station)) == nil)
        #expect(returned(opened, to: miyabi, on: nil, in: deck(station)) == nil)
        #expect(returned(opened, to: miyabi, on: station.inputs.uid, in: fire) == nil)
        #expect(returned(opened, to: AgentID(9_999), on: station.inputs.uid, in: deck(station)) == nil)
    }

    @Test func pagingFromOnDeckKeepsTheListInPlace() async throws {
        let station = try await openStation()
        let slab = AgentsBrowse(opening: try id("Yixuan", in: station), from: AgentsBoard(station.inputs),
                                query: AgentsDeck.query(AgentSearchQuery(), sort: "level", starredFirst: true),
                                uid: station.inputs.uid, fromOnDeck: true)

        #expect(returned(slab, to: try id("Claret", in: station), on: station.inputs.uid, in: deck(station)) == nil)
    }
}
