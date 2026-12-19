import CryptoKit
import Foundation
import Testing
@testable import StationCore

struct GearCodexClientTests {
    @Test(arguments: [
        ("Deep Sea Visitor", 14119, "48-713", "9.6%-24%", "CRIT Rate", 48...713, 9.6...24.0, true),
        ("The Brimstone", 14104, "46-684", "12%-30%", "ATK", 46...684, 12.0...30.0, true),
        ("Rainforest Gourmet", 13003, "40-594", "30-75", "Anomaly Proficiency", 40...594, 30.0...75.0, false),
    ])
    func readsWikiEngineStatRanges(name: String, id: Int, base: String, advanced: String, stat: String,
                                  baseRange: ClosedRange<Int>, secondaryRange: ClosedRange<Double>,
                                  isPercent: Bool) async throws {
        let cache = EnkaFixtures.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: cache) }
        let server = StubServer { _ in
            Self.article(name, """
            {{W-Engine Infobox
            |id            = \(id)
            |name          = \(name)
            |base_stat     = \(base)
            |adv_stat      = \(advanced)
            |adv_stat_name = \(stat)
            }}
            """)
        }
        let entry = try #require(try await GearCodexClient(cacheDirectory: cache, session: server.session).wEngine(named: name))

        #expect(entry.baseATK == baseRange)
        #expect(entry.secondaryStat?.name == stat)
        #expect(entry.secondaryStat?.values == secondaryRange)
        #expect(entry.secondaryStat?.isPercent == isPercent)
    }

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
                |base_stat=32-475
                |adv_stat=8%-20%
                |adv_stat_name=ATK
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
        #expect(entry.baseATK == 32...475)
        #expect(entry.secondaryStat?.values == 8...20)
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

    @Test func aV1EngineCacheRetainsThePassiveAndItsOriginalTimestamp() async throws {
        let cache = EnkaFixtures.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: cache) }
        let details = cache.appending(path: "gear-details-v1", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: details, withIntermediateDirectories: true)
        let key = "https://zenless-zone-zero.fandom.com/api.php|W-Engines|(Lunar) Pleniluna|false"
        let name = SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
        let legacy = """
        {"fetchedAt":0,"value":{"id":12001,"name":"(Lunar) Pleniluna","content":{"engine":{"_0":"Full Moon","_1":[]}}}}
        """
        try Data(legacy.utf8).write(to: details.appending(path: "\(name).json"))
        let offline = StubServer { _ in .failure(.notConnectedToInternet) }
        let codex = GearCodexClient(cacheDirectory: cache, session: offline.session)
        let engine = try #require(try await codex.wEngine(id: 12001))

        #expect(engine.passiveName == "Full Moon")
        #expect(engine.baseATK == nil)
        #expect(engine.secondaryStat == nil)
        #expect(engine.savedAt == Date(timeIntervalSinceReferenceDate: 0))
    }

    @Test func anUnrecognizedWikiTemplateKeepsTheLastGoodDetailsAndTimestamp() async throws {
        let cache = EnkaFixtures.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: cache) }
        let clock = EnkaTestClock()
        let first = clock.now
        let original = StubServer { _ in
            Self.article("(Lunar) Pleniluna", "{{W-Engine Infobox|id=12001|base_stat=32-475}}")
        }
        let codex = GearCodexClient(cacheDirectory: cache, session: original.session, now: { clock.now })
        let saved = try #require(try await codex.wEngine(id: 12001))
        #expect(saved.baseATK == 32...475)

        clock.advance(seconds: 2 * 86_400)
        let changed = StubServer { _ in
            Self.article("(Lunar) Pleniluna", "{{Weapon Detail|id=12001|attack=32-475}}")
        }
        let restarted = GearCodexClient(cacheDirectory: cache, session: changed.session, now: { clock.now })
        let fallback = try #require(try await restarted.wEngine(id: 12001))
        #expect(fallback.baseATK == 32...475)
        #expect(fallback.savedAt == first)
    }

    @Test func shiftedWikiInfoboxFieldsKeepTheLastGoodDetailsAndTimestamp() async throws {
        let cache = EnkaFixtures.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: cache) }
        let clock = EnkaTestClock()
        let first = clock.now
        let original = StubServer { request in
            switch request.query("titles") {
            case "(Lunar)_Pleniluna":
                Self.article("(Lunar) Pleniluna", "{{W-Engine Infobox|id=12001|base_stat=32-475}}")
            case "Woodpecker_Electro":
                Self.article("Woodpecker Electro", "{{Drive Disc Infobox|id=31000|2pcBonus=Add 8%.|source1=Training Range}}")
            default:
                .json("{}", status: 404)
            }
        }
        let codex = GearCodexClient(cacheDirectory: cache, session: original.session, now: { clock.now })
        let savedEngine = try #require(try await codex.wEngine(id: 12001))
        let savedDisc = try #require(try await codex.driveDiscSet(id: 31000))
        #expect(savedEngine.baseATK == 32...475)
        #expect(savedDisc.domain?.rawValue == "Training Range")

        clock.advance(seconds: 2 * 86_400)
        let shifted = StubServer { request in
            switch request.query("titles") {
            case "(Lunar)_Pleniluna":
                Self.article("(Lunar) Pleniluna", "{{W-Engine Infobox|id=12001|attack=32-475}}")
            case "Woodpecker_Electro":
                Self.article("Woodpecker Electro", "{{Drive Disc Infobox|id=31000|two_piece=Add 8%.}}")
            default:
                .json("{}", status: 404)
            }
        }
        let restarted = GearCodexClient(cacheDirectory: cache, session: shifted.session, now: { clock.now })
        let fallbackEngine = try #require(try await restarted.wEngine(id: 12001))
        let fallbackDisc = try #require(try await restarted.driveDiscSet(id: 31000))
        #expect(fallbackEngine.baseATK == 32...475)
        #expect(fallbackEngine.savedAt == first)
        #expect(fallbackDisc.twoPiece.text == "Add 8%.")
        #expect(fallbackDisc.domain?.rawValue == "Training Range")
        #expect(fallbackDisc.savedAt == first)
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
        let savedAt = clock.now

        #expect(entry.name == "Woodpecker Electro")
        #expect(entry.twoPiece.text == "Add 8% test rate.")
        #expect(entry.twoPieceStat == StatAmount(.critRate, 8))
        #expect(entry.fourPiece.text == "Practice grants a stack.")
        #expect(entry.domain?.rawValue == "Training Range")
        #expect(entry.iconURL?.absoluteString == "https://images.example.invalid/disc.png")
        #expect(entry.savedAt == savedAt)
        #expect(server.requests.count == 2)

        clock.advance(seconds: 7 * 86_400)
        let offline = StubServer { _ in .failure(.notConnectedToInternet) }
        let restarted = GearCodexClient(cacheDirectory: cache, session: offline.session, now: { clock.now })
        let saved = try #require(try await restarted.driveDiscSet(named: "Woodpecker Electro"))
        #expect(saved.twoPiece.text == "Add 8% test rate.")
        #expect(saved.fourPiece.text == "Practice grants a stack.")
        #expect(saved.domain?.rawValue == "Training Range")
        #expect(saved.iconURL?.absoluteString == "https://images.example.invalid/disc.png")
        #expect(saved.savedAt == savedAt)
    }

    @Test func monsterDuetRewardsMatchBothWikiDiscSourcesAndTheOfflineCatalog() async throws {
        let cache = EnkaFixtures.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: cache) }
        let stage = """
        {{Challenge Infobox
        |title = Monster Duet
        |rewards = Branch & Blade Song!S;Astral Voice!S;Branch & Blade Song!A;Astral Voice!A;Branch & Blade Song!B;Astral Voice!B;Ether Plating Agent;Crystallized Plating Agent;Denny
        }}
        """
        let box = try #require(WikiTemplateParser.templates(in: stage, named: "Challenge Infobox").first)
        let domain = DiscSet.CleanupDomain(rawValue: try #require(box["title"]))
        let rewards = try #require(box["rewards"]).components(separatedBy: ";")
            .filter { $0.hasSuffix("!S") }.map { String($0.dropLast(2)) }
        let catalog = PublicCatalog.bundled
        let sets = catalog.discSets(in: domain)
        #expect(rewards == ["Branch & Blade Song", "Astral Voice"])
        #expect(sets.map(\.name) == rewards)
        #expect(catalog.partner(of: 32700)?.id == 32800)
        #expect(catalog.partner(of: 32800)?.id == 32700)
        let server = StubServer { request in
            switch request.query("titles") {
            case "Branch_&_Blade_Song":
                Self.article("Branch & Blade Song", "{{Drive Disc Infobox|id=32700|source1=Monster Duet}}")
            case "Astral_Voice":
                Self.article("Astral Voice", "{{Drive Disc Infobox|id=32800|source1=Monster Duet}}")
            default: .failure(.unsupportedURL)
            }
        }
        let codex = GearCodexClient(cacheDirectory: cache, session: server.session)
        for set in sets {
            let entry = try #require(try await codex.driveDiscSet(id: set.id))
            #expect(entry.domain == domain)
            #expect(entry.savedAt != nil)
        }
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
        #expect(engine.baseATK == nil)
        #expect(engine.secondaryStat == nil)
        #expect(engine.savedAt == nil)
        let newDisc = try #require(try await codex.driveDiscSet(id: 39900))
        #expect(newDisc.name == "Fixture Set")
        #expect(newDisc.twoPieceStat == StatAmount(.atkPercent, 10))
        #expect(newDisc.fourPiece.text.isEmpty)

        let bundledDisc = try #require(try await codex.driveDiscSet(id: 31000))
        #expect(bundledDisc.twoPiece.text.contains("8%"))
        #expect(bundledDisc.fourPiece.text.contains("9%"))
        #expect(bundledDisc.domain?.rawValue == "Tower and Cannon")
        #expect(bundledDisc.savedAt == nil)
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
                {{W-Engine Infobox|id=19876|base_stat=600-40|adv_stat=9.6%-24|adv_stat_name=CRIT Rate|effect=Add (var1) charges.|eff_var1_u1=3}}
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
        #expect(engine.baseATK == nil)
        #expect(engine.secondaryStat == nil)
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

    @Test func cancellingLastIdentityRefreshWaiterCancelsUnderlyingRefreshAndAllowsRetry() async throws {
        let cache = EnkaFixtures.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: cache) }
        let server = ControlledServer()
        defer { server.unregister() }
        let codex = GearCodexClient(cacheDirectory: cache, session: server.session)

        let waiter = Task { await codex.refreshIdentity() }
        try await server.waitForRequests(1)

        waiter.cancel()
        await waiter.value
        try await server.waitForStops(1)
        #expect(server.stopCount >= 1)
        #expect(try await codex.wEngine(id: 19991) == nil)

        server.releaseAll { request in
            guard request.url.host() == "raw.githubusercontent.com",
                  let data = try? Fixture.data("Enka/tables-update/\(request.url.lastPathComponent)")
            else { return .failure(.notConnectedToInternet) }
            return .json(200, data)
        }

        await codex.refreshIdentity()
        let refreshed = try #require(try await codex.wEngine(id: 19991))
        #expect(refreshed.name == "Fixture Engine")
    }

    @Test func cancellingOneOfTwoIdentityRefreshWaitersKeepsRefreshRunningForSurvivor() async throws {
        let cache = EnkaFixtures.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: cache) }
        let server = ControlledServer()
        defer { server.unregister() }
        let codex = GearCodexClient(cacheDirectory: cache, session: server.session)

        let first = Task { await codex.refreshIdentity() }
        try await server.waitForRequests(1)

        let second = Task { await codex.refreshIdentity() }
        let deadline = ContinuousClock.now + .seconds(5)
        while await codex.activeRefreshWaiterCount < 2, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(await codex.activeRefreshWaiterCount == 2)
        #expect(server.requests.count == 1)

        first.cancel()
        await first.value
        #expect(await codex.activeRefreshWaiterCount == 1)
        #expect(server.stopCount == 0)
        #expect(server.pendingCount == 1)

        server.releaseAll { request in
            guard request.url.host() == "raw.githubusercontent.com",
                  let data = try? Fixture.data("Enka/tables-update/\(request.url.lastPathComponent)")
            else { return .failure(.notConnectedToInternet) }
            return .json(200, data)
        }

        await second.value
        let refreshed = try #require(try await codex.wEngine(id: 19991))
        #expect(refreshed.name == "Fixture Engine")
    }

    @Test func cancellingAllConcurrentIdentityRefreshWaitersCancelsUnderlyingRefresh() async throws {
        let cache = EnkaFixtures.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: cache) }
        let server = ControlledServer()
        defer { server.unregister() }
        let codex = GearCodexClient(cacheDirectory: cache, session: server.session)

        let first = Task { await codex.refreshIdentity() }
        try await server.waitForRequests(1)

        let second = Task { await codex.refreshIdentity() }
        let deadline = ContinuousClock.now + .seconds(5)
        while await codex.activeRefreshWaiterCount < 2, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(await codex.activeRefreshWaiterCount == 2)

        first.cancel()
        await first.value
        #expect(server.stopCount == 0)

        second.cancel()
        await second.value
        try await server.waitForStops(1)
        #expect(server.stopCount >= 1)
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
