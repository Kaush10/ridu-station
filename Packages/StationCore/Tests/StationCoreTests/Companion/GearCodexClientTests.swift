import Foundation
import Testing
@testable import StationCore

struct GearCodexClientTests {
    @Test func engineUsesEnkaIdentityAndRendersEveryRefinement() async throws {
        let cache = EnkaFixtures.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: cache) }
        let server = StubServer { request in
            switch request.query("titles") {
            case "(Lunar)_Pleniluna":
                Self.article("(Lunar) Pleniluna", """
                {{W-Engine Infobox
                |id=12001
                |name=Fixture Wiki Name
                |effect_name=Practice Loop
                |effect=Gain {{Color|green|(var1)%}} [[Charge|charge]] for (var2) seconds.<br /><br />'''Repeat''' up to (var2) times.
                |eff_var1_u1=5
                |eff_var1_u2=7.5
                |eff_var1_u3=10
                |eff_var1_u4=12.5
                |eff_var1_u5=15
                |eff_var2_u1=2
                |eff_var2_u2=3
                |eff_var2_u3=4
                |eff_var2_u4=5
                |eff_var2_u5=6
                }}
                """)
            default: .json("{}", status: 404)
            }
        }
        let codex = GearCodexClient(cacheDirectory: cache, session: server.session)

        let entry = try #require(try await codex.wEngine(id: 12001))

        #expect(entry.id == 12001)
        #expect(entry.name == "[Lunar] Pleniluna")
        #expect(entry.rarity == .b)
        #expect(entry.iconURL?.host() == "enka.network")
        #expect(entry.passiveName == "Practice Loop")
        let variants = try WEngineRefinement.allCases.map { rank in try #require(entry.passives[rank]) }
        #expect(variants.map { $0.values[1] } == ["5", "7.5", "10", "12.5", "15"])
        #expect(variants.map { $0.values[2] } == ["2", "3", "4", "5", "6"])
        #expect(variants.map { $0.mechanic.paragraphs.map(\.text).joined(separator: " ") } == [
                "Gain 5% charge for 2 seconds. Repeat up to 2 times.",
                "Gain 7.5% charge for 3 seconds. Repeat up to 3 times.",
                "Gain 10% charge for 4 seconds. Repeat up to 4 times.",
                "Gain 12.5% charge for 5 seconds. Repeat up to 5 times.",
                "Gain 15% charge for 6 seconds. Repeat up to 6 times.",
            ])
        #expect(variants.first?.mechanic.paragraphs.count == 2)
    }

    @Test func discBonusesDomainAndIconSurviveAnOfflineRestart() async throws {
        let cache = EnkaFixtures.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: cache) }
        let clock = EnkaTestClock()
        let server = StubServer { request in
            switch request.query("titles") {
            case "Woodpecker_Electro":
                Self.article("Woodpecker Electro", """
                {{Drive Disc Infobox
                |id=31000
                |image=Drive Disc Synthetic Icon.png
                |2pcBonus=Add {{Color|green|8%}} [[Test Rate|test rate]].
                |4pcBonus='''Practice''' grants a stack.
                |source1=[[Training Range|Training Range]]
                }}
                """)
            case "File:Drive Disc Synthetic Icon.png":
                .json(#"{"query":{"pages":[{"title":"File:Drive Disc Synthetic Icon.png","imageinfo":[{"url":"https://images.example.invalid/disc.png"}]}]}}"#)
            default: .json("{}", status: 404)
            }
        }
        let codex = GearCodexClient(cacheDirectory: cache, session: server.session, now: { clock.now })
        let entry = try #require(try await codex.driveDiscSet(id: 31000))

        #expect(entry.name == "Woodpecker Electro")
        #expect(entry.twoPiece.text == "Add 8% test rate.")
        #expect(entry.twoPieceStat == StatAmount(.critRate, 8))
        #expect(entry.fourPiece.text == "Practice grants a stack.")
        #expect(entry.domain?.rawValue == "Training Range")
        #expect(entry.iconURL?.absoluteString == "https://images.example.invalid/disc.png")
        #expect(server.requests.count == 2)

        clock.advance(seconds: 7 * 86_400)
        let offline = StubServer { _ in .failure(.notConnectedToInternet) }
        let restarted = GearCodexClient(cacheDirectory: cache, session: offline.session, now: { clock.now })
        let saved = try #require(try await restarted.driveDiscSet(named: "Woodpecker Electro"))
        #expect(saved.twoPiece.text == "Add 8% test rate.")
        #expect(saved.fourPiece.text == "Practice grants a stack.")
        #expect(saved.domain?.rawValue == "Training Range")
        #expect(saved.iconURL?.absoluteString == "https://images.example.invalid/disc.png")
    }

    @Test func latestEnkaRowsAndBundledDiscFallbackRemainUsableWithoutWiki() async throws {
        let cache = EnkaFixtures.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: cache) }
        let server = StubServer { request in
            guard request.url.host() == "raw.githubusercontent.com",
                  let data = try? Fixture.data("Enka/tables-update/\(request.url.lastPathComponent)")
            else { return .failure(.notConnectedToInternet) }
            return .json(200, data)
        }
        let codex = GearCodexClient(cacheDirectory: cache, session: server.session)

        await codex.refreshIdentity()
        let engine = try #require(try await codex.wEngine(id: 19991))
        #expect(engine.name == "Fixture Engine")
        #expect(engine.rarity == .s)
        #expect(engine.passives.isEmpty)
        let newDisc = try #require(try await codex.driveDiscSet(id: 39900))
        #expect(newDisc.name == "Fixture Set")
        #expect(newDisc.twoPieceStat == StatAmount(.atkPercent, 10))
        #expect(newDisc.fourPiece.text.isEmpty)

        let bundledDisc = try #require(try await codex.driveDiscSet(id: 31000))
        #expect(bundledDisc.twoPiece.text.contains("8%"))
        #expect(bundledDisc.fourPiece.text.contains("9%"))
        #expect(bundledDisc.domain?.rawValue == "Tower and Cannon")
        #expect(try await codex.driveDiscSet(id: 1) == nil)
    }

    @Test func categoriesDiscoverWikiOnlyEntriesAndIncompleteRanksStayExplicit() async throws {
        let cache = EnkaFixtures.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: cache) }
        let server = StubServer { request in
            if let category = request.query("cmtitle") {
                switch category {
                case "Category:W-Engines":
                    return .json(#"{"query":{"categorymembers":[{"title":"Fixture Loop"}]}}"#)
                case "Category:Drive_Discs":
                    return .json(#"{"query":{"categorymembers":[{"title":"Fixture Record"}]}}"#)
                default: return .json("{}", status: 404)
                }
            }
            switch request.query("titles") {
            case "Fixture_Loop":
                return Self.article("Fixture Loop", """
                {{W-Engine Infobox|id=19876|effect=Add (var1) charges.|eff_var1_u1=3}}
                """)
            case "Fixture_Record":
                return Self.article("Fixture Record", "{{Drive Disc Infobox|id=39800|2pcBonus=Test bonus.}}")
            case "Woodpecker_Electro":
                return Self.article("Woodpecker Electro", "{{Drive Disc Infobox|id=39800|2pcBonus=Wrong item.}}")
            default:
                return Self.article("Overview", "{{Gear Navbox}}")
            }
        }
        let codex = GearCodexClient(cacheDirectory: cache, session: server.session)

        let engines = try await codex.wikiTitles(for: .wEngines)
        let discs = try await codex.wikiTitles(for: .driveDiscs)
        #expect(engines == ["Fixture Loop"])
        #expect(discs == ["Fixture Record"])
        let engine = try #require(try await codex.wEngine(named: "Fixture Loop"))
        #expect(engine.id == 19876)
        #expect(engine.passives[.r1]?.mechanic.text == "Add 3 charges.")
        #expect(engine.passives[.r5]?.mechanic.text == "Add ? charges.")
        #expect(engine.passives[.r5]?.values.isEmpty == true)
        let disc = try #require(try await codex.driveDiscSet(named: "Fixture Record"))
        #expect(disc.id == 39800)
        #expect(disc.twoPiece.text == "Test bonus.")
        #expect(disc.fourPiece.text.isEmpty)
        let bundled = try #require(try await codex.driveDiscSet(id: 31000))
        #expect(bundled.twoPiece.text.contains("8%"))
        #expect(try await codex.wEngine(named: "Overview") == nil)
    }

    @Test func equippedByUsesPreferredBuildsAndListsEachAgentOnce() async throws {
        let cache = EnkaFixtures.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: cache) }
        let offline = StubServer { _ in .failure(.notConnectedToInternet) }
        let codex = GearCodexClient(cacheDirectory: cache, session: offline.session)
        let engine = try #require(try await codex.wEngine(id: 12001))
        let set = try #require(try await codex.driveDiscSet(id: 31000))
        let weapon = EquippedEngine(id: 12001, rarity: .b, level: 30, modification: 3, refinement: 4)
        let discs = [
            try #require(DriveDisc(slot: .one, setID: 31000, rarity: .s, level: 0, main: .init(.flatHP, 1), subs: [])),
            try #require(DriveDisc(slot: .two, setID: 31000, rarity: .s, level: 0, main: .init(.flatATK, 1), subs: [])),
        ]
        let old = Date(timeIntervalSince1970: 0)
        var roster = AgentRoster()
        roster.recordBuild(try Self.build(10, source: .enka, engine: weapon, discs: discs), readAt: old)
        roster.recordBuild(try Self.build(10, source: .hoyolab), readAt: old + 1)
        roster.recordBuild(try Self.build(30, source: .enka, engine: weapon), readAt: old)
        roster.recordBuild(try Self.build(20, source: .hoyolab, engine: weapon, discs: discs), readAt: old)

        #expect(engine.equippedBy(in: roster) == [AgentID(20), AgentID(30)])
        #expect(set.equippedBy(in: roster) == [AgentID(20)])
        #expect(engine.equippedBy(in: AgentRoster()).isEmpty)
    }

    private static func article(_ title: String, _ markup: String) -> StubReply {
        let payload = ["query": ["pages": [["title": title, "revisions": [["*": markup]]]]]]
        return .json(200, try! JSONSerialization.data(withJSONObject: payload))
    }

    private static func build(_ id: Int, source: BuildSource, engine: EquippedEngine? = nil,
                              discs: [DriveDisc] = []) throws -> AgentBuild {
        try #require(AgentBuild(agentID: AgentID(id), source: source, level: 1, mindscape: 0,
                                engine: engine, discs: discs, skills: [:], stats: [:]))
    }
}
