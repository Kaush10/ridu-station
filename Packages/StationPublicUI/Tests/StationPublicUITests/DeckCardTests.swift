import Foundation
import StationCore
import StationDesignKit
import SwiftUI
import Testing
@testable import StationPublicUI

@MainActor
struct DeckCardTests {
    private let art = URL(string: "https://example.test/art.png")

    private func agent(level: Int = 60, mindscape: Int = 0, sub: CatalogAgent.SubAttribute? = nil,
                       rarity: Rarity? = .s) -> AgentsBoard.Agent {
        AgentsBoard.Agent(id: AgentID(rawValue: 1091), name: "Miyabi", fullName: "Hoshimi Miyabi", rarity: rarity,
                          attribute: .ice, subAttribute: sub, specialty: .anomaly, level: level, mindscape: mindscape,
                          art: art, face: nil, build: nil, grade: nil, isStarred: false, changedAt: nil,
                          preferredFourPiece: [])
    }

    private func boss(_ name: String, shortName: String? = nil, weaknesses: [Attribute] = [.fire, .ether], art: URL? = nil,
                      cycle: Bool = false, adversity: Bool = false, stage: Int? = nil, level: Int? = nil,
                      stars: Int? = nil) -> CodexBoard.BossRow {
        CodexBoard.BossRow(id: name, name: name, shortName: shortName ?? name, art: art, faction: "Thren", tier: "Notorious",
                           weaknesses: weaknesses, resistances: [.ice],
                           resChips: [.init(attribute: .fire, percent: -20), .init(attribute: .ice, percent: 20)],
                           suggestedSpecialty: nil, stunDuration: nil, stunMultiplier: nil, isInCurrentCycle: cycle,
                           isAdversity: adversity, hasZeroResData: false, recordedRunsCount: 0, stageNumber: stage,
                           level: level, stars: stars, hp: nil)
    }

    private func wEngine(equipped: Int = 0, wearer: String? = nil, refinement: Int? = nil,
                         secondaryStat: WEngineCodexEntry.SecondaryStat? = nil) -> CodexBoard.WEngineRow {
        CodexBoard.WEngineRow(id: 1, name: "Deep Sea Visitor", rarity: .s, specialty: .attack, icon: art,
                              signatureAgentName: "Ellen", equippedCount: equipped, wearerName: wearer,
                              refinement: refinement, baseATK: 48...713, secondaryStat: secondaryStat)
    }

    private func disc(equipped: Int = 0, wearer: String? = nil) -> CodexBoard.DriveDiscRow {
        CodexBoard.DriveDiscRow(id: 31_000, name: "Woodpecker Electro", twoPieceText: "CRIT Rate +8%",
                                domainName: "Woodpecker", partnerName: nil, icon: nil, equippedCount: equipped,
                                wearerName: wearer)
    }

    private func nameFrame(_ card: DeckCard) throws -> CGRect {
        var frame: CGRect?
        let tile = DeckTile(card: card, showsArt: false) { frame = $0 }
        let renderer = ImageRenderer(content: tile.frame(width: 118))
        renderer.render { size, _ in
            #expect(size == CGSize(width: 118, height: 178))
        }
        return try #require(frame)
    }

    @Test func sectionHeadingsReserveSpaceForTheTitleAndControls() {
        func height(_ section: DeckSection, chrome: DeckChrome, ledger: Bool = false) -> CGFloat {
            let header = DeckHeader(section: section, lanes: [], showsLanes: ledger, chrome: chrome)
            var height: CGFloat = 0
            ImageRenderer(content: header.frame(width: 320)).render { size, _ in height = size.height }
            return height
        }
        var section = DeckSection(id: "catalog", title: "Catalog", count: "29", icon: nil, cards: [])
        for chrome in [DeckChrome.agents, .codex, .kits, .showcase] {
            #expect(height(section, chrome: chrome) >= 24 + 2 * 14)
            #expect(height(section, chrome: chrome, ledger: true) >= 44)
        }
        section.trailing = .note("3 on agents")
        #expect(height(section, chrome: .codex) >= 52)
        section.trailing = .stageBuffs(icons: [])
        #expect(height(section, chrome: .codex) >= 44 + 2 * 8)
    }

    @Test(arguments: [false, true])
    func headerFadeTracksOverlapAndClearsForTheNextHeading(ledger: Bool) throws {
        let section = DeckSection(id: "cycle", title: "This cycle", count: "1", icon: nil,
                                  cards: [DeckCard(boss: boss("Vesper"))], form: .rail, trailing: .stageBuffs(icons: []))
        let bands = DeckBandCards.bands(in: section)
        let band = try #require(bands.first)
        let fade = DeckHeaderFades()
        let top = section.headerHeight(ledger: ledger) - (ledger ? 0 : DeckBand.lead)
        func strength(rise: CGFloat) -> CGFloat {
            let frame = CGRect(x: 0, y: top - rise, width: 390, height: 180)
            fade.update(band, frame: frame, section: section, ledger: ledger)
            return fade.strength(in: bands)
        }
        #expect(strength(rise: -20) == 0)
        #expect(strength(rise: 0) == 0)
        let partial = strength(rise: 10)
        #expect(partial > 0 && partial < 1)
        #expect(strength(rise: 80) == 1)
        #expect(strength(rise: 160) < 1)
        #expect(strength(rise: 180) == 0)
        #expect(strength(rise: 10) == partial)
        #expect(strength(rise: 0) == 0)
        #expect(fade.strength(in: []) == 0)
    }

    @Test func galleryNamesUseOnlyTheLinesTheyNeedAboveTheMetadata() throws {
        let short = try nameFrame(DeckCard(boss: boss("Vesper", weaknesses: [])))
        let wrapped = try nameFrame(DeckCard(boss: boss("Dead End Butcher", weaknesses: [])))
        let longest = try nameFrame(DeckCard(boss: boss("Phaethon of the Scorched Horizon", weaknesses: [])))
        #expect(short.minY > wrapped.minY)
        #expect(wrapped.minY > longest.minY)
        #expect(short.maxY == wrapped.maxY)
        #expect(wrapped.maxY == longest.maxY)
    }

    @Test func rankedGalleryNamesUseTheWholePlateAndOmitMissingMetadata() throws {
        func bangboo(_ name: String, level: Int? = 60) -> DeckCard {
            DeckCard(codexBangboo: .init(id: name, catalogID: nil, name: name, rarity: .s, attribute: nil,
                                         faction: nil, art: nil, ownedLevel: level, ownedRank: nil))
        }
        let short = try nameFrame(bangboo("Ariel"))
        let long = try nameFrame(bangboo("Sleepwalkerboo"))
        let alone = try nameFrame(bangboo("Ariel", level: nil))
        #expect(bangboo("Knightboo").rarity == .wellChip(.s))
        #expect(short.width == 90)
        for name in ["Excaliboo", "Knightboo", "Penguinboo", "Overtimeboo"] {
            let frame = try nameFrame(bangboo(name))
            #expect(frame == short)
        }
        #expect(long.width == short.width)
        #expect(long.height > short.height)
        #expect(alone.minY > short.minY)
    }

    @Test func bangbooTitlesKeepCompoundSuffixesIntact() {
        #expect(DeckFormat.bangbooTitle("Sleepwalkerboo") == "Sleepwalker\nboo")
        #expect(DeckFormat.bangbooTitle("Sleepwalkerboo", softBreak: true) == "Sleepwalker\u{200B}boo")
        #expect(DeckFormat.bangbooTitle("Butler") == "Butler")
        #expect(DeckFormat.bangbooTitle("Penguinboo") == "Penguinboo")
        #expect(DeckFormat.bangbooTitle("Agent Gulliver") == "Agent Gulliver")
    }

    @Test func longRosterNamesKeepTheSameRoomForArt() throws {
        func roster(_ name: String) -> DeckCard {
            DeckCard(bangboo: .init(id: 1, name: name, rarity: .s, level: 60, rank: 5, art: nil), catalog: nil)
        }
        let short = try nameFrame(roster("Ariel"))
        let long = try nameFrame(roster("Sleepwalkerboo"))
        #expect(long.width == 90)
        #expect(long.minY >= short.minY)
    }

    @Test func bossNamesDropTheirTitleButKeepMaskedNamesWhole() {
        #expect(DeckFormat.bossName("Notorious - Pompey") == "Pompey")
        #expect(DeckFormat.bossName("Newborn Chain - ???") == "Newborn Chain - ???")
        #expect(DeckFormat.bossName("Clockwork Sentinel") == "Clockwork Sentinel")
        #expect(DeckCard(boss: boss("Notorious - Pompey")).name == "Pompey")
        #expect(DeckCard(boss: boss("Newborn Chain - ???")).name == "Newborn Chain - ???")
    }

    @Test func noTwoBundledBossesShareADisplayName() throws {
        let bosses = CodexBoard(PublicInputs(now: america(12, 4, 9, 41))).bosses
        let names = DeckFormat.bossNames(bosses)
        func shown(_ name: String) throws -> String? { names[try #require(bosses.first { $0.name == name }).id] }

        #expect(try shown("Girtablullu") == "Girtablullu")
        #expect(try shown("Integrated - Girtablullu") == "Integrated Girtablullu")
        #expect(try shown("Dead End Butcher") == "Dead End Butcher")
        #expect(try shown("Notorious - Dead End Butcher") == "Notorious Butcher")
        #expect(try shown("Phaethon of the Scorched Horizon") == "Phaethon of the Scorched Horizon")
        #expect(try shown("Integrated - Phaethon of the Scorched Horizon") == "Integrated Horizon")
        #expect(try shown("Notorious - Pompey") == "Pompey")
        #expect(bosses.count == 25)
        #expect(Set(names.values).count == 25)
    }

    @Test func aSharedBossNameKeepsItsFamilyWhenTheShortNameIsTaken() {
        func shown(_ rows: [CodexBoard.BossRow]) -> [String?] {
            let names = DeckFormat.bossNames(rows)
            return rows.map { names[$0.id] }
        }
        #expect(shown([boss("Marionette"), boss("Notorious - Marionette", shortName: "Marionette")])
            == ["Marionette", "Notorious - Marionette"])
        #expect(shown([boss("Notorious - Hunter", shortName: "Hunter"), boss("Rewritten - Hunter", shortName: "Hunter")])
            == ["Notorious - Hunter", "Rewritten - Hunter"])
        #expect(shown([boss("Newborn Chain - ???", shortName: "Newborn Chain"), boss("Sacrifice - ???", shortName: "Sacrifice")])
            == ["Newborn Chain - ???", "Sacrifice - ???"])
    }

    @Test func aMissingLevelOrGradeReadsAsTheEnDash() {
        let card = DeckCard(agent: agent(level: 0))
        #expect(card.tile.meta.text == "– · M0")
        #expect(card.tile.grade == "–")
        #expect(card.row.lanes == [.figure("–"), .unit("M0"), .pips(filled: 0, of: 6), .grade(nil)])
        #expect(card.accessibilityLabel == "Miyabi, level –, M0, grade none")
    }

    @Test func eachKindCarriesItsRarityInItsOwnPlace() throws {
        let critRate = try JSONDecoder().decode(WEngineCodexEntry.SecondaryStat.self, from: Data(
            #"{"name": "CRIT Rate", "values": [9.6, 24], "isPercent": true}"#.utf8))
        let roster = DeckCard(agent: agent())
        #expect(roster.rarity == .edge(.s))
        #expect(roster.tile.isRoster)
        #expect(roster.tile.meta == .plain("60 · M0"))

        let engine = DeckCard(wEngine: wEngine(secondaryStat: critRate))
        #expect(engine.rarity == .wellChip(.s))
        #expect(engine.tile.meta == .catalog("713 · CRIT Rate 24%"))
        #expect(engine.row.lanes == [.figure("713"), .stat("24%", "CRIT Rate"), .chip(.s)])

        let codex = DeckCard(codexAgent: CodexBoard.AgentRow(
            id: AgentID(rawValue: 1091), name: "Miyabi", referenceName: "Miyabi", attribute: .ice, specialty: .anomaly,
            faction: nil, art: nil), rarity: .a, portrait: art, face: nil, owned: nil)
        #expect(codex.rarity == .edge(.a))
        #expect(!codex.tile.isRoster)
        #expect(codex.row.lanes == [.yours(nil), .chip(.a)])
    }

    @Test func discSetsShowNoMarkAndNoRarity() {
        let card = DeckCard(disc: disc(), face: art)
        #expect(card.mark == nil)
        #expect(card.rarity == .none)
        #expect(card.rarity.rank == nil)
        #expect(card.art == .discFace(art))
        #expect(card.row.lanes == [.stat("+8%", "CRIT Rate")])
    }

    @Test func theMarkIsTheBossFirstWeaknessOrTheAgentSubAttribute() throws {
        #expect(DeckCard(boss: boss("Notorious - Pompey")).mark == CodexArtwork.icon(for: .fire))
        #expect(DeckCard(boss: boss("Notorious - Pompey", weaknesses: [])).mark == nil)

        let frost = CatalogAgent.SubAttribute(rawValue: "Frost")
        let plain = try #require(CodexArtwork.icon(for: .ice))
        let sub = try #require(CodexArtwork.icon(for: .ice, subAttribute: frost))
        #expect(sub != plain)
        #expect(DeckCard(agent: agent(sub: frost)).mark == sub)
        #expect(DeckCard(agent: agent()).mark == plain)
    }

    @Test func aBossWithoutArtShowsItsInitialsAndBossesInTheCycleReadTheirStage() {
        let card = DeckCard(boss: boss("Notorious - Pompey", cycle: true, stage: 1, level: 70, stars: 3))
        #expect(card.tile.meta == .yours("Stage 1 · ★ 3"))
        #expect(card.row.sub == .plain("Trial 1 · Lv 70 · ★ 3"))
        #expect(card.tile.nameLines == 2)

        let adversity = DeckCard(boss: boss("Clockwork Sentinel", cycle: true, adversity: true, level: 75))
        #expect(adversity.art == .monogram("CS", label: "NO ART PUBLISHED"))
        #expect(adversity.tile.meta == .yours("Adversity"))
        #expect(adversity.row.sub == .plain("Adversity · Lv 75"))

        let catalog = DeckCard(boss: boss("Clockwork Sentinel", art: art))
        #expect(catalog.tile.meta == .catalog("Weak · Fire"))
        #expect(catalog.row.sub == .plain("Notorious"))
        #expect(DeckCard(boss: boss("Clockwork Sentinel", weaknesses: [])).tile.meta == .catalog("Notorious"))
    }

    @Test func gearWornByOneAgentNamesThemAndGearWornByMoreCountsThem() {
        let worn = DeckCard(wEngine: wEngine(equipped: 1, wearer: "Yixuan", refinement: 2))
        #expect(worn.tile.meta == .yours("On Yixuan · R2"))
        #expect(worn.row.sub == .lamp("On Yixuan · R2"))
        #expect(DeckCard(wEngine: wEngine(equipped: 3)).row.sub == .lamp("On 3 agents"))
        #expect(DeckCard(wEngine: wEngine()).row.sub == .icons([CodexArtwork.icon(for: .attack)], "Attack"))

        #expect(DeckCard(disc: disc(equipped: 1, wearer: "Yixuan"), face: nil).row.sub == .lamp("On Yixuan"))
        #expect(DeckCard(disc: disc(), face: nil).row.sub == .hollowLamp("Not in use"))
    }

    @Test func theCodexFixtureReadsThePaperStageAndWearerLines() async throws {
        let station = try await openScene(.codex)
        await station.readAgents()
        let board = CodexBoard(station.inputs)
        func boss(_ name: String) throws -> DeckCard { DeckCard(boss: try #require(board.bosses.first { $0.name == name })) }

        #expect(try boss("Corrupted Overlord Pompey").tile.meta == .yours("Stage 1 · ★ 3"))
        #expect(try boss("Corrupted Overlord Pompey").row.sub == .plain("Trial 1 · Lv 70 · ★ 3"))
        #expect(try boss("Dead End Butcher").tile.meta == .yours("Stage 2 · ★ 2"))
        #expect(try boss("Clockwork Sentinel").row.sub == .plain("Adversity · Lv 75"))
        let birdcage = DeckCard(wEngine: try #require(board.wEngines.first { $0.name == "Qingming Birdcage" }))
        #expect(birdcage.tile.meta == .yours("On Yixuan · R2"))
        #expect(birdcage.row.lanes.first == .figure("743"))
    }

    @Test func comingAgentsAreFlaggedDimAndDashed() {
        let coming = DeckCard(coming: AgentsBoard.Coming(name: "Hugie Hermond", rarity: .s, attribute: .fire, art: nil,
                                                         face: nil, opens: .now))
        #expect(coming.isComing)
        #expect(coming.tile.meta == DeckMeta(text: "Coming", lead: .none, isDim: true))
        #expect(coming.tile.grade == nil)
        #expect(coming.art == .monogram("HH", label: "NO ART YET"))
        #expect(coming.row.lanes == [.dash, .dash, .dash, .dash])
        #expect(!DeckCard(agent: agent()).isComing)
    }

    @Test func aRailWithACardInViewMorphsEveryCardAndAGridOnlyItsCardsInView() {
        let rail = DeckSection(id: "cycle", title: "This cycle", count: "3", icon: nil,
                               cards: ["Pompey", "Butcher", "Typhon"].map { DeckCard(boss: boss($0)) }, form: .rail)
        let hidden = DeckSection(id: "hidden", title: "Hidden", count: "1", icon: nil,
                                 cards: [DeckCard(boss: boss("Sentinel"))], form: .rail)
        let grid = DeckSection(id: "catalog", title: "Catalog", count: "2", icon: nil,
                               cards: ["Vesper", "Truvia"].map { DeckCard(boss: boss($0)) })

        let order = DeckMorph.order([rail, hidden, grid], visible: ["boss-Pompey", "boss-Vesper"])

        #expect(order == ["boss-Pompey": 0, "boss-Butcher": 1, "boss-Typhon": 2, "boss-Vesper": 3])
    }

    @Test func aDecksPlaceIsItsFirstBandInViewAndTheAnchorThatLandsItThere() {
        let catalog = DeckSection(id: "catalog", title: "Catalog", count: "6", icon: nil,
                                  cards: ["Vesper", "Truvia", "Girtablullu", "Marionette", "Typhon", "Pompey"]
                                      .map { DeckCard(boss: boss($0)) })
        let bands = DeckBandCards.bands(in: catalog)
        let marks = UnobservedScrollMarks()
        marks.viewport = 600
        marks.top = 900
        marks.bands = [bands[0].id: CGRect(x: 0, y: 800, width: 402, height: 200),
                       bands[1].id: CGRect(x: 0, y: 1000, width: 402, height: 200),
                       "another-deck": CGRect(x: 0, y: 910, width: 402, height: 200)]

        let reading = DeckPlace(id: bands[1].id, anchor: UnitPoint(x: 0.5, y: 0.25))
        #expect(marks.place(in: [catalog]) == reading)
        #expect(marks.bandToReveal(in: [catalog], ledger: false) { $0.name == "Pompey" } == nil)
        #expect(marks.bandToReveal(in: [catalog], ledger: false) { $0.name == "Vesper" } == bands[0].id)
        #expect(marks.anchor(in: [catalog]) == nil)
        marks.pinned.insert(catalog.id)
        #expect(marks.anchor(in: [catalog]) == reading)
        marks.bands.removeAll()
        #expect(marks.anchor(in: [catalog]) == DeckPlace(id: catalog.id, anchor: .top))
        #expect(UnobservedScrollMarks().place(in: [catalog]) == nil)
    }

    @Test func aLayoutSwitchKeepsTheNextBandWhenThePinnedSectionIsLeaving() {
        let first = DeckSection(id: "yours", title: "Yours", count: "1", icon: nil, cards: [DeckCard(boss: boss("Vesper"))])
        let next = DeckSection(id: "catalog", title: "Catalog", count: "1", icon: nil, cards: [DeckCard(boss: boss("Pompey"))])
        let marks = UnobservedScrollMarks()
        marks.pinned.insert(first.id)
        marks.viewport = 600
        marks.bands[DeckBandCards.bands(in: first)[0].id] = CGRect(x: 0, y: -80, width: 390, height: 200)
        let visible = DeckBandCards.bands(in: next)[0].id
        marks.bands[visible] = CGRect(x: 0, y: 160, width: 390, height: 200)
        #expect(marks.anchor(in: [first, next]) == DeckPlace(id: visible, anchor: UnitPoint(x: 0.5, y: 0.4)))
    }

    @Test func aPageOpensOnItsSavedBandUnlessTheSessionKnowsWhereItWasLeft() throws {
        let defaults = try #require(UserDefaults(suiteName: "DeckCardTests.\(UUID().uuidString)"))
        let store = CodexListPreferences(defaults: defaults)
        store[restore: .codex(.bosses)] = ListRestore(anchor: "bosses-catalog/boss-Marionette")
        let left = DeckPlace(id: "bosses-catalog/boss-Marionette", anchor: UnitPoint(x: 0.5, y: 0.38))

        // A record from before offsets were saved lands its band at the top.
        #expect(DeckRestore.saved(.codex(.bosses), session: nil, in: store)
            == DeckPlace(id: "bosses-catalog/boss-Marionette", anchor: UnitPoint(x: 0.5, y: 0)))
        #expect(DeckRestore.saved(.codex(.bosses), session: left, in: store) == nil)
        #expect(DeckRestore.saved(.codex(.wEngines), session: nil, in: store) == nil)
    }

    @Test func aSettledPlaceComesBackAtItsOffsetAndKeepsTheSearch() throws {
        let defaults = try #require(UserDefaults(suiteName: "DeckCardTests.\(UUID().uuidString)"))
        let store = CodexListPreferences(defaults: defaults)
        let rupture = ListRestore.Filters.codex([.specialty(.rupture)])
        store[restore: .codex(.wEngines)] = ListRestore(text: "c", filters: rupture)
        let kelim = DeckPlace(id: "bosses-catalog/boss-newborn chain - nameless kelim", anchor: UnitPoint(x: 0.5, y: 0.36))
        let shrine = DeckPlace(id: "wengines-owned/wengine-14137", anchor: UnitPoint(x: 0.5, y: 0.12))

        DeckRestore.save(kelim, .codex(.bosses), in: store)
        DeckRestore.save(shrine, .codex(.wEngines), in: store)
        #expect(DeckRestore.saved(.codex(.bosses), session: nil, in: store) == kelim)
        #expect(DeckRestore.saved(.codex(.wEngines), session: nil, in: store) == shrine)
        #expect(store[restore: .codex(.wEngines)].text == "c")
        #expect(store[restore: .codex(.wEngines)].filters == rupture)

        // Back at the top, the band and its offset go together.
        DeckRestore.save(nil, .codex(.bosses), in: store)
        #expect(DeckRestore.saved(.codex(.bosses), session: nil, in: store) == nil)
        #expect(store[restore: .codex(.bosses)].anchorY == nil)
    }

    @Test func ownedCodexItemsLightTheLamp() {
        func bangboo(level: Int?) -> CodexBoard.BangbooRow {
            CodexBoard.BangbooRow(id: "b", catalogID: 1, name: "Butler", rarity: .s, attribute: .ice, faction: nil,
                                  art: nil, ownedLevel: level, ownedRank: level == nil ? nil : 1)
        }
        let owned = DeckCard(codexBangboo: bangboo(level: 50))
        #expect(owned.tile.meta == DeckMeta(text: "Lv 50 · R1", lead: .lamp, isDim: false))
        #expect(owned.row.lanes == [.yours("Lv 50 · R1"), .chip(.s)])
        let catalog = DeckCard(codexBangboo: bangboo(level: nil))
        #expect(catalog.tile.meta.lead == .none)
        #expect(catalog.tile.meta.isDim)
        #expect(catalog.row.lanes == [.yours(nil), .chip(.s)])

        let worn = DeckCard(disc: disc(equipped: 2), face: nil)
        #expect(worn.tile.meta.lead == .lamp)
        #expect(worn.row.sub == .lamp("On 2 agents"))
    }

    @Test func everyRowFillsEveryLaneItsHeaderNames() async throws {
        let station = try await openScene(.agentsBangboos)
        await station.readAgents()
        let codex = station.codexBoard
        let agents = station.agentsBoard
        let rows: [(DeckKind, [DeckCard])] = [
            (.agents, agents.agents.map(DeckCard.init(agent:)) + agents.coming.map { DeckCard(coming: $0) }),
            (.bangboos, agents.bangboos.map { DeckCard(bangboo: $0, catalog: nil) }),
            (.bosses, codex.bosses.map(DeckCard.init(boss:))),
            (.wEngines, codex.wEngines.map(DeckCard.init(wEngine:))),
            (.driveDiscs, codex.driveDiscs.map { DeckCard(disc: $0, face: nil) }),
            (.codexBangboos, codex.bangboos.map(DeckCard.init(codexBangboo:))),
            (.codexAgents, codex.agents.map { DeckCard(codexAgent: $0, rarity: nil, portrait: nil, face: nil, owned: nil) }),
        ]
        for (kind, cards) in rows {
            #expect(!cards.isEmpty, "\(kind)")
            #expect(Set(cards.map(\.row.lanes.count)) == [kind.lanes.count], "\(kind)")
        }
        #expect(DeckKind.agents.lanes.map(\.label) == ["LV", "MIND", "DISCS", "GRADE"])
        #expect(DeckKind.agents.lanes.map(\.width) == [24, 26, 40, 48])
        #expect(DeckKind.wEngines.lanes.map(\.width) == [48, 60, 28])
        #expect(DeckKind.bosses.lanes.map(\.width) == [56, 56])
        #expect(DeckKind.driveDiscs.lanes.map(\.width) == [64])
        #expect(DeckKind.codexAgents.lanes.map(\.width) == [84, 28])
        #expect(DeckKind.bosses.rowHeight == 64)
        #expect(DeckKind.agents.rowHeight == 56)
    }
}

struct DeckMorphTests {
    @Test func bangbooGalleryCentersTheFaceAndKeepsTheLedgerCrop() throws {
        let square = CGSize(width: 512, height: 512)
        for width: CGFloat in [100, 118, 132] {
            let tile = CGSize(width: width, height: 178)
            let crop = try #require(BangbooCardFraming.place(image: square, frame: tile, progress: 0))
            #expect(crop.width == 2 * width)
            #expect(abs(crop.minX + 0.40 * crop.width - width / 2) < 0.01)
            #expect(abs(crop.minY + 0.41 * crop.height - width / 2) < 0.01)

            let tall = CGSize(width: 453, height: 672)
            let portrait = try #require(BangbooCardFraming.place(image: tall, frame: tile, progress: 0))
            #expect(abs(portrait.midX - crop.midX) < 0.01)
            #expect(abs(portrait.height - crop.height) < 0.01)
            #expect(abs(portrait.width / portrait.height - tall.width / tall.height) < 0.001)
        }
        let avatar = CGSize(width: 44, height: 44)
        let row = try #require(BangbooCardFraming.place(image: square, frame: avatar, progress: 1))
        #expect(row.width == 66)
        #expect(row.midX == 22)
        #expect(abs(row.minY + 3.96) < 0.01)
    }

    @Test func theStaggerAddsTwentyMillisecondsPerVisibleItemUpToTheEighth() {
        #expect(DeckMorph.delay(0) == 0)
        #expect(abs(DeckMorph.delay(3) - 0.06) < 1e-9)
        #expect(abs(DeckMorph.delay(7) - 0.14) < 1e-9)
        #expect(abs(DeckMorph.delay(12) - 0.14) < 1e-9)
    }

    @Test func artProgressFollowsTheLiveSize() {
        #expect(DeckMorph.progress(CGSize(width: 118, height: 178)) == 0)
        #expect(DeckMorph.progress(CGSize(width: 44, height: 44)) == 1)
        #expect(DeckMorph.progress(CGSize(width: 81, height: 111)) == 0.5)
        #expect(DeckMorph.progress(CGSize(width: 200, height: 300)) == 0)
        #expect(DeckMorph.late(0.6) == 0)
        #expect(DeckMorph.late(1) == 1)
        #expect(DeckMorph.early(0.4) == 1)
        #expect(DeckMorph.radius(0) == 18)
        #expect(DeckMorph.radius(1) == 10)
    }

    @Test func cardPartsLeaveBeforeLedgerPartsArrive() {
        #expect(DeckMorph.shown(1 - 0.59, arriving: false) == 0)
        #expect(DeckMorph.shown(1 - 0.43, arriving: false) == 0)
        #expect(abs(DeckMorph.shown(1 - 0.24, arriving: false) - 0.4) < 1e-9)
        #expect(DeckMorph.shown(0.59, arriving: true) == 0)
        #expect(DeckMorph.shown(0.6, arriving: true) == 0)
        #expect(abs(DeckMorph.shown(0.8, arriving: true) - 0.5) < 1e-9)
        #expect(DeckMorph.shown(1, arriving: true) == 1)
        #expect(DeckMorph.shown(1, arriving: false) == 1)
    }

    @Test func offScreenItemsSnapAndReduceMotionCrossfades() {
        let snap = DeckMorph.Timing(visibleIndex: nil, reduceMotion: false)
        #expect(snap.morph == nil)
        #expect(snap.crossfade == nil)
        let onScreen = DeckMorph.Timing(visibleIndex: 2, reduceMotion: false)
        #expect(onScreen.morph == PublicMotion.deckMorph.delay(0.04).speed(1))
        #expect(onScreen.crossfade == nil)
        let reduced = DeckMorph.Timing(visibleIndex: 2, reduceMotion: true)
        #expect(reduced.morph == nil)
        #expect(reduced.crossfade == PublicMotion.headFade.speed(1))
    }

    @Test func anItemStandsInItsCellAtTheStartAndInItsRowAtTheEnd() {
        let second = DeckCardGeometry(column: 1, top: 12, rowHeight: 56)
        #expect(second.frame(width: 402, progress: 0) == CGRect(x: 142, y: 12, width: 118, height: 178))
        #expect(second.frame(width: 402, progress: 1) == CGRect(x: 0, y: 56, width: 402, height: 56))
        let half = second.frame(width: 402, progress: 0.5)
        #expect(half == CGRect(x: 71, y: 34, width: 260, height: 117))
        #expect(abs(second.bandWidth(itemWidth: half.width, progress: 0.5) - 402) < 1e-9)
        #expect(abs(second.bandWidth(itemWidth: 118, progress: 0) - 402) < 1e-9)
        #expect(abs(second.bandWidth(itemWidth: 402, progress: 1) - 402) < 1e-9)
    }

    @Test func aRailCardKeepsItsWidthInGalleryAndTakesTheRowInLedger() {
        let third = DeckCardGeometry(column: 2, top: 12, rowHeight: 56, cellBox: .rail(count: 5))
        #expect(third.frame(width: 402, progress: 0) == CGRect(x: 332, y: 12, width: 150, height: 226))
        #expect(third.frame(width: 402, progress: 1) == CGRect(x: 0, y: 112, width: 402, height: 56))
        let half = third.frame(width: 402, progress: 0.5)
        #expect(abs(third.bandWidth(itemWidth: half.width, progress: 0.5) - 402) < 1e-9)
    }

    @Test func theWellShrinksFromTheCardToTheAvatarInAStraightLine() {
        let card = CGRect(x: 0, y: 0, width: 118, height: 178)
        let avatar = CGRect(x: 16, y: 6, width: 44, height: 44)
        let well = DeckMorph.lerp(card, avatar, 0.59)
        #expect(abs(well.width - 74.34) < 1e-9)
        #expect(abs(well.height - 98.94) < 1e-9)
        #expect(abs(DeckMorph.progress(well.size) - 0.59) < 1e-9)
        #expect(DeckMorph.middle(0.4) == 0)
        #expect(abs(DeckMorph.middle(0.5) - 0.5) < 1e-9)
        #expect(DeckMorph.middle(0.61) == 1)
    }
}
