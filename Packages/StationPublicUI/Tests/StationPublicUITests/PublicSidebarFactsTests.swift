import Foundation
import StationCore
import Testing
@testable import StationPublicUI

struct PublicSidebarFactsTests {
    private func facts(_ scene: PublicFixtureScene) async throws -> [PublicRoot: StationShellFact] {
        let inputs = try await openScene(scene).inputs
        return PublicRoot.allCases.reduce(into: [:]) { facts, root in facts[root] = root.sidebarFact(inputs) }
    }

    private func drawer(_ destinations: [some StationShellDestination], _ inputs: PublicInputs) -> [String] {
        destinations.map { destination in
            let fact = destination.sidebarFact(inputs).map { " · \($0.value)\($0.tone == .urgent ? " !" : "")" } ?? ""
            return "\(destination.id) \(destination.symbol) \(destination.title)\(fact)"
        }
    }

    @Test func aHostBuildsItsDrawerFromTheDestinations() async throws {
        let inputs = try await openScene(.today).inputs

        #expect(drawer(PublicRoot.allCases, inputs) == [
            "today sun.max Today · 182 / 240",
            "events calendar Events · 4 to claim",
            "endgame shield Endgame · Assault 19 h !",
            "agents person.2 Agents · 36",
            "pulls sparkle Pulls · Pity 62",
            "codex book.closed Codex",
        ])
    }

    @Test func rootsWithoutDataHaveNoValue() async throws {
        #expect(try await facts(.todayColdStart) == [
            .events: .init(value: "6 to claim", tone: .quiet),
            .endgame: .init(value: "Assault 19 h", tone: .urgent),
        ])
    }

    @Test func aDistantCloseIsQuietAndAllClaimedSaysSo() async throws {
        let facts = try await facts(.eventsAllClaimed)

        #expect(facts[.endgame] == .init(value: "Shiyu 5 d", tone: .quiet))
        #expect(facts[.events] == .init(value: "All claimed", tone: .quiet))
    }

    @Test func signedOutKeepsTheEstimate() async throws {
        let facts = try await facts(.todaySignedOut)

        #expect(facts[.today] == .init(value: "214 / 240", tone: .quiet))
        #expect(facts[.agents] == nil)
    }
}
