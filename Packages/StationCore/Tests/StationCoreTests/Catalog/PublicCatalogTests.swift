import Foundation
import Testing
@testable import StationCore

struct PublicCatalogBundleTests {
    let catalog = PublicCatalog.bundled

    @Test func rejectsEquivalentCodesAfterRedemptionNormalization() {
        let codes = ["GIFT123", " gift123 "].map { CatalogSample.code($0, regions: ["prod_gf_us"]) }
        #expect(throws: CatalogError.invalid(.duplicateCode("GIFT123"))) {
            try PublicCatalog.decode(CatalogSample.json(codes: codes))
        }
    }

    @Test func codexListsKafkaOnlyInComing() {
        let kafka = AgentID(1651)
        let agents = catalog.codexAgents

        #expect(agents.coming.map(\.name) == ["Cecilia Lorei", "Hugie Hermond", "Kafka"])
        #expect(agents.coming.compactMap(\.agentID) == [kafka])
        #expect(agents.released.first { $0.id == AgentID(1011) }?.name == "Anby")
        #expect(!agents.released.contains { $0.id == kafka })
        #expect(catalog.agent(kafka)?.name == "Kafka")
    }

    @Test func codexMatchesComingAgentsWithoutAnIDByCatalogName() throws {
        let catalog = try PublicCatalog.decode(CatalogSample.json(
            agents: [CatalogSample.agent(1011, "Anby"), CatalogSample.agent(1651, "Kafka")],
            coming: [["name": "kafka"]]
        ))

        #expect(catalog.codexAgents.released.map(\.id) == [AgentID(1011)])
        #expect(catalog.codexAgents.coming.map(\.name) == ["kafka"])
    }

    @Test func everyBundledBossHasItsOwnHTTPSPortrait() throws {
        let portraits = try catalog.endgame.bosses.map { boss in
            let url = try #require(boss.portraitURL)
            #expect(url.scheme == "https")
            #expect(url.host() != nil)
            #expect(!url.path().isEmpty)
            return url
        }
        #expect(Set(portraits).count == portraits.count)
    }

    @Test func olderCatalogsUseBundledArtWithoutConflatingVariants() throws {
        let old = try PublicCatalog.decode(CatalogSample.json(endgame: [
            "bosses": [["name": "Kusarikku", "weaknesses": ["Fire"]]],
        ]))
        for (alias, name) in [("  INTEGRATED—Girtablullu ", "Integrated - Girtablullu"),
                              ("Typhon_Destroyer", "Autonomous Assault Unit - Typhon Destroyer"),
                              ("Etheric Other - Travis", "Etheric Other - Truvia"),
                              ("Phaethon of the Scorched Horizon", "Phaethon of the Scorched Horizon")] {
            let portrait = try #require(catalog.endgame.boss(named: name)?.portraitURL)
            #expect(old.bossPortrait(named: alias) == portrait)
        }
        #expect(old.bossPortrait(named: "Girtablullu") != old.bossPortrait(named: "Integrated - Girtablullu"))
        #expect(old.bossPortrait(named: "???") == nil)
        #expect(old.bossPortrait(named: "Unknown", recordedArt: URL(string: "/relative.png")) == nil)
    }

    @Test func coversEveryAgentInTheEnkaStoreWithItsSpecialtyAndAttribute() throws {
        struct EnkaAvatar: Decodable {
            let Rarity: Int
            let ProfessionType: String
            let ElementTypes: [String]
        }
        let enka = try JSONDecoder().decode([String: EnkaAvatar].self,
                                            from: Fixture.data("Catalog/enka-avatars-2026-12-04.json"))
        let baseAttribute = ["Physics": "Physical", "Fire": "Fire", "Ice": "Ice", "Elec": "Electric", "Ether": "Ether",
                             "Wind": "Wind", "Lumen": "Lumiflux"]
        #expect(enka.count == 65)
        #expect(Set(catalog.agents.map(\.id.rawValue)) == Set(enka.keys.compactMap(Int.init)))
        for (key, avatar) in enka {
            let agent = try #require(catalog.agent(AgentID(Int(key)!)))
            #expect(agent.specialty.rawValue == avatar.ProfessionType, "\(agent.name)")
            #expect(agent.rarity == (avatar.Rarity == 4 ? .s : .a), "\(agent.name)")
            let base = avatar.ElementTypes.compactMap { baseAttribute[$0] }
            #expect(base == [agent.attribute.rawValue], "\(agent.name)")
        }
    }

    @Test func agentsKeepSubAttributeFactionAndPortraitReferences() throws {
        let miyabi = try #require(catalog.agent(AgentID(1091)))
        #expect(miyabi.name == "Miyabi")
        #expect(miyabi.fullName == "Hoshimi Miyabi")
        #expect(miyabi.attribute == .ice)
        #expect(miyabi.subAttribute?.rawValue == "Frost")
        #expect(miyabi.faction == "Hollow Special Operations Section 6")
        #expect(miyabi.portrait.absoluteString == "https://enka.network/ui/zzz/IconRole13.png")
        #expect(catalog.agent(AgentID(1611))?.specialty == .armorer)
        #expect(catalog.agent(AgentID(1581))?.attribute.rawValue == "Lumiflux")
        #expect(catalog.agent(AgentID(1011))?.subAttribute == nil)
    }

    @Test func findsAgentsByShortOrFullName() {
        #expect(catalog.agent(named: "Pulchra Fellini")?.id == AgentID(1351))
        #expect(catalog.agent(named: "miyabi")?.id == AgentID(1091))
        #expect(catalog.agent(named: "Sunbringer")?.id == AgentID(1601))
        #expect(catalog.agent(named: "Nobody") == nil)
    }

    @Test func everyDiscSetSharesItsRoutineCleanupDomainWithExactlyOnePartner() throws {
        #expect(catalog.discSets.count == 32)
        for set in catalog.discSets {
            let partner = try #require(catalog.partner(of: set.id), "\(set.name)")
            #expect(partner.routineCleanup == set.routineCleanup)
            #expect(catalog.partner(of: partner.id)?.id == set.id)
        }
        #expect(catalog.partner(of: 31600)?.name == "Chaotic Metal")
        #expect(catalog.partner(of: 31000)?.name == "Soul Rock")
        #expect(catalog.partner(of: 99999) == nil)
    }

    @Test func twoPieceStatsAgreeWithTheirText() throws {
        #expect(catalog.discSet(31000)?.twoPiece.stat == StatAmount(.critRate, 8))
        #expect(catalog.discSet(31300)?.twoPiece.stat == StatAmount(.anomalyProficiency, 30))
        #expect(catalog.discSet(31900)?.twoPiece.stat == nil)
        for set in catalog.discSets {
            guard let stat = set.twoPiece.stat else { continue }
            #expect(set.twoPiece.text.contains(String(format: "%g", stat.value)), "\(set.name)")
        }
    }

    @Test func bangboosAndComingAgentsAreListed() throws {
        #expect(catalog.bangboos.count >= 43)
        let penguinboo = try #require(catalog.bangboos.first { $0.id == 53001 })
        #expect(penguinboo.name == "Penguinboo")
        #expect(penguinboo.rarity == .a)
        #expect(penguinboo.attribute == .ice)
        let kafka = try #require(catalog.coming.first { $0.name == "Kafka" })
        #expect(kafka.agentID == AgentID(1651))
        #expect(catalog.agent(AgentID(1651))?.name == "Kafka")
    }

    @Test func standardPoolNamesTheSixStandardAgentsAndTheirSignatures() throws {
        #expect(catalog.standardPool.agents.map { catalog.agent($0)?.name } == [
            "Nekomata", "Soldier 11", "Koleda", "Lycaon", "Grace", "Rina",
        ])
        #expect(catalog.standardPool.wEngines.map { catalog.wEngine($0)?.signatureAgent }
            == catalog.standardPool.agents)
        #expect(catalog.signatureWEngine(of: AgentID(1161))?.name == "Blazing Laurel")
        #expect(catalog.signatureWEngine(of: AgentID(1091))?.name == "Hailstorm Shrine")
        #expect(catalog.signatureWEngine(of: AgentID(9_999)) == nil)
        #expect(try PublicCatalog.decode(CatalogSample.json()).standardPool == .none)
    }

    @Test func roundTripsThroughItsOwnJSON() throws {
        let data = try CatalogJSON.encoder.encode(catalog)
        #expect(try PublicCatalog.decode(data) == catalog)
    }
}

struct PublicCatalogValidationTests {
    @Test func decodesTheSchemaItWrites() throws {
        let catalog = try PublicCatalog.decode(CatalogSample.json())
        #expect(catalog.generatedAt == ISO8601DateFormatter().date(from: "2030-01-01T00:00:00Z"))
        #expect(catalog.agents.map(\.name) == ["Miyabi"])
        #expect(catalog.partner(of: 32300)?.id == 31600)
    }

    @Test func readsTheEndgameTableWhenItIsThere() throws {
        #expect(try PublicCatalog.decode(CatalogSample.json()).endgame == .none)

        let catalog = try PublicCatalog.decode(CatalogSample.json(endgame: [
            "bosses": [["name": "Dead End Butcher", "weaknesses": ["Ice"]],
                       ["name": "Corrupted Overlord Pompey", "shortName": "Pompey", "weaknesses": ["Fire"]]],
            "assaultLineups": [
                ["opens": "2026-12-07T09:00:00Z", "closes": "2026-12-19T09:00:00Z", "bosses": ["Dead End Butcher"]],
                ["opens": "2026-11-21T09:00:00Z", "closes": "2026-12-05T09:00:00Z", "bosses": ["Typhon Destroyer"]],
            ],
            "shiyuWindows": [["opens": "2026-11-27T09:00:00Z", "closes": "2026-12-11T08:59:59Z"]],
        ]))
        #expect(catalog.endgame.boss(named: "dead end butcher")?.weaknesses == [.ice])
        #expect(catalog.endgame.boss(named: "Typhon Destroyer") == nil)
        #expect(catalog.endgame.boss(named: "Corrupted Overlord Pompey")?.shortName == "Pompey")
        let opens = try #require(ISO8601DateFormatter().date(from: "2026-11-21T09:00:00Z"))
        #expect(catalog.endgame.assaultLineup(opening: opens)?.bosses == ["Typhon Destroyer"])
        #expect(catalog.endgame.nextAssaultLineup(after: opens)?.bosses == ["Dead End Butcher"])
        #expect(catalog.endgame.shiyuWindows.map(\.closes) == [ISO8601DateFormatter().date(from: "2026-12-11T08:59:59Z")])
        #expect(try PublicCatalog.decode(CatalogJSON.encoder.encode(catalog)) == catalog)
        #expect(try PublicCatalog.decode(CatalogSample.json(endgame: ["bosses": []])).endgame == .none)
    }

    @Test func rejectsAnotherSchemaVersion() {
        #expect(throws: CatalogError.unsupportedSchema(2)) {
            try PublicCatalog.decode(CatalogSample.json(schemaVersion: 2))
        }
    }

    @Test func rejectsDuplicates() {
        #expect(throws: CatalogError.invalid(.duplicateAgent(AgentID(1091)))) {
            try PublicCatalog.decode(CatalogSample.json(agents: [CatalogSample.agent(1091, "Miyabi"),
                                                                 CatalogSample.agent(1091, "Miyabi again")]))
        }
        #expect(throws: CatalogError.invalid(.duplicateCode("ZENLESSGIFT"))) {
            try PublicCatalog.decode(CatalogSample.json(codes: [CatalogSample.code("ZENLESSGIFT", regions: ["prod_gf_us"]),
                                                                CatalogSample.code("ZENLESSGIFT", regions: ["prod_gf_eu"])]))
        }
    }

    @Test func rejectsADiscSetWithoutAPartner() {
        let lonely = DiscSet.CleanupDomain(rawValue: "Attendant and Bodyguard")
        #expect(throws: CatalogError.invalid(.unpairedCleanupDomain(lonely))) {
            try PublicCatalog.decode(CatalogSample.json(discSets: [
                CatalogSample.discSet(31600, domain: "Monster and Weirdo"),
                CatalogSample.discSet(32300, domain: "Monster and Weirdo"),
                CatalogSample.discSet(34300, domain: "Attendant and Bodyguard"),
            ]))
        }
    }

    @Test func rejectsAComingAgentThatPointsNowhere() {
        #expect(throws: CatalogError.invalid(.unknownComingAgent(AgentID(1651)))) {
            try PublicCatalog.decode(CatalogSample.json(coming: [["name": "Kafka", "agentID": 1651]]))
        }
    }

    @Test func rejectsJSONThatIsNotACatalog() {
        #expect(throws: CatalogError.malformed) { try PublicCatalog.decode(Data(#"{"agents": 3}"#.utf8)) }
        #expect(throws: CatalogError.malformed) { try PublicCatalog.decode(Data("<html>".utf8)) }
    }

    @Test func redeemableCodesFollowRegionAndExpiry() throws {
        let catalog = try PublicCatalog.decode(CatalogSample.json(codes: [
            CatalogSample.code("ZZZ34SUNBRINGER", regions: ["prod_gf_us", "prod_gf_eu"]),
            CatalogSample.code("AGENTVRELEASE34", regions: ["prod_gf_eu"]),
            CatalogSample.code("LIVESTREAM", regions: ["prod_gf_us"], expires: "2026-12-04T14:00:00Z"),
            CatalogSample.code("LASTCALL", regions: ["prod_gf_us"], expires: "2026-12-04T15:00:00Z"),
        ]))
        #expect(catalog.redeemableCodes(on: .america, at: CatalogSample.fixtureNow).map(\.code)
            == ["ZZZ34SUNBRINGER", "LASTCALL"])
        #expect(catalog.redeemableCodes(on: .europe, at: CatalogSample.fixtureNow).map(\.code)
            == ["ZZZ34SUNBRINGER", "AGENTVRELEASE34"])
    }

    @Test func shiyuWindowFallsBackToBiWeeklyFridayFourAMServerTime() throws {
        let americaNow = try #require(ISO8601DateFormatter().date(from: "2026-12-04T14:41:00Z"))
        let americaWindow = CatalogEndgame.none.shiyuWindow(at: americaNow, on: .america)
        #expect(americaWindow.opens == ISO8601DateFormatter().date(from: "2026-11-27T09:00:00Z"))
        #expect(americaWindow.closes == ISO8601DateFormatter().date(from: "2026-12-11T08:59:59Z"))

        let asiaBeforeReset = try #require(ISO8601DateFormatter().date(from: "2026-12-10T19:59:00Z"))
        let asiaBefore = CatalogEndgame.none.shiyuWindow(at: asiaBeforeReset, on: .asia)
        #expect(asiaBefore.opens == ISO8601DateFormatter().date(from: "2026-11-26T20:00:00Z"))
        #expect(asiaBefore.closes == ISO8601DateFormatter().date(from: "2026-12-10T19:59:59Z"))

        let asiaAtReset = try #require(ISO8601DateFormatter().date(from: "2026-12-10T20:00:00Z"))
        let asiaAfter = CatalogEndgame.none.shiyuWindow(at: asiaAtReset, on: .asia)
        #expect(asiaAfter.opens == ISO8601DateFormatter().date(from: "2026-12-10T20:00:00Z"))
        #expect(asiaAfter.closes == ISO8601DateFormatter().date(from: "2026-12-24T19:59:59Z"))

        let explicit = CatalogEndgame.Window(opens: americaNow.addingTimeInterval(-3600),
                                             closes: americaNow.addingTimeInterval(3600))
        let custom = CatalogEndgame(bosses: [], assaultLineups: [], shiyuWindows: [explicit])
        #expect(custom.shiyuWindow(at: americaNow, on: .america) == explicit)
    }
}
