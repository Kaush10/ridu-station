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
}
