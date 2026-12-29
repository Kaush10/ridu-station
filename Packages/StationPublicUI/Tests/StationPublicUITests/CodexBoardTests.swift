import Foundation
import StationCore
import Synchronization
import Testing
@testable import StationPublicUI

struct CodexBoardTests {
    @Test func coldCodexDossierAndEndgameUseTheCatalogPortrait() throws {
        var inputs = PublicInputs(now: .now)
        let row = try #require(CodexBoard(inputs).bosses.first { $0.name == "Newborn Chain - Nameless Kelim" })
        let portrait = try #require(row.art)
        #expect(BossDossierBoard(inputs, bossName: row.name).art == portrait)
        #expect(EndgameLineups(inputs).boss(row.name, archive: nil).art == portrait)

        let masked = "Newborn Chain - ???"
        let dossier = BossDossierBoard(inputs, bossName: masked)
        #expect(dossier.bossName == masked)
        #expect(dossier.art == nil)
        #expect(EndgameLineups(inputs).boss(masked, archive: nil).art == nil)
        let background = URL(string: "https://example.test/background.png")
        let cycle = AssaultCycle(id: 1, opens: inputs.now, closes: inputs.now.addingTimeInterval(86_400),
                                stars: 0, score: 0, runs: [
                                    .init(boss: row.name, stars: 0, score: 0, bossArt: background),
                                    .init(boss: masked, stars: 0, score: 0, bossArt: background),
                                ])
        let uid = try #require(GameUID(rawValue: "1000000042"))
        inputs.account = .uidOnly(GameRole(uid: uid, region: .america, nickname: "Proxy", level: 60))
        inputs.archive.endgame.recordAssaultRead([cycle], for: uid, readAt: inputs.now)
        let cards = EndgameLineups(inputs).bosses(of: cycle, archive: EndgameArchiveRows(inputs))
        #expect(cards.map(\.name) == [row.name, masked])
        #expect(cards.map(\.art) == [portrait, nil])
        #expect(CodexBoard(inputs).bosses.filter { $0.art == portrait }.map(\.recordedRunsCount) == [1])
        inputs.remoteArt = false
        #expect(BossDossierBoard(inputs, bossName: row.name).art == nil)
        #expect(EndgameLineups(inputs).boss(row.name, archive: nil).art == nil)
    }

    private func search(_ inputs: PublicInputs, _ category: CodexCategory, text: String = "",
                        tokens: [CodexSearchToken] = []) -> CodexDeck {
        let board = CodexBoard(inputs)
        let surface = CodexSearchSurface(engine: CodexSearchEngine(inputs))
        let query = CodexSearchQuery(category: category.searchCategory, text: text, tokens: tokens)
        return CodexDeck.make(board, query: query, matches: CodexDeck.matches(query, surface: surface, board: board),
                              sort: CodexDeck.defaultSort(category), group: nil, equippedOnly: false, now: inputs.now)
    }

    private func names(_ deck: CodexDeck) -> [String] {
        deck.sections.flatMap(\.cards).map(\.name)
    }

    @Test func codexRootSearchesBossesWEnginesDriveDiscsAndBangboos() async throws {
        let station = try await openScene(.codex)
        await station.readAgents()
        let inputs = station.inputs
        let board = CodexBoard(inputs)

        #expect(!board.bosses.isEmpty)
        #expect(board.wEngines.count == PublicCatalog.bundled.wEngines.count)
        #expect(board.driveDiscs.count == PublicCatalog.bundled.discSets.count)
        #expect(board.bangboos.count == PublicCatalog.bundled.bangboos.count)

        let windBosses = search(inputs, .bosses, tokens: [.weakness(.wind)])
        #expect(names(windBosses) == ["Clockwork Sentinel", "Vesper", "Girtablullu", "Infernal Revenant",
                                       "Integrated Girtablullu", "Phaethon of the Scorched Horizon",
                                       "Sanguine Sweeper", "Ye Shiyuan the Thrall"])
        #expect(windBosses.readout == "8 MATCHES · BOSSES")

        let zeroResBoss = try #require(board.bosses.first { $0.name == "Unknown Corruption Complex" })
        #expect(zeroResBoss.weaknesses.isEmpty)
        #expect(zeroResBoss.resistances.isEmpty)
        #expect(zeroResBoss.showsAllResZero)

        #expect(names(search(inputs, .wEngines, text: "Deep Sea", tokens: [.specialty(.attack)])) == ["Deep Sea Visitor"])
        #expect(names(search(inputs, .driveDiscs, text: "Monster Duet")).sorted() == ["Astral Voice", "Branch & Blade Song"])
    }

    @Test func codexBossesCountTheCycleAndTheCatalogButNotRunsAlone() async throws {
        let station = try await openScene(.codex)
        await station.loadBossIntel(named: "Dead End Butcher")
        await station.loadBossIntel(named: "Clockwork Sentinel")
        let board = CodexBoard(station.inputs)

        let butcher = try #require(board.bosses.first { $0.name == "Dead End Butcher" })
        #expect(butcher.resChips == [.init(attribute: .ice, percent: -20), .init(attribute: .ether, percent: 40)])
        let sentinel = try #require(board.bosses.first { $0.name == "Clockwork Sentinel" })
        #expect(sentinel.resChips == [.init(attribute: .wind, percent: -25), .init(attribute: .ice, percent: -20),
                                      .init(attribute: .physical, percent: 35)])

        #expect(search(station.inputs, .bosses).readout == "26 BOSSES · 5 THIS CYCLE")
        #expect(board.bosses.count == 26)
        #expect(!board.bosses.contains { ["Nineveh", "Hati"].contains($0.name) })
        #expect(search(station.inputs, .wEngines).readout == "106 W-ENGINES · 0 YOURS")
    }

    @Test func stunReadoutPreservesFractionalSecondsWithoutPaddingWholeValues() {
        #expect(CodexFormat.stunDuration(15.02) == "15.02s")
        #expect(CodexFormat.stunDuration(7) == "7s")
        #expect(CodexFormat.stunMultiplier(200) == "200%")
    }

    @Test func bossDossierReadsPhaseStatsAndUsesRecordedStars() async throws {
        let station = try await openScene(.codex)
        await station.loadBossIntel(named: "Dead End Butcher")
        let board = BossDossierBoard(station.inputs, bossName: "Dead End Butcher")

        #expect(board.intel?.faction == "Hollow Raiders")
        #expect(board.intel?.tier == "Notorious Boss")
        #expect(board.phases.count == 2)
        #expect(board.phases.first?.hp == 24_600)
        #expect(board.phases.first?.stunDuration == 15)
        #expect(board.phases.first?.stunMultiplier == 150)

        let phase1Res = board.resistanceRows(phaseIndex: 0)
        #expect(phase1Res.map(\.attribute) == [.physical, .fire, .ice, .electric, .ether])
        #expect(phase1Res.first(where: { $0.attribute == .ice })?.percent == -20)
        #expect(phase1Res.first(where: { $0.attribute == .ether })?.percent == 40)
        #expect(phase1Res.first(where: { $0.attribute == .ether })?.clampedFraction == 1)

        #expect(board.stageBrief?.performanceRule.text.contains("1,000 Performance Points") == true)
        #expect(board.stageBrief?.targetScores == [6_000, 14_000, 20_000])
        #expect(!board.runs.isEmpty)
        #expect(board.runs.first?.opens == america(11, 21, 4, 0))
        #expect(board.bestRun?.score == 4_860)
        #expect(board.bestRun?.stars == 2)
    }

    @Test func dossierSeparatesMissingBriefFromKnownRotationAndKeepsRecordedRuns() async throws {
        var inputs = try await openScene(.codex).inputs
        let name = "Dead End Butcher"
        let outside = BossDossierBoard(inputs, bossName: "Outside the rotation")
        #expect(outside.cycleState == .outsideRotation)
        let missing = BossDossierBoard(inputs, bossName: name, cycleId: "unknown")
        #expect(missing.cycleState == .unavailable)
        #expect(missing.cycleBossNames.isEmpty)
        #expect(missing.bestRun?.score == 4_860)
        #expect(missing.currentRuns.first?.lineup != nil)
        #expect(missing.currentRuns == BossDossierBoard(inputs, bossName: name).currentRuns)
        inputs.companion.currentAssaultBrief = nil
        inputs.companion.isLoadingCycle = true
        #expect(BossDossierBoard(inputs, bossName: name).cycleState == .loading)
        inputs.companion.isLoadingCycle = false
        let saved = BossDossierBoard(inputs, bossName: name)
        #expect(saved.cycleState == .unavailable)
        #expect(saved.bestRun?.score == 4_860)
        #expect(saved.currentRuns.count + saved.earlierRuns.count == saved.runs.count)
        inputs.companion.recentAssaultBriefs = []
        inputs.now = america(12, 12, 12, 0)
        let dated = BossDossierBoard(inputs, bossName: name, cycleId: "2026-11-21")
        #expect(dated.cycleState == .unavailable)
        #expect(dated.bestRun?.score == 4_860)
        #expect(dated.runCycle?.id == saved.runCycle?.id)
        #expect(BossDossierBoard(inputs, bossName: name, cycleId: "2026-11-22").currentRuns.isEmpty)
    }

    @Test func bossPagerFollowsTheCycleAndStopsAtItsEnds() async throws {
        let inputs = try await openScene(.codex).inputs
        let butcher = BossDossierBoard(inputs, bossName: "Dead End Butcher")
        #expect(butcher.cycleIndex == 1)
        #expect(butcher.neighbour(1) == "Typhon Destroyer")
        let first = BossDossierBoard(inputs, bossName: try #require(butcher.neighbour(-1)))
        #expect(first.neighbour(-1) == nil)
        #expect(first.neighbour(1) == butcher.bossName)
        let last = BossDossierBoard(inputs, bossName: try #require(butcher.cycleBossNames.last))
        #expect(last.neighbour(1) == nil)
        let outside = BossDossierBoard(inputs, bossName: "Not in cycle")
        #expect(outside.cycleIndex == nil)
        #expect(outside.neighbour(1) == nil)
    }

    @Test func bossDossierShowsEmptyRunsForUnfoughtBossAndWindFaderWhenPresent() async throws {
        let station = try await openScene(.codex)
        await station.loadBossIntel(named: "Clockwork Sentinel")
        let board = BossDossierBoard(station.inputs, bossName: "Clockwork Sentinel")

        #expect(board.runs.isEmpty)
        let rows = board.resistanceRows(phaseIndex: 0)
        #expect(rows.map(\.attribute) == [.physical, .fire, .ice, .electric, .ether, .wind])
        #expect(rows.first(where: { $0.attribute == .wind })?.percent == -25)
    }

    @Test func stageBuffSpecialtyComesFromTheCondition() {
        let mechanic = WikiTemplateParser.structured("""
        Stun specialty Agents' Daze increases by 20%.

        After the Agent uses an EX Special Attack, Sharp DMG increases by 30%.
        """)
        let buff = StageBuffsBoard.Item(id: "heartcrusher", name: "Heartcrusher", mechanic: mechanic, iconURL: nil)
        #expect(buff.suggestedSpecialty == .stun)
    }

    @Test func wEngineInspectRewritesPassivesAcrossR1ToR5AndListsWearers() async throws {
        let station = try await openScene(.codex)
        await station.readAgents()
        await station.loadWEngine(id: 14109, name: "Hailstorm Shrine")
        let board = WEngineInspectBoard(station.inputs, id: 14109, name: "Hailstorm Shrine")

        #expect(board.baseATK == 50...743)
        #expect(board.secondaryStat?.name == "CRIT Rate")
        #expect(board.secondaryStat?.values == 9.6...24.0)
        #expect(board.passiveName == "Frostbite Verdict")
        #expect(board.passive(for: .r1)?.values[1] == "50")
        #expect(board.passive(for: .r5)?.values[1] == "80")
        #expect(board.passive(for: .r1)?.mechanic.text.contains("50%") == true)
        #expect(board.passive(for: .r5)?.mechanic.text.contains("80%") == true)
        #expect(board.wearers.map(\.name).contains("Miyabi"))
    }

    @Test func driveDiscInspectResolvesMonsterDuetAreaPatrolPartnerAndWearers() async throws {
        let station = try await openScene(.codex)
        await station.readAgents()
        await station.loadDriveDisc(id: 32700, name: "Branch & Blade Song")
        let board = DriveDiscInspectBoard(station.inputs, id: 32700, name: "Branch & Blade Song")

        #expect(board.domainChipLabel == "Monster Duet · Area Patrol · 60")
        #expect(board.partner?.name == "Astral Voice")
        #expect(board.domainSets.map(\.name) == ["Branch & Blade Song", "Astral Voice"])
        #expect(board.twoPiece.text.contains("16%"))
        #expect(board.fourPiece.text.contains("30%"))
        #expect(board.wearers.map(\.name).contains("Miyabi"))
    }

    @Test func discDeckKeepsCatalogAccessAcrossWornSetsAndDomainPartners() async throws {
        let station = try await openScene(.codex)
        await station.readAgents()
        let inputs = station.inputs
        let worn = DriveDiscDeck(inputs, startingAt: 32700)
        let other = try #require(inputs.catalog.discSets.first { !worn.sets.contains($0) })
        let catalog = DriveDiscDeck(inputs, startingAt: other.id)
        #expect(worn.wornOnly)
        #expect(!catalog.wornOnly)
        #expect(catalog.sets.starts(with: worn.sets))
        #expect(worn.including(other, in: inputs).sets == catalog.sets)
        let equipped = try #require(worn.sets.first)
        #expect(catalog.including(equipped, in: inputs).sets == catalog.sets)
        #expect(worn.including(equipped, in: inputs).sets == worn.sets)
    }

    @Test func bundledDiscEffectsAreAvailableBeforeWikiRead() throws {
        let set = try #require(PublicInputs(now: .now).catalog.discSets.first { $0.name == "King of the Summit" })
        let board = DriveDiscInspectBoard(PublicInputs(now: .now), id: set.id, name: set.name)
        #expect(!board.hasWikiText)
        #expect(!board.twoPiece.text.isEmpty)
        #expect(!board.fourPiece.text.isEmpty)
    }

    @Test func stageBuffsBoardLoadsSelectableCycleBuffs() async throws {
        let station = try await openScene(.codex)
        let board = StageBuffsBoard(station.inputs)

        #expect(board.buffs.map(\.name) == ["United Strength", "Sneak Attack", "Heartcrusher"])
        #expect(board.buffs.first?.mechanic.text.contains("25%") == true)
    }

    @Test func drawerBossNamesWrapOnlyBetweenWords() {
        #expect(BossNameFit("Unfathomable", lines: 2, minimumScale: 0.85) == BossNameFit("Marionette", lines: 3, minimumScale: 0.8))
        #expect(BossNameFit("Unfathomable", lines: 2, minimumScale: 0.85).lines == 1)
        #expect(BossNameFit("Unfathomable", lines: 2, minimumScale: 0.85).minimumScale == 0.6)
        #expect(BossNameFit("Corrupted Overlord Pompey", lines: 3, minimumScale: 0.8).lines == 3)
        #expect(BossNameFit("Corrupted Overlord Pompey", lines: 3, minimumScale: 0.8).minimumScale == 0.8)
    }

    @Test func comingKitsGiveTheEarliestKnownReleaseAndStayNewKitsWithoutOne() throws {
        var inputs = PublicInputs(now: america(12, 4, 9, 41))
        let format = EndgameFormat(region: inputs.region)
        #expect(CodexComingJump.detail(CodexBoard(inputs).coming, format: format) == "New kits")

        let coming = try JSONDecoder().decode([ComingAgent].self, from: Data(#"""
            [{"name": "Kafka", "expectedRelease": "2026-12-17"}, {"name": "Zero", "expectedRelease": "2026-12-12"},
             {"name": "Unannounced"}]
            """#.utf8))
        let catalog = inputs.catalog
        inputs.catalog = try PublicCatalog(generatedAt: catalog.generatedAt, agents: catalog.agents,
                                           wEngines: catalog.wEngines, bangboos: catalog.bangboos,
                                           discSets: catalog.discSets, coming: coming, codes: catalog.codes,
                                           endgame: catalog.endgame)
        let rows = CodexBoard(inputs).coming
        #expect(rows.map(\.opens) == [america(12, 17, 4, 0), america(12, 12, 4, 0), nil])
        #expect(CodexComingJump.detail(rows, format: format) == "New kits · from 12 Dec")
        #expect(CodexComingJump.detail(rows.filter { $0.opens == nil }, format: format) == "New kits")
    }

    @Test func nextCycleBossesOpenBossIntelAndSayTheirCycleAndWeakness() async throws {
        let station = try await openScene(.codex)
        let boss = try #require(CodexBoard(station.inputs).bosses.first { $0.name == "Dead End Butcher" })

        #expect(CodexNextCycle.place(of: boss) == .sheet(.bossDossier(bossName: "Dead End Butcher", tab: .bossIntel)))
        #expect(CodexNextCycle.spoken(opens: "18 Dec, 04:00", weakness: .ice)
            == "Next cycle from 18 Dec, 04:00, Weak to Ice")
        #expect(CodexNextCycle.spoken(opens: "18 Dec, 04:00", weakness: nil) == "Next cycle from 18 Dec, 04:00")
    }

    @Test func theDatedComingFixtureKeepsKnownAndUnknownReleaseDates() async throws {
        let scene = try #require(PublicFixtureScene(rawValue: "codex-coming-dated"))
        #expect(scene.link == PublicLink(root: .codex, detent: .expanded))
        let dated = try await openScene(scene)
        let undated = try await openScene(.codex)
        let format = EndgameFormat(region: dated.inputs.region)
        let rows = CodexBoard(dated.inputs).coming
        let original = CodexBoard(undated.inputs).coming

        #expect(rows.map(\.name) == original.map(\.name))
        #expect(rows.first { $0.name == "Cecilia Lorei" }?.opens == america(12, 12, 4, 0))
        #expect(rows.filter { $0.opens == nil }.map(\.name).sorted() == ["Hugie Hermond", "Kafka"])
        #expect(CodexComingJump.detail(rows, format: format) == "New kits · from 12 Dec")
        #expect(CodexComingJump.detail(original, format: format) == "New kits")
    }

    @Test func drawerShowsTheCycleTrialsInStageOrderAndWhatIsYours() async throws {
        let station = try await openScene(.codex)
        let board = CodexBoard(station.inputs)

        #expect(board.trials.map(\.name) == ["Corrupted Overlord Pompey", "Dead End Butcher", "Typhon Destroyer"])
        #expect(board.trials.map(\.stars) == [3, 2, 1])
        #expect(board.cycle?.stars == 6)
        #expect(board.cycle?.score == 14_920)
        #expect(board.cycle?.rankPercent == 18.4)
        #expect(CodexCategory.allCases.map(board.yours) == [5, 0, 0, 14, 36])
    }

    @Test func populatedDrawersAreIdenticalAcrossConnectionChanges() async throws {
        let station = try await openScene(.codexOffline)
        #expect(station.codexBoard.cycle?.stars == 6)
        #expect(station.codexBoard.cycle?.score == 14_920)
        await station.loadBossIntel(named: "Dead End Butcher")
        await station.loadWEngine(id: 14119, name: "Deep Sea Visitor")
        await station.loadDriveDisc(id: 32700, name: "Branch & Blade Song")

        let dossier = BossDossierBoard(station.inputs, bossName: "Dead End Butcher")
        let engine = WEngineInspectBoard(station.inputs, id: 14119, name: "Deep Sea Visitor")
        let disc = DriveDiscInspectBoard(station.inputs, id: 32700, name: "Branch & Blade Song")
        let buffs = StageBuffsBoard(station.inputs)

        #expect(dossier.intel != nil)
        #expect(!engine.passives.isEmpty)
        #expect(disc.hasWikiText)
        #expect(!buffs.buffs.isEmpty)
        #expect(station.inputs.companion.wEngine(id: 14119, name: "Deep Sea Visitor")?.savedAt == PublicFixture.codexCachedAt)

        var connected = station.inputs
        connected.gate = .open
        connected.events = nil
        connected.companion.isOffline = false
        #expect(!connected.isOffline)
        #expect(dossier == BossDossierBoard(connected, bossName: "Dead End Butcher"))
        #expect(engine == WEngineInspectBoard(connected, id: 14119, name: "Deep Sea Visitor"))
        #expect(disc == DriveDiscInspectBoard(connected, id: 32700, name: "Branch & Blade Song"))
        #expect(buffs == StageBuffsBoard(connected))
    }

    @Test func codexBoardDeduplicatesOwnedBangboosKeepingHighestLevelThenRank() throws {
        let target = try #require(PublicCatalog.bundled.bangboos.first { $0.id != nil })
        let targetID = try #require(target.id)
        let uid = try #require(GameUID(rawValue: "1000000042"))
        let role = GameRole(uid: uid, region: .america, nickname: "Proxy", level: 60)
        var archive = PublicArchive()
        archive.profiles.upsert(role, linkedAccount: nil)
        try archive.profiles.select(uid)
        archive.roster.recordBangboos([
            HoYoLABBangboo(id: targetID, name: target.name, rarity: target.rarity, level: 40, rank: 5),
            HoYoLABBangboo(id: targetID, name: target.name, rarity: target.rarity, level: 60, rank: 2),
            HoYoLABBangboo(id: targetID, name: target.name, rarity: target.rarity, level: 60, rank: 4),
            HoYoLABBangboo(id: targetID, name: target.name, rarity: target.rarity, level: 50, rank: 5),
        ], for: uid, readAt: america(12, 4, 9, 41))

        var inputs = PublicInputs(now: america(12, 4, 9, 41))
        inputs.archive = archive
        inputs.account = PublicAccount(profile: archive.profiles.selected, hasCookies: true)

        let board = CodexBoard(inputs)
        let row = try #require(board.bangboos.first { $0.catalogID == targetID })
        #expect(row.ownedLevel == 60)
        #expect(row.ownedRank == 4)
    }

    @Test func companionStateBoundsDictionariesWithLRUEviction() throws {
        var state = PublicCompanionState()
        for index in 1...4 {
            let json = Data(#"{"id":\#(index),"name":"Engine \#(index)","passives":[]}"#.utf8)
            let entry = try JSONDecoder().decode(WEngineCodexEntry.self, from: json)
            state.store(wEngine: entry, maxEntries: 2)
        }
        #expect(state.wEnginesByID.count == 2)
        #expect(state.wEnginesByKey.count == 2)
        #expect(state.wEngine(id: 1, name: "Engine 1") == nil)
        #expect(state.wEngine(id: 2, name: "Engine 2") == nil)
        #expect(state.wEngine(id: 3, name: "Engine 3") != nil)
        #expect(state.wEngine(id: 4, name: "Engine 4") != nil)
    }

    @Test func companionRecoversFromOfflineAndReusesPersistentClientCache() async throws {
        let base = try PublicFixture.services(for: .codex)
        let offline = Mutex(true)
        let bossRequests = Mutex(0)
        let fixture = PublicFixture.accountRouter(PublicFixtureScene.codex.setup)
        let session = PublicFixtureProtocol.session { request in
            if request.url?.query()?.contains("Dead_End_Butcher") == true {
                bossRequests.withLock { $0 += 1 }
            }
            if offline.withLock({ $0 }) {
                return .failure(.notConnectedToInternet)
            }
            return fixture(request)
        }
        defer { session.invalidateAndCancel() }
        let services = PublicServices(storeFolder: base.storeFolder, vault: base.vault, session: session,
                                      now: base.now, eventsFeed: base.eventsFeed, bannersAPI: base.bannersAPI,
                                      catalogURL: base.catalogURL, fallbackRegion: base.fallbackRegion,
                                      loadGate: base.loadGate, saveGate: base.saveGate, remoteArt: false,
                                      notifier: base.notifier, loadNotify: base.loadNotify, saveNotify: base.saveNotify,
                                      webPages: base.webPages, cloudKit: .noEntitlement)
        let station = PublicStation(services: services)
        await station.start()
        #expect(await station.readCodex() == false)
        await station.loadBossIntel(named: "Dead End Butcher")
        #expect(station.inputs.companion.isOffline)

        offline.withLock { $0 = false }
        #expect(await station.readCodex())
        #expect(station.inputs.catalogCheckedAt != nil)
        await station.loadBossIntel(named: "Dead End Butcher")
        #expect(!station.inputs.companion.isOffline)
        #expect(station.inputs.companion.bossIntel(named: "Dead End Butcher") != nil)

        let countAfterLive = bossRequests.withLock { $0 }
        try? FileManager.default.removeItem(at: services.companionCacheDirectory)
        await station.loadBossIntel(named: "Dead End Butcher")
        #expect(bossRequests.withLock { $0 } == countAfterLive)
    }
}
