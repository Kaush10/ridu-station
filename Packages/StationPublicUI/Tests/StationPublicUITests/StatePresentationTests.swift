import Foundation
import StationCore
import Testing
@testable import StationPublicUI

struct StatePresentationTests {
    @Test func emptyEngineSearchShowsTheRankClashAndBothRepairs() throws {
        let surface = CodexSearchSurface(engine: CodexSearchEngine(catalog: .bundled))
        let query = CodexSearchQuery(category: .wEngines, text: "qing", tokens: [.specialty(.rupture), .rank(.b)])
        let card = try #require(surface.suggestions(for: query).recovery)
        #expect(card.title == "No B-rank Rupture W-Engine named “qing”")
        #expect(card.kicker == "NO MATCH IN 106 W-ENGINES")
        #expect(card.fixes.map { $0.fix.label } == ["Use S-rank", "Clear “qing”"])
        for fix in card.fixes {
            var repaired = query
            repaired.apply(fix.fix.action)
            #expect(surface.search(repaired).matches.contains { $0.name == fix.row.name })
        }
    }

    @Test func guestKitsAndShowcaseEachHaveOneSection() async throws {
        let guest = try await openScene(.agentsColdStart)
        #expect(guest.agentsBoard.kits.count == guest.inputs.catalog.agents.count)
        let showcase = try await openScene(.agentsEnkaOnly)
        await showcase.readAgents()
        for station in [guest, showcase] {
            let deck = AgentsDeck.agents(station.agentsBoard, query: AgentsQuery())
            #expect(deck.sections.count == 1)
        }
    }

    @Test func explicitBuildRetryResumesTransientFailuresButKeepsVerificationPaused() async throws {
        let station = try await openScene(.agents)
        await station.readAgents()
        let now = station.inputs.now
        let paused = HoYoLABReadGate.paused(.captchaRequired(retcode: 1034), since: now)
        station.setGate(paused)
        await station.retryBuilds(of: AgentID(1371))
        #expect(station.inputs.gate == paused)
        station.setGate(.retryLater(.offline, at: now.addingTimeInterval(300)))
        await station.retryBuilds(of: AgentID(1371))
        #expect(station.inputs.gate == .open)
    }

    @Test func restoredSearchOnlyReplaysFiltersForItsOwnTab() throws {
        let name = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let first = CodexListPreferences(defaults: defaults)
        first[restore: .agents] = ListRestore(anchor: "agent-1371", text: "yix", filters: .agents([.built]))
        first[restore: .codex(.wEngines)] = ListRestore(text: "qing", filters: .codex([.specialty(.rupture), .rank(.b)]))
        let second = CodexListPreferences(defaults: try #require(UserDefaults(suiteName: name)))
        #expect(second.agentSearch(.agents) == AgentSearchQuery(text: "yix", tokens: [.built]))
        #expect(second.agentSearch(.bangboos) == AgentSearchQuery())
        #expect(second.codexSearch(.agents) == CodexSearchQuery(category: .agents))
        #expect(second.codexSearch(.wEngines) == CodexSearchQuery(category: .wEngines, text: "qing",
                                                                 tokens: [.specialty(.rupture), .rank(.b)]))
    }
}
