import Foundation
@testable import StationCore
import Synchronization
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

    @Test func mediaWikiCategoryMembersBoundsPagesAndConsecutiveEmptyContinuations() async throws {
        // Rotating unique cursors with empty pages stop after maxConsecutiveEmptyCategoryPages.
        let emptyCounter = Mutex(0)
        let emptyServer = StubServer { _ in
            let page = emptyCounter.withLock { value -> Int in
                value += 1
                return value
            }
            let body: [String: Any] = [
                "query": ["categorymembers": [[String: String]]()],
                "continue": ["cmcontinue": "empty-cursor-\(page)"],
            ]
            return .json(200, try! JSONSerialization.data(withJSONObject: body))
        }
        let emptyClient = MediaWikiClient(session: emptyServer.session, apiURL: MediaWikiClient.apiURL, retryPolicy: .none)
        let emptyResult = try await emptyClient.categoryMembers("Category:EmptySpin", limit: 100)
        #expect(emptyResult.isEmpty)
        #expect(emptyServer.requests.count == MediaWikiClient.maxConsecutiveEmptyCategoryPages)

        // A single empty page recovers when followed by members, then two consecutive empty pages stop.
        let mixedCounter = Mutex(0)
        let mixedServer = StubServer { _ in
            let page = mixedCounter.withLock { value -> Int in
                value += 1
                return value
            }
            let members: [[String: String]] = switch page {
            case 1: [["title": "Stage A"]]
            case 3: [["title": "Stage B"]]
            default: []
            }
            let body: [String: Any] = [
                "query": ["categorymembers": members],
                "continue": ["cmcontinue": "mixed-\(page)"],
            ]
            return .json(200, try! JSONSerialization.data(withJSONObject: body))
        }
        let mixedClient = MediaWikiClient(session: mixedServer.session, apiURL: MediaWikiClient.apiURL, retryPolicy: .none)
        let mixedResult = try await mixedClient.categoryMembers("Category:Mixed", limit: 100)
        #expect(mixedResult == ["Stage A", "Stage B"])
        #expect(mixedServer.requests.count == 5)

        // Unbounded non-empty pagination stops at maxCategoryPages.
        let endlessCounter = Mutex(0)
        let endlessServer = StubServer { _ in
            let page = endlessCounter.withLock { value -> Int in
                value += 1
                return value
            }
            let body: [String: Any] = [
                "query": ["categorymembers": [["title": "Entry \(page)"]]],
                "continue": ["cmcontinue": "endless-\(page)"],
            ]
            return .json(200, try! JSONSerialization.data(withJSONObject: body))
        }
        let endlessClient = MediaWikiClient(session: endlessServer.session, apiURL: MediaWikiClient.apiURL, retryPolicy: .none)
        let endlessResult = try await endlessClient.categoryMembers("Category:Endless", limit: 500)
        #expect(endlessResult.count == MediaWikiClient.maxCategoryPages)
        #expect(endlessResult.first == "Entry 1")
        #expect(endlessResult.last == "Entry \(MediaWikiClient.maxCategoryPages)")
        #expect(endlessServer.requests.count == MediaWikiClient.maxCategoryPages)
    }

    @Test func mediaWikiImageURLParsesSingleLineMultiLineAndCaseInsensitiveGalleries() async throws {
        let server = StubServer { request in
            let queried = request.query("titles")?.replacingOccurrences(of: "_", with: " ") ?? ""
            let slug = queried.replacingOccurrences(of: "File:", with: "")
                .replacingOccurrences(of: " ", with: "-")
            let body: [String: Any] = [
                "query": [
                    "pages": [[
                        "title": queried,
                        "imageinfo": [["url": "https://images.example.test/\(slug)"]],
                    ]],
                ],
            ]
            return .json(200, try! JSONSerialization.data(withJSONObject: body))
        }
        let client = MediaWikiClient(session: server.session, apiURL: MediaWikiClient.apiURL, retryPolicy: .none)

        let singleLine = try await client.imageURL("<gallery>File:Example.png</gallery>")
        #expect(singleLine?.absoluteString == "https://images.example.test/Example.png")

        let upperWithAttrs = try await client.imageURL(#"<GALLERY widths="200">Hero_Icon.png|Portrait</GALLERY>"#)
        #expect(upperWithAttrs?.absoluteString == "https://images.example.test/Hero-Icon.png")

        let multiLineMixed = try await client.imageURL("""
        <Gallery caption="Art">

          Enemy_Boss.png|Portrait
          Enemy_Boss_Alt.png|Alt
        </Gallery >
        """)
        #expect(multiLineMixed?.absoluteString == "https://images.example.test/Enemy-Boss.png")

        let requestCountBeforeEmpty = server.requests.count
        #expect(try await client.imageURL("<gallery></gallery>") == nil)
        #expect(try await client.imageURL("<GALLERY>\n  \n</GALLERY>") == nil)
        #expect(try await client.imageURL("<gallery/>") == nil)
        #expect(server.requests.count == requestCountBeforeEmpty)
    }

    @Test func skillScalingRespectsWordAndGraphemeBoundariesAcrossSpans() {
        let mechanic = StructuredMechanic(paragraphs: [.init(spans: [
            .init(text: "ATK:X% · 攻撃力X", style: .plain),
            .init(text: "% + ", style: .highlighted),
            .init(text: "X%\u{FE0F} / X%", style: .plain),
        ])])
        let resolved = mechanic.resolvingPercentages(level: 1, values: [1: "DMG: 15%"])
        #expect(resolved.text == "ATK:X% · 攻撃力15% + X%\u{FE0F} / 15%")
        #expect(resolved.spans.map(\.kind) == [.plain, .variable, .keyword, .plain, .variable])
    }

    @Test func skillScalingRejectsNonFiniteNumbersAndPreservesFinitePercentages() {
        let mechanic = WikiTemplateParser.structured("Deals X% Ether DMG.")

        for nonFinite in ["NaN%", "nan%", "Infinity%", "-Infinity%", "inf%", "+inf%"] {
            let single = mechanic.resolvingPercentages(level: 1, values: [1: "DMG: \(nonFinite)"])
            #expect(single.text == "Deals X% Ether DMG.")
        }

        let mixedValues = [1: "DMG: 15%", 2: "DMG: NaN%"]
        #expect(mechanic.resolvingPercentages(level: nil, values: mixedValues).text == "Deals X% Ether DMG.")
        #expect(mechanic.resolvingPercentages(level: 1, values: mixedValues).text == "Deals 15% Ether DMG.")

        let finiteValues = [1: "DMG: 15%", 2: "DMG: 25.5%"]
        #expect(mechanic.resolvingPercentages(level: nil, values: finiteValues).text == "Deals 15–25.5% Ether DMG.")
    }

    private static func article(_ title: String, fixture: String) throws -> StubServer {
        let markup = try Fixture.text("Codex/\(fixture).wiki.txt")
        let data = try JSONSerialization.data(withJSONObject: [
            "query": ["pages": [["title": title, "revisions": [["*": markup]]]]],
        ])
        return StubServer { _ in .json(200, data) }
    }
}
