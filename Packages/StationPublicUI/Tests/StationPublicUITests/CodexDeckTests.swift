import Foundation
import StationCore
import SwiftUI
import Testing
@testable import StationPublicUI

struct CodexDeckTests {
    private let now = america(12, 4, 9, 41)

    @Test func emptyDossierPreservesTheDisplayProportion() {
        let content: CGFloat = 110
        let layout = StationGlyphLayout()
        let original = layout.displayHeight(content: content, available: 242)
        let expanded = layout.displayHeight(content: content, available: 363)
        #expect(original == 94)
        #expect(expanded == original * 1.5)
        #expect(layout.displayHeight(content: 200, available: 120) == original)
    }

    @MainActor @Test func emptyDossierUsesSpareHeightAndKeepsItsMinimumOnShortScreens() {
        for kind in [BossDossierEmpty.Kind.cycle, .runs] {
            let panel = BossDossierEmpty(kind: kind, title: "No saved runs",
                                         message: "Refresh Endgame after your first fight to see your score and team.",
                                         actionTitle: "View Boss Intel", action: {})
            func height(_ proposal: CGFloat?) -> CGFloat {
                let renderer = ImageRenderer(content: panel)
                renderer.proposedSize = ProposedViewSize(width: 288, height: proposal)
                var height: CGFloat = 0
                renderer.render { size, _ in height = size.height }
                return height
            }
            let natural = height(nil)
            #expect(natural > 94)
            #expect(height(120) >= natural)
            #expect(height(460) == 460)
        }
    }

    private func inputs() async throws -> PublicInputs {
        let station = try await openScene(.codex)
        await station.readAgents()
        return station.inputs
    }

    private func deck(_ category: CodexCategory, text: String = "", tokens: [CodexSearchToken] = [],
                      sort: String? = nil, group: String? = nil, equippedOnly: Bool = false,
                      inputs: PublicInputs? = nil) async throws -> CodexDeck {
        let inputs = if let inputs { inputs } else { try await self.inputs() }
        let board = CodexBoard(inputs)
        let surface = CodexSearchSurface(engine: CodexSearchEngine(inputs))
        let query = CodexSearchQuery(category: category.searchCategory, text: text, tokens: tokens)
        let matches = CodexDeck.matches(query, surface: surface, board: board)
        return CodexDeck.make(board, query: query, matches: matches, sort: sort ?? CodexDeck.defaultSort(category),
                              group: group, equippedOnly: equippedOnly, now: now)
    }

    @Test func searchOpensItemsOutsideTheVisibleFilters() async throws {
        let inputs = try await inputs()
        let board = CodexBoard(inputs)
        let engine = try #require(board.wEngines.first { $0.equippedCount == 0 && $0.rarity == .s })
        let equipped = try await deck(.wEngines, equippedOnly: true, inputs: inputs)
        let aRank = try await deck(.wEngines, tokens: [.rank(.a)], inputs: inputs)
        let target = CodexDeckTarget.route(.wEngine(id: engine.id, name: engine.name))
        #expect(!equipped.targets.values.contains(target))
        #expect(!aRank.targets.values.contains(target))
        #expect(board.searchTarget("engine-\(engine.id)") == target)
        let owned = try #require(board.agents.first { $0.owned != nil })
        #expect(board.searchTarget("agent-\(owned.id.rawValue)") == .build(owned.id))
    }

    @Test func inspectingABuildPrefersThatAgentsCopyOfASharedEngine() async throws {
        let station = try await openScene(.agents)
        await station.readAgents()
        let catalog = WEngineInspectBoard(station.inputs, id: 13115, name: "Kaboom the Cannon")
        let build = WEngineInspectBoard(station.inputs, id: 13115, name: "Kaboom the Cannon", wearer: AgentID(1411))
        #expect(catalog.wearers.first?.id == AgentID(1151))
        #expect(build.wearers.first?.id == AgentID(1411))
        #expect(Set(catalog.wearers) == Set(build.wearers))
    }

    @Test func engineSpecialtyCoverKeepsTheCatalogTotal() async throws {
        let selected = try await deck(.wEngines, tokens: [.specialty(.rupture)])
        #expect(selected.cover.kicker == "W-ENGINES · RUPTURE")
        #expect(selected.cover.figure == 9)
        #expect(selected.cover.unit == "of 106")
    }

    private func outline(_ deck: CodexDeck) -> [String] {
        deck.sections.map { "\($0.title) \($0.count)".trimmingCharacters(in: .whitespaces) }
    }

    private func card(_ name: String, in deck: CodexDeck) throws -> DeckCard {
        try #require(deck.sections.flatMap(\.cards).first { $0.name == name })
    }

    @Test func bossesLeadWithThisCycleAsARailInStageOrderThenTheCatalog() async throws {
        let deck = try await deck(.bosses)

        #expect(deck.kind == .bosses)
        #expect(outline(deck) == ["This cycle 5", "Catalog 21"])
        #expect(deck.readout == "26 BOSSES · 5 THIS CYCLE")
        let cycle = deck.sections[0]
        #expect(cycle.form == .rail)
        #expect(cycle.trailing == .stageBuffs(icons: [nil, nil, nil]))
        #expect(cycle.cards.map(\.name) == ["Corrupted Overlord Pompey", "Dead End Butcher", "Typhon Destroyer",
                                            "Clockwork Sentinel", "Unknown Corruption Complex"])
        #expect(cycle.cards.map(\.tile.meta.text) == ["Stage 1 · ★ 3", "Stage 2 · ★ 2", "Stage 3 · ★ 1", "Adversity", "Bonus"])
        #expect(cycle.cards.map(\.row.sub) == [.plain("Trial 1 · Lv 70 · ★ 3"), .plain("Trial 2 · Lv 70 · ★ 2"),
                                               .plain("Trial 3 · Lv 70 · ★ 1"), .plain("Adversity · Lv 75"),
                                               .plain("Bonus · Lv 70 · all RES 0%")])
        #expect(cycle.cards[4].row.lanes == [.dash, .dash])
        #expect(deck.sections[1].form == .grid(columns: 3))
        #expect(deck.sections[1].cards.map(\.name).prefix(3) == ["Vesper", "Truvia", "Girtablullu"])
        #expect(deck.targets["boss-notorious - pompey"] == .route(.bossDossier(bossName: "Corrupted Overlord Pompey")))
    }

    @Test func bossCardsKeepOneNameEachInEveryListAndSortByIt() async throws {
        let names = try await deck(.bosses, sort: "name").sections.flatMap(\.cards).map(\.name)
        #expect(Set(names).count == 26)
        #expect(names.filter { $0.hasPrefix("Integrated") } == ["Integrated Girtablullu", "Integrated Horizon"])
        #expect(names.contains("Notorious Butcher"))

        let searched = try await deck(.bosses, text: "Notorious - Dead End")
        #expect(searched.sections.flatMap(\.cards).map(\.name) == ["Notorious Butcher"])
    }

    @Test func theBossCoverCountsDownToTheCycleEndAndSumsItsRuns() async throws {
        let deck = try await deck(.bosses)

        #expect(deck.cover == CodexCover(kicker: "BOSSES · CYCLE + CATALOG", figure: 26, unit: "bosses",
                                         sideLabel: "THIS CYCLE · 5", sideValue: "Nov 21 – Dec 5",
                                         well: .init(lead: "ENDS SAT 04:00 · 18H 19M", trail: "★6 · 14,920")))
    }

    @Test func withNoLiveCycleThisCycleIsHiddenAndTheCatalogComesFirst() async throws {
        var inputs = try await inputs()
        inputs.companion.currentAssaultBrief = nil
        let deck = try await deck(.bosses, inputs: inputs)

        #expect(outline(deck) == ["Catalog 26"])
        #expect(deck.readout == "26 BOSSES")
        #expect(deck.cover.sideLabel == nil)
        #expect(deck.sections[0].trailing == nil)
    }

    @Test func wEnginesPutYoursFirstThenTheCatalogByRank() async throws {
        let deck = try await deck(.wEngines)

        #expect(outline(deck) == ["On your agents 25", "Catalog · S-rank 37", "Catalog · A-rank 28", "Catalog · B-rank 16"])
        #expect(deck.readout == "106 W-ENGINES · 25 YOURS")
        #expect(deck.cover == CodexCover(kicker: "W-ENGINES · ALL RANKS", figure: 106, unit: "W-Engines",
                                         sideLabel: "ON YOUR AGENTS", sideValue: "25 of 106",
                                         well: .init(lead: "S 52 · A 38 · B 16", trail: "WORN BY 26 AGENTS")))
        #expect(try card("Qingming Birdcage", in: deck).tile.meta == .yours("On Yixuan · R2"))
        #expect(try card("Kraken's Cradle", in: deck).tile.meta == .catalog("713 · HP 30%"))
        let replica = try card("Starlight Engine Replica", in: deck)
        #expect(replica.row.lanes == [.figure("624"), .stat("25%", "ATK"), .chip(.a)])
        #expect(replica.row.sub == .icons([CodexArtwork.icon(for: .attack)], "Attack"))
        #expect(try card("Unfettered Game Ball", in: deck).row.lanes[1] == .stat("50%", "En. Regen"))
    }

    @Test @MainActor func everyWEngineSecondStatStaysInsideItsLane() async throws {
        let deck = try await deck(.wEngines)
        let lane = DeckKind.wEngines.lanes[1]
        let stats = deck.sections.flatMap(\.cards).map { $0.row.lanes[1] }

        #expect(lane.width == 60)
        #expect(stats.count == 106)
        #expect(stats.contains(.stat("90", "Anomaly Prof.")))
        #expect(stats.contains(.stat("30%", "Anomaly Mast.")))
        for stat in stats {
            #expect(laidOutWidth(stat, in: lane) <= lane.width, "\(stat)")
        }
    }

    @Test @MainActor func aDriveDiscTwoPieceNameKeepsItsSizeAndRunsIntoTheName() {
        let lane = DeckKind.driveDiscs.lanes[0]

        #expect(laidOutWidth(.stat("+15%", "Basic ATK DMG"), in: lane) > lane.width)
    }

    @Test func longSecondStatNamesReadPapersShortForms() {
        #expect(DeckFormat.shortStat("Energy Regen") == "En. Regen")
        #expect(DeckFormat.shortStat("Anomaly Proficiency") == "Anomaly Prof.")
        #expect(DeckFormat.shortStat("Anomaly Mastery") == "Anomaly Mast.")
        #expect(DeckFormat.shortStat("CRIT Rate") == "CRIT Rate")
    }

    @MainActor private func laidOutWidth(_ value: DeckLaneValue, in lane: DeckLane) -> CGFloat {
        let renderer = ImageRenderer(content: DeckLaneView(value: value, lane: lane))
        renderer.proposedSize = ProposedViewSize(width: lane.width, height: nil)
        renderer.scale = 3
        return CGFloat(renderer.cgImage?.width ?? 0) / renderer.scale
    }

    @Test func wEnginesSortedByNameKeepOneCatalogAndEquippedOnlyDropsIt() async throws {
        #expect(outline(try await deck(.wEngines, sort: "name")) == ["On your agents 25", "Catalog 81"])
        #expect(outline(try await deck(.wEngines, equippedOnly: true)) == ["On your agents 25"])
        #expect(outline(try await deck(.wEngines, group: "none")) == ["W-Engines 106"])
    }

    @Test func aTokenSearchKeepsTheSectionOrderAndReadsItsMatches() async throws {
        let deck = try await deck(.wEngines, tokens: [.specialty(Specialty(rawValue: "Rupture")), .rank(.s)])

        #expect(outline(deck) == ["On your agents 1", "Catalog 3"])
        #expect(deck.readout == "4 MATCHES · W-ENGINES")
        #expect(deck.sections[0].cards.map(\.name) == ["Qingming Birdcage"])
        #expect(deck.sections[1].cards.map(\.name) == ["Kraken's Cradle", "Starlight Rider Faceplate", "Wrathful Vajra"])
        #expect(deck.sections[1].cards.map(\.tile.meta.text) == ["713 · HP 30%", "713 · HP 30%", "713 · HP 30%"])
    }

    @Test func aTextSearchNamesOneMatch() async throws {
        let deck = try await deck(.bosses, text: "Pompey")

        #expect(outline(deck) == ["This cycle 1"])
        #expect(deck.readout == "1 MATCH · BOSSES")
    }

    @Test func discSetsGroupByDomainMostWornFirstTwoAcross() async throws {
        let deck = try await deck(.driveDiscs)

        #expect(deck.sections.count == 16)
        #expect(deck.sections.prefix(3).map(\.title) == ["Monster Duet", "Iron Law and Outlaws", "Words and Weapons"])
        #expect(deck.sections.prefix(3).map(\.trailing) == [.note("9 on agents"), .note("7 on agents"), .note("7 on agents")])
        #expect(deck.sections.allSatisfy { $0.form == .grid(columns: 2) && $0.count.isEmpty })
        #expect(deck.sections.prefix(3).map { $0.cards.map(\.name) } == [
            ["Astral Voice", "Branch & Blade Song"], ["Moonlight Lullaby", "Dawn's Bloom"],
            ["King of the Summit", "Yunkui Tales"],
        ])
        #expect(deck.readout == "32 DISC SETS · 15 IN USE")
        #expect(deck.cover.well == .init(lead: "TOP · MOONLIGHT ×7", trail: "16 DOMAINS"))
        #expect(deck.cover.sideValue == "15 of 32")
    }

    @Test func aDiscTileSaysWhoWearsItAndItsShortTwoPiece() async throws {
        let loaded = try await inputs()
        let deck = try await deck(.driveDiscs, inputs: loaded)

        let astral = try card("Astral Voice", in: deck)
        #expect(astral.tile.meta == .yours("On 5 agents"))
        #expect(astral.row.sub == .lamp("On 5 agents"))
        #expect(astral.tile.detail == "2pc ATK +10%")
        let roster = try #require(loaded.roster)
        let pieces = roster.preferredBuilds.map { build in build.discs.count { $0.setID == 32800 } }
        #expect(pieces.filter { $0 > 0 }.sorted() == [1, 2, 4, 4, 4])
        let detail = DriveDiscInspectBoard(loaded, id: 32800, name: "Astral Voice")
        #expect(detail.wearers.map(\.pieces) == [4, 4, 4, 2])
        #expect(PublicLink(path: "codex?sheet=driveDisc&id=32800&name=Astral+Voice")?.codexSheet
            == .driveDisc(id: 32800, name: "Astral Voice"))
        let bloom = try card("Dawn's Bloom", in: deck)
        #expect(bloom.tile.meta == DeckMeta(text: "Not in use", lead: .hollowLamp, isDim: true))
        #expect(bloom.tile.detail == "2pc Basic ATK DMG +15%")
        #expect(bloom.row.sub == .hollowLamp("Not in use"))
        #expect(try card("King of the Summit", in: deck).tile.detail == "2pc Daze +6%")
        #expect(try card("Moonlight Lullaby", in: deck).row.lanes == [.stat("+20%", "Energy Regen")])
    }

    @Test func bangboosPutYoursFirstByLevelThenRankThenName() async throws {
        let deck = try await deck(.bangboos)

        #expect(deck.kind == .codexBangboos)
        #expect(outline(deck) == ["Yours 14", "Catalog 29"])
        #expect(deck.sections[0].icon == .lamp)
        #expect(deck.sections[0].cards.prefix(7).map(\.name)
            == ["Luckyboo", "Paperboo", "Penguinboo", "Butler", "Sumoboo", "Amillion", "Electroboo"])
        #expect(deck.sections[0].cards.prefix(3).map(\.tile.meta.text) == ["Lv 60 · R3", "Lv 60 · R4", "Lv 60 · R5"])
        #expect(deck.readout == "43 BANGBOOS · 14 YOURS")
        #expect(deck.cover.well == .init(lead: "S 22 · A 21", trail: "TOP · LV 60 ×3"))
        #expect(try card("Amillion", in: deck).row.sub == .icons([CodexArtwork.icon(forFaction: "Cunning Hares")], "Cunning Hares"))
        #expect(try card("Luckyboo", in: deck).row.sub == .icons([CodexArtwork.icon(for: .physical)], "Physical"))
    }

    @Test func agentsReadYoursThenNotYoursYetThenComingWithKafkaOnce() async throws {
        let deck = try await deck(.agents)

        #expect(outline(deck) == ["Yours 36", "Not yours yet 28", "Coming 3"])
        #expect(deck.sections[0].cards.prefix(6).map(\.name)
            == ["Astra Yao", "Claret", "Dialyn", "Evelyn", "\u{4a}ane", "Ju Fufu"])
        #expect(deck.sections[0].cards[4].tile.meta == .yours("Lv 60 · M1"))
        #expect(deck.sections[2].cards.map(\.name) == ["Kafka", "Cecilia Lorei", "Hugie Hermond"])
        #expect(deck.sections.flatMap(\.cards).count { $0.name == "Kafka" } == 1)
        let cecilia = deck.sections[2].cards[1]
        #expect(cecilia.art == .monogram("CL", label: "NO ART YET"))
        #expect(cecilia.row.lanes.first == .word("Coming"))
        #expect(deck.readout == "65 AGENTS · 36 YOURS")
        #expect(deck.cover.well == .init(lead: "S 52 · A 13", trail: "3 COMING"))
        #expect(deck.targets["codex-agent-1261"] == .build(AgentID(1261)))
        #expect(deck.targets["codex-coming-Kafka"] == .route(.agentKit(name: "Kafka")))
    }

    @Test func switchingCategoryClearsTheTokensAndKeepsTheText() {
        let navigation = PublicNavigation()
        navigation.codexSearch.selectCategory(.wEngines)
        navigation.codexSearch.text = "star"
        navigation.codexSearch.setTokens([.rank(.s)])

        navigation.codexSearch.selectCategory(CodexCategory.bosses.searchCategory)

        #expect(CodexCategory(navigation.codexSearch.category) == .bosses)
        #expect(navigation.codexSearch.tokens.isEmpty)
        #expect(navigation.codexSearch.text == "star")
        #expect(CodexCategory.allCases.map(\.listScope.rawValue) == ["bosses", "wEngines", "driveDiscs", "bangboos", "agents"])
    }
}
