import Foundation
import StationCore
import Testing

struct WikiContentTests {
    @Test func qingmingRefinementsKeepVariablesAndFixedNumbersDistinct() async throws {
        let name = "Qingming Birdcage"
        let server = try Self.article(name, fixture: "qingming")
        let client = GearCodexClient(cacheDirectory: EnkaFixtures.temporaryDirectory(), session: server.session)
        let entry = try #require(try await client.wEngine(id: 14137))
        #expect(entry.passiveName == "Cloud Flow")
        let ranks = WEngineRefinement.allCases
        let values = ranks.map { rank in
            entry.passives[rank]?.mechanic.spans.filter { $0.kind == .variable }.map(\.text)
        }
        #expect(values == [["20%", "8%", "10%"], ["23%", "9.2%", "11.5%"], ["26%", "10.4%", "13%"],
                           ["29%", "11.6%", "14.5%"], ["32%", "12.8%", "16%"]])
        let r1 = try #require(entry.passives[.r1]?.mechanic)
        #expect(r1.text.hasPrefix("CRIT Rate increases by 20%."))
        #expect(r1.spans.filter { $0.kind == .fixed }.map(\.text) == ["1", "2", "15s", "2"])
        #expect(r1.spans.filter { $0.kind == .keyword }.map(\.text).contains("EX Special Attack"))
        #expect(r1.continuation == nil)
        #expect(entry.refinementRows.map(\.label) == ["CRIT Rate Increase", "Ether DMG Increase per Qingming Companion stack",
                                                     "Ultimate & EX Special Ether Sheer DMG Increase per stack"])
        #expect(entry.refinementRows.map { row in ranks.compactMap { row.values[$0] } } ==
                [["20%", "23%", "26%", "29%", "32%"], ["8%", "9.2%", "10.4%", "11.6%", "12.8%"],
                 ["10%", "11.5%", "13%", "14.5%", "16%"]])
        #expect(entry.flavor?.pullQuote.text.hasPrefix("The world is vast and full of change") == true)
    }

    @Test func phaethonShowsCombatIntelOnceAndFieldNotesContinueAfterThePullQuote() async throws {
        let name = "Phaethon of the Scorched Horizon"
        let server = try Self.article(name, fixture: "phaethon")
        let intel = try await BossIntelClient(session: server.session, cacheDirectory: EnkaFixtures.temporaryDirectory())
            .boss(named: name)
        let combat = try #require(intel.combatOverview)
        #expect(combat.paragraphs.count == 1)
        #expect(combat.text ==
            "In combat, Scorched Horizon can utilize its extraordinary mastery of Ether to reconstruct itself multiple times, simulating the attack patterns and corresponding attributes of various Etheric Irregularities. Scorched Horizon will activate Gale Scorcher at specific moments to enhance its attacks, generating tornadoes on the battlefield to fight by its side. Meanwhile, Scorched Horizon will enter the Windswept state. If another Attribute Anomaly is inflicted it will trigger Vortex and render it Impaired.")
        #expect(combat.continuation == nil)

        let notes = try #require(intel.fieldNotes)
        #expect(notes.pullQuote.text == "Light descends before the agony.")
        #expect(notes.body.paragraphs.count == 9)
        #expect(notes.body.paragraphs.first?.text.hasPrefix("Uncontrollable Ether erupts like a solar corona.") == true)
        #expect(notes.closingQuote?.text ==
                "\"To think your original sin would lead me to new heights over a decade later... How ironic, you legacy of 'Helios'.\"")
        #expect(notes.attribution == "— An old man holding the Lead Scepter is reviewing the tournament's confidential reports")
        #expect(!notes.body.text.contains(notes.pullQuote.text))
        #expect(intel.overview.continuation?.paragraphs.count == 10)
    }

    private static func article(_ title: String, fixture: String) throws -> StubServer {
        let markup = try Fixture.text("Codex/\(fixture).wiki.txt")
        let data = try JSONSerialization.data(withJSONObject: [
            "query": ["pages": [["title": title, "revisions": [["*": markup]]]]],
        ])
        return StubServer { _ in .json(200, data) }
    }
}
