import Foundation
import StationCore
import Testing

struct SearchTests {
    private let catalog = PublicCatalog.bundled

    @Test func fireFilterLeadsMatchingAgentsAndUsesTheSuppliedRosterCount() throws {
        let agents = try agents([1041, 1091, 1171])
        let result = AgentSearchEngine.search(.init(text: "fi"), in: agents)

        #expect(result.filterSuggestions.first == .attribute(.fire))
        #expect(result.matches.map(\.name) == ["Burnice", "Soldier 11"])
        let selected = AgentSearchEngine.search(.init(text: "fi", tokens: [.attribute(.fire)]), in: agents)
        #expect(selected.matches.map(\.name) == ["Burnice", "Soldier 11"])
        #expect(result.countLabel == "2 of 3")
        #expect(result.recovery == nil)
    }

    @Test func agentRecoveryReplacesExactlyOneTokenOrClearsTheText() throws {
        let agents = try agents([1261, 1091, 1171, 1041])
        let tokens: [AgentSearchToken] = [.attribute(.fire), .specialty(.anomaly)]
        var query = AgentSearchQuery(text: "ja", tokens: tokens)
        let result = AgentSearchEngine.search(query, in: agents)
        let recovery = try #require(result.recovery)
        let nearMiss = try #require(recovery.nearMiss)
        let tokenMatch = try #require(recovery.tokenMatch)

        #expect(recovery.title == "No Fire Anomaly agent named “ja”")
        #expect(nearMiss.item.id == AgentID(1261))
        #expect(nearMiss.action.label == "Use Physical")
        #expect(tokenMatch.item.name == "Burnice")
        #expect(tokenMatch.action.label == "Clear “ja”")
        #expect(recovery.actions.map(\.label) == ["Clear filters", "Search all 4 for “ja”"])

        query.apply(nearMiss.action)
        #expect(query.tokens == [.attribute(.physical), .specialty(.anomaly)])
        #expect(AgentSearchEngine.search(query, in: agents).matches.map(\.id) == [AgentID(1261)])

        query = .init(text: "ja", tokens: tokens)
        query.apply(tokenMatch.action)
        #expect(query.tokens == tokens)
        #expect(AgentSearchEngine.search(query, in: agents).matches.map(\.name) == ["Burnice"])
    }

    @Test func filteredAgentNamesDoNotCountBuiltAsAName() throws {
        let agents = try agents([1321, 1391, 1171])
        let owned = agents.filter { $0.name != "Burnice" }
        let fire: AgentSearchToken = .attribute(.fire)
        let query = AgentSearchQuery(text: "bu", tokens: [fire])
        let built: Set<AgentID> = [AgentID(1321), AgentID(1391)]
        let result = AgentSearchEngine.search(query, in: owned, builtAgentIDs: built)

        #expect(result.countLabel == "0 of 2")
        #expect(result.filterSuggestions == [.built])
        #expect(result.recovery?.title == "No Fire agent named “bu”")
        #expect(result.recovery?.tokenMatchCount == 2)
        #expect(AgentSearchEngine.search(query, in: agents, builtAgentIDs: built).matches.map(\.name) == ["Burnice"])
        #expect(AgentSearchEngine.search(.init(text: "bu"), in: owned, builtAgentIDs: built).matches.map(\.name)
            == ["Evelyn", "Ju Fufu"])
    }

    @Test func nearMissSkipsBetterTextMatchesThatFailTwoTokens() throws {
        let agents = try agents([1381, 1301, 1171, 1041])
        let query = AgentSearchQuery(text: "so", tokens: [.attribute(.fire), .specialty(.anomaly)])
        let result = AgentSearchEngine.search(query, in: agents)

        #expect(result.recovery?.nearMiss?.item.name == "Soldier 11")
        #expect(result.recovery?.nearMiss?.action.label == "Use Attack")
        #expect(result.recovery?.tokenMatch?.item.name == "Burnice")
    }

    @Test func agentTextMatchesNamesSubAttributesRankSpecialtyAndBuiltStatus() throws {
        let agents = try agents([1091, 1131, 1171, 1261])
        func search(_ text: String) -> [AgentID] {
            AgentSearchEngine.search(.init(text: text), in: agents, builtAgentIDs: [AgentID(1131)]).matches.map(\.id)
        }

        #expect(search(" HoSh ") == [AgentID(1091)])
        #expect(search("doe") == [AgentID(1261)])
        #expect(search("abi") == [AgentID(1091)])
        #expect(search("Support") == [AgentID(1131)])
        #expect(search("A") == [AgentID(1131), AgentID(1171), AgentID(1261), AgentID(1091)])
        #expect(search("built") == [AgentID(1131)])
        let frost = AgentSearchEngine.search(.init(text: "fro", tokens: [.attribute(.ice)]), in: agents)
        #expect(frost.matches.map(\.id) == [AgentID(1091)])
        #expect(AgentSearchEngine.search(.init(text: "fro"), in: agents).filterSuggestions.first == .attribute(.ice))
        let built = AgentSearchEngine.search(.init(tokens: [.built]), in: agents, builtAgentIDs: [AgentID(1131)])
        #expect(built.matches.map(\.id) == [AgentID(1131)])
    }

    @Test func prefixRangeUsesTheOriginalStringIndices() throws {
        let name = "E\u{301}lan"
        let range = try #require(SearchText.matchedPrefixRange(in: name, query: "éL"))
        #expect(name[range] == "Él")
        #expect(SearchText.matchedPrefixRange(in: name, query: "lan") == nil)
        #expect(SearchText.matchedPrefixRange(in: name, query: "") == nil)
    }

    @Test func emptyTitlesUseTheSurfaceAndQuery() throws {
        let agents = try agents([1091])
        var textOnly = AgentSearchQuery(text: "x")
        let names = try #require(AgentSearchEngine.search(textOnly, in: agents).recovery)
        #expect(names.title == "No agent named “x”")
        #expect(names.actions.map(\.label) == ["Search all 1"])
        textOnly.apply(try #require(names.actions.first))
        #expect(textOnly.text == "")
        #expect(AgentSearchEngine.search(textOnly, in: agents).matches.map(\.name) == ["Miyabi"])

        let filters = AgentSearchEngine.search(.init(tokens: [.attribute(.fire), .specialty(.anomaly)]), in: agents)
        #expect(filters.recovery?.title == "No Fire Anomaly agents")
        #expect(filters.recovery?.actions.map(\.label) == ["Clear filters"])

        let bangboos = catalog.bangboos.filter { $0.id == 53001 }
        let empty = AgentSearchEngine.searchBangboos(.init(text: "peng", tokens: [.attribute(.fire)]), in: bangboos)
        #expect(empty.recovery?.title == "No Fire Bangboo named “peng”")
        #expect(empty.recovery?.nearMiss?.item.name == "Penguinboo")
        #expect(empty.recovery?.nearMiss?.action.label == "Use Ice")
        let withoutText = AgentSearchEngine.searchBangboos(.init(tokens: [.attribute(.fire)]), in: bangboos)
        #expect(withoutText.recovery?.title == "No Fire Bangboos")
    }

    @Test func iceWeaknessLeadsBothArtBackedAndNoArtBossesAndKeepsTheStoryMask() throws {
        let engine = try codex()
        let ice = engine.search(.init(category: .bosses, text: "ic"))
        let bosses = ice.matches.compactMap { item -> CodexSearchBoss? in
            if case let .boss(boss) = item { return boss }
            return nil
        }
        let butcher = try #require(bosses.first { $0.name == "Dead End Butcher" })
        let sentinel = try #require(bosses.first { $0.name == "Clockwork Sentinel" })

        #expect(ice.filterSuggestions == [.weakness(.ice)])
        #expect(ice.matches.map(\.name) == ["Clockwork Sentinel", "Dead End Butcher"])
        let frost = engine.search(.init(category: .bosses, text: "fro"))
        #expect(frost.filterSuggestions == [.weakness(.ice)])
        #expect(frost.matches.map(\.name) == ["Clockwork Sentinel", "Dead End Butcher"])
        #expect(engine.search(.init(category: .bosses, text: "enforcer")).matches.map(\.name) == ["Abyssal Enforcer"])
        #expect(engine.search(.init(category: .bosses, text: "ph")).matches.first?.name == "Phaethon of the Scorched Horizon")
        #expect(butcher.portraitURL != nil)
        #expect(butcher.stageSubtitle == "Trial 2 · Lv 70")
        #expect(sentinel.portraitURL == nil)
        #expect(sentinel.stageSubtitle == "Adversity · Lv 75")
        #expect(sentinel.phaseOneResistances[.ice] == -20)
        #expect(sentinel.phaseOneResistances[.wind] == nil)
        #expect(bosses.filter { $0.name == "Clockwork Sentinel" }.count == 1)
        #expect(engine.search(.init(category: .bosses, text: "???")).matches.map(\.name) == ["???", "Newborn Chain - ???"])
    }

    @Test func bossWithoutCycleDataHasNoStageOrLevel() throws {
        let result = CodexSearchEngine(catalog: catalog).search(.init(category: .bosses, text: "Typhon Destroyer"))
        guard case let .boss(boss) = try #require(result.matches.first) else {
            Issue.record("Expected a boss row")
            return
        }
        #expect(boss.name == "Autonomous Assault Unit - Typhon Destroyer")
        #expect(boss.stageLabel == nil)
        #expect(boss.level == nil)
    }

    @Test func switchingCodexCategoryClearsEvenTokensSharedByBothCategories() {
        var query = CodexSearchQuery(category: .agents, text: "attack", tokens: [.specialty(.attack), .weakness(.ice)])
        #expect(query.tokens == [.specialty(.attack)])
        query.selectCategory(.agents)
        #expect(query.tokens == [.specialty(.attack)])
        query.selectCategory(.wEngines)
        #expect(query.tokens.isEmpty)
        #expect(query.text == "attack")
        query.setTokens([.attribute(.ice), .rank(.s), .rank(.s)])
        #expect(query.tokens == [.rank(.s)])
    }

    @Test(arguments: [
        (CodexSearchCategory.bosses, "Clockwork", CodexSearchToken.resists(.fire), "Clockwork Sentinel", "Use Physical resistance"),
        (.wEngines, "pleniluna", .rank(.s), "[Lunar] Pleniluna", "Use B"),
        (.driveDiscs, "woodpecker", .domain("Fist and Gun"), "Woodpecker Electro", "Use Tower and Cannon"),
        (.bangboos, "penguin", .attribute(.fire), "Penguinboo", "Use Ice"),
        (.agents, "miyabi", .specialty(.attack), "Miyabi", "Use Anomaly"),
    ])
    func codexRecoveryWorksEndToEndInEveryCategory(
        category: CodexSearchCategory, text: String, token: CodexSearchToken, expectedName: String, expectedFix: String
    ) throws {
        let engine = try codex()
        var query = CodexSearchQuery(category: category, text: text, tokens: [token])
        let result = engine.search(query)
        let recovery = try #require(result.recovery)
        let nearMiss = try #require(recovery.nearMiss)
        #expect(result.matches.isEmpty)
        #expect(nearMiss.item.name == expectedName)
        #expect(nearMiss.action.label == expectedFix)
        #expect(recovery.actions.first == .clearFilters)
        let searchAll = try #require(recovery.actions.last)
        #expect(searchAll.label == "Search all \(result.totalCount) for “\(text)”")

        query.apply(nearMiss.action)
        #expect(engine.search(query).matches.map(\.name) == [expectedName])

        query = .init(category: category, text: text, tokens: [token])
        query.apply(searchAll)
        #expect(query.text == text)
        #expect(query.tokens.isEmpty)
        #expect(engine.search(query).matches.map(\.name) == [expectedName])

        query = .init(category: category, text: text, tokens: [token])
        query.apply(try #require(recovery.actions.first))
        let all = engine.search(query)
        #expect(query.category == category)
        #expect(query.text.isEmpty)
        #expect(query.tokens.isEmpty)
        #expect(all.matches.count == result.totalCount)

        query = .init(category: category, text: text, tokens: [token])
        query.apply(.searchAll(result.totalCount))
        #expect(engine.search(query).matches.count == result.totalCount)
    }

    private func agents(_ ids: [Int]) throws -> [CatalogAgent] {
        try ids.map { id in try #require(catalog.agent(AgentID(id))) }
    }

    private func codex() throws -> CodexSearchEngine {
        let decoder = JSONDecoder()
        let sentinel = try decoder.decode(BossIntel.self, from: Data("""
        {
          "name": "Clockwork Sentinel", "wikiTitle": "Sentinel Prototype",
          "weaknesses": ["Ice"], "resistances": ["Physical"],
          "phases": [
            {"phase": 1, "elementalResistances": ["Ice", -20]},
            {"phase": 2, "elementalResistances": ["Ice", 15, "Wind", -25]}
          ],
          "overview": {"paragraphs": []}
        }
        """.utf8))
        func stage(_ name: String, weakness: String, mode: String = "trial", level: Int = 70) throws
            -> DeadlyAssaultStageBrief {
            try decoder.decode(DeadlyAssaultStageBrief.self, from: Data("""
            {
              "mode": "\(mode)", "bossName": "\(name)", "enemyLevel": \(level),
              "weaknesses": ["\(weakness)"], "resistances": [], "targetScores": [],
              "stageMechanic": {"paragraphs": []}, "performanceRule": {"paragraphs": []}
            }
            """.utf8))
        }
        let stages = try [
            stage("???", weakness: "Fire"), stage("Dead End Butcher", weakness: "Ice"),
            stage("Newborn Chain - ???", weakness: "Fire"),
            stage("Clockwork Sentinel", weakness: "Ice", mode: "adversity", level: 75),
        ]
        let endgame = CatalogEndgame(bosses: [
            try #require(catalog.endgame.boss(named: "Dead End Butcher")),
            .init(name: "Typhon Destroyer", weaknesses: [.electric]),
            .init(name: "Dullahan", weaknesses: [.physical]),
            .init(name: "Abyssal Enforcer", weaknesses: [.ice]),
            .init(name: "Phaethon of the Scorched Horizon", weaknesses: [.wind]),
        ], assaultLineups: [], shiyuWindows: [])
        let fixture = try PublicCatalog(generatedAt: catalog.generatedAt, agents: catalog.agents, wEngines: catalog.wEngines,
                                        bangboos: catalog.bangboos, discSets: catalog.discSets, coming: [], codes: [],
                                        endgame: endgame)
        return CodexSearchEngine(catalog: fixture, bossStages: stages, bossIntel: [sentinel])
    }
}
