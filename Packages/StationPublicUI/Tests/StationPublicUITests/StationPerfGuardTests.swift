import Foundation
import Observation
import Synchronization
import StationCore
import Testing
@testable import StationPublicUI

struct StationPerfGuardTests {
    @Test func sidebarShellNeverCapturesOrMasksThePage() throws {
        let shell = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Sources/StationPublicUI/Shell")
        let forbidden = ["drawHierarchy", "CIContext", "SidebarPageCapture", ".blur(", ".mask(", ".mask {"]
        let sources = try ["StationShell.swift", "SidebarPageEffects.swift"].map {
            try String(contentsOf: shell.appending(path: $0), encoding: .utf8)
        }
        #expect(forbidden.filter { token in sources.contains { $0.contains(token) } } == [])
    }

    /// `PublicStation` keeps each board until its input changes. A view that builds its own repeats the work every redraw.
    @Test func onlyTheStationBuildsTheBoardsItKeeps() throws {
        let builds = ["Today", "Agents", "Events", "Endgame"].flatMap { ["\($0)Board(inputs)", "\($0)Board(station.inputs)"] }
        let offenders = try sources().filter { file in
            file.name != "PublicStation.swift" && builds.contains { file.text.contains($0) }
        }
        #expect(offenders.map(\.name) == [])
    }

    /// A page parked off screen still looks visible to its own scroll view, so looping art has to ask the drawer.
    @Test func loopingArtPausesOnAHiddenDrawerPage() throws {
        let players = try sources().filter { $0.text.contains("PublicAnimatedFrames.play(") }
        #expect(!players.isEmpty)
        #expect(players.filter { !$0.text.contains("\\.gradeLightVisible") }.map(\.name) == [])
    }

    private func sources() throws -> [(name: String, text: String)] {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Sources/StationPublicUI")
        let files = try #require(FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil))
        return try files.compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }.map { file in
            (name: file.lastPathComponent, text: try String(contentsOf: file, encoding: .utf8))
        }
    }

    @Test func revisitingAFreshRosterDoesNotPublishLoadingChanges() async throws {
        let station = try await openScene(.agents)
        await station.readAgents()
        let changed = Mutex(false)
        withObservationTracking {
            _ = station.inputs.agentReads.isReading
        } onChange: {
            changed.withLock { $0 = true }
        }
        await station.readAgents()
        #expect(!changed.withLock { $0 })
    }

    @Test func liveServicesUseThePublishedCatalog() {
        let url = PublicServices.live().catalogURL
        #expect(url == PublicCatalog.defaultOTAURL)
    }

    @Test func todayReusesHistoryAcrossArtworkUpdatesAndTracksClaimClockAndAccountChanges() async throws {
        let station = try await openScene(.today)
        let initial = station.todayBoard
        let event = try #require(initial.activeNow.rail.first { !$0.isClaimed })
        for _ in 0..<100 {
            station.inputs.companion.isLoadingCycle.toggle()
            station.inputs.isReading.toggle()
            _ = station.todayBoard
        }
        #expect(station.todayBoard == initial)
        #expect(station.todayBoardMemo.buildCount == 1)

        await station.setClaimed(true, eventID: event.id)
        #expect(station.todayBoard.activeNow.toClaim == initial.activeNow.toClaim - 1)
        #expect(station.todayBoard == TodayBoard(station.inputs))
        station.inputs.now.addTimeInterval(3600)
        #expect(station.todayBoard == TodayBoard(station.inputs))
        station.inputs.account = .none
        #expect(station.todayBoard.activity == nil)
        station.inputs.isReading = true
        #expect(station.todayBoard.connection == .reading)
        station.inputs.isReading = false
        #expect(station.todayBoard.connection == .noAccount)
    }

    @Test func codexMemoSurvivesClockLoadingAndConnectivityChanges() async throws {
        let station = try await openScene(.codex)
        station.inputs.now.addTimeInterval(-60)
        let initial = station.codexBoard
        #expect(!station.inputs.companion.isOffline)
        #expect(initial.wEngines.map(\.name).contains("Deep Sea Visitor"))

        station.tick()
        station.inputs.companion.isLoadingCycle.toggle()
        #expect(station.codexBoard == initial)
        #expect(station.codexBoardMemo.buildCount == 1)

        station.inputs.companion.isOffline = true
        #expect(station.codexBoard == initial)
        #expect(station.codexBoardMemo.buildCount == 1)
    }

    @Test func codexReusesItsBoardAndSearchUntilACodexInputChanges() async throws {
        let station = try await openScene(.codex)
        await station.loadBossIntel(named: "Dead End Butcher")
        await station.loadWEngine(id: nil, name: "Deep Sea Visitor")
        await station.loadDriveDisc(id: nil, name: "Astral Voice")
        let uid = try #require(station.inputs.uid)
        let agent = try #require(station.inputs.roster?.agents?.value.first?.id)
        #expect(!station.inputs.companion.bossesByKey.isEmpty)
        #expect(!station.inputs.companion.wEnginesByID.isEmpty)
        #expect(!station.inputs.companion.driveDiscsByID.isEmpty)
        #expect(!station.inputs.companion.recentAssaultBriefs.isEmpty)
        #expect(station.inputs.companion.currentAssaultBrief != nil)
        #expect(!station.inputs.archive.endgame.assaultCycles(of: uid).isEmpty)

        let queries = [CodexSearchQuery(category: .bosses), CodexSearchQuery(category: .bosses, text: "Butcher"),
                       CodexSearchQuery(category: .wEngines, text: "Deep Sea"),
                       CodexSearchQuery(category: .driveDiscs, text: "Monster Duet")]
        func results(_ engine: CodexSearchEngine) -> [String] {
            queries.map { let found = engine.search($0); return "\(found.totalCount) \(found.matches)" }
        }
        _ = station.codex
        var builds = station.codexBoardMemo.buildCount
        func expectCodex(rebuilt: Bool, _ change: Comment) {
            let codex = station.codex
            builds += rebuilt ? 1 : 0
            #expect(station.codexBoardMemo.buildCount == builds, change)
            #expect(station.codexBoard == codex.board, change)
            #expect(codex.board == CodexBoard(station.inputs), change)
            #expect(results(codex.engine) == results(CodexSearchEngine(station.inputs)), change)
        }

        expectCodex(rebuilt: false, "a second read")
        station.inputs.now.addTimeInterval(60)
        expectCodex(rebuilt: false, "the clock")
        station.inputs.companion.wEnginesByID.removeAll()
        expectCodex(rebuilt: true, "W-Engine intel")
        station.inputs.companion.driveDiscsByID.removeAll()
        expectCodex(rebuilt: true, "Drive Disc intel")
        station.inputs.companion.bossesByKey.removeAll()
        expectCodex(rebuilt: true, "boss intel")
        station.inputs.remoteArt.toggle()
        expectCodex(rebuilt: true, "remote art")
        station.inputs.companion.isOffline = true
        expectCodex(rebuilt: false, "offline")
        station.inputs.archive.roster.setStarred(!(station.inputs.roster?.isStarred(agent) ?? false), agent: agent, for: uid)
        expectCodex(rebuilt: true, "the roster")
        station.inputs.companion.recentAssaultBriefs.removeAll()
        expectCodex(rebuilt: true, "recent cycles")
        station.inputs.companion.currentAssaultBrief = nil
        expectCodex(rebuilt: true, "the current cycle")
        station.inputs.archive.endgame = EndgameArchive()
        expectCodex(rebuilt: true, "this account's archived cycles")
        let catalog = station.inputs.catalog
        station.inputs.catalog = try PublicCatalog(generatedAt: catalog.generatedAt.addingTimeInterval(1), agents: catalog.agents,
                                                   wEngines: catalog.wEngines, bangboos: catalog.bangboos,
                                                   discSets: catalog.discSets, coming: catalog.coming,
                                                   codes: catalog.codes, endgame: catalog.endgame)
        expectCodex(rebuilt: true, "the catalog")
        station.inputs.account = .none
        expectCodex(rebuilt: true, "signing out")
        station.inputs.fallbackRegion = station.inputs.region == .asia ? .europe : .asia
        expectCodex(rebuilt: true, "the region")
    }

    @Test func agentsMemoReusesRosterUntilAnUpcomingBannerOpens() async throws {
        let station = try await openScene(.pulls)
        station.inputs.now.addTimeInterval(-60)
        let initial = station.agentsBoard
        let schedule = SignalBannerSchedule(station.inputs.banners?.content ?? [],
                                            region: station.inputs.region, at: station.inputs.now)
        let opening = try #require(schedule.next)

        station.tick()
        station.inputs.isReading.toggle()
        #expect(station.agentsBoard == initial)
        #expect(station.agentsBoardMemo.buildCount == 1)

        station.inputs.now = opening.interval.start
        let opened = station.agentsBoard
        #expect(opened == AgentsBoard(station.inputs))
        #expect(opened.coming != initial.coming)
        #expect(station.agentsBoardMemo.buildCount == 2)
    }

    @Test func firstPullsReadDefersOdds() async throws {
        let station = try await openScene(.pulls)
        let initial = station.pullsBoard()
        #expect(initial.wallet.now == 84)
        #expect(initial.odds?.now.budget == nil)
        await station.setWallet(try #require(PullWallet(polychromes: 320, encryptedMasterTapes: 1)))
        await station.preparePullsOdds(initial.simulation)
        #expect(station.pullsBoardMemo.buildCount == 0)
        let updated = station.pullsBoard()
        await station.preparePullsOdds(updated.simulation)
        #expect(station.pullsBoard().odds?.now.budget == 3)
    }

    @Test func firstHistoryReadDefersPercentile() async throws {
        let station = try await openScene(.pulls)
        let initial = PullsHistoryBoard(station.inputs, channel: .exclusive)
        #expect(initial.sRanks.count == 7)
        #expect(initial.percentile == nil)
        let input = try #require(initial.percentileInput)
        let result = await PullsHistoryBoard.Percentile.calculate(input)
        #expect(PullsHistoryBoard(station.inputs, channel: .stable, result: result).percentile == nil)
        #expect(PullsHistoryBoard(station.inputs, channel: .exclusive, result: result).percentile == 29)
    }

    @Test func agentsAndCodexUseTheSameLoadedIdentityTables() async throws {
        let services = try PublicFixture.services(for: .agentsEnkaOnly)
        let files = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "StationCore/Tests/StationCoreTests/Fixtures/Enka/tables-update")
        let cache = services.companionCacheDirectory.appending(path: "EnkaTables")
        try FileManager.default.createDirectory(at: services.companionCacheDirectory, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: files, to: cache)
        let station = PublicStation(services: services)
        await station.openArchiveIfNeeded()
        await station.readAgents(force: true)
        try FileManager.default.moveItem(at: cache, to: cache.appendingPathExtension("previous"))
        await station.loadWEngine(id: 19991, name: "Fixture Engine")
        #expect(station.inputs.companion.wEnginesByID[19991]?.name == "Fixture Engine")
    }

    @Test func pullsMemoReusesCalculationDuringClockTicks() async throws {
        let station = try await openScene(.pulls)
        station.inputs.now.addTimeInterval(-60)
        await station.preparePullsOdds(station.pullsBoard().simulation)
        let initial = station.pullsBoard()

        station.inputs.isReading.toggle()
        #expect(station.pullsBoard() == initial)
        #expect(station.pullsBoardMemo.buildCount == 1)

        station.tick()
        let current = station.pullsBoard()
        #expect(current.odds == initial.odds)
        let expectedBoard = await PullsBoard(station.inputs)
        #expect(current == expectedBoard)
        #expect(station.pullsBoardMemo.buildCount == 1)

        let horizon = day("2026-12-30")
        await station.preparePullsOdds(station.pullsBoard(horizon: horizon).simulation, horizon: horizon)
        #expect(station.pullsBoard(horizon: horizon).wallet.horizon == horizon)
        #expect(station.pullsBoardMemo.buildCount == 2)

        let schedule = SignalBannerSchedule(station.inputs.banners?.content ?? [],
                                            region: station.inputs.region, at: station.inputs.now)
        let opening = try #require(schedule.next)
        station.inputs.now = opening.interval.start
        await station.preparePullsOdds(station.pullsBoard().simulation)
        let next = station.pullsBoard()
        #expect(next.onNow?.detail.hasPrefix("Phase 2") == true)
        let expectedNext = await PullsBoard(station.inputs)
        #expect(next == expectedNext)
    }

    @Test func stationTickUpdatesEventsAndEndgameCountdowns() async throws {
        let station = try await openScene(.events)
        station.inputs.now.addTimeInterval(-86_400)
        #expect(EventsBoard(station.inputs).version?.daysLeft == 36)
        let endgame = EndgameBoard(station.inputs)

        station.tick()
        #expect(EventsBoard(station.inputs).version?.daysLeft == 35)
        #expect(EndgameBoard(station.inputs).readout != endgame.readout)
    }

    @Test func codexEquipmentCountsMatchTheRoster() async throws {
        let station = try await openScene(.codex)
        await station.readAgents()
        let roster = try #require(station.inputs.roster)
        let builds = roster.builtAgents.compactMap { roster.build(of: $0)?.value }
        let board = CodexBoard(station.inputs)

        #expect(builds.contains { $0.engine != nil })
        #expect(builds.contains { Set($0.discs.map(\.setID)).count < $0.discs.count })
        for row in board.wEngines {
            #expect(row.equippedCount == builds.count { $0.engine?.id == row.id })
        }
        for row in board.driveDiscs {
            #expect(row.equippedCount == builds.count { build in build.discs.contains { $0.setID == row.id } })
        }
    }

    @Test(arguments: [
        (ServerRegion.america, "Thu Dec 31, 6:42 PM", "Dec 2026"),
        (.europe, "Fri Jan 1, 12:42 AM", "Jan 2027"),
        (.asia, "Fri Jan 1, 7:42 AM", "Jan 2027"),
        (.twHKMO, "Fri Jan 1, 7:42 AM", "Jan 2027"),
    ])
    func datesKeepTheirServerWallTime(region: ServerRegion, endgame: String, monthYear: String) {
        let date = america(12, 31, 18, 42)
        #expect(EndgameFormat(region: region).weekdayDayTime(date) == endgame)
        #expect(PullsFormat(region: region).monthYear(date) == monthYear)
        #expect(PullsFormat(region: region).day(day("2026-12-31")) == "Dec 31")
    }

    @Test func fixturePullsKeepTheAmericaWallTimeOnTheWire() throws {
        let record = PullRecord(id: PullID(rawValue: 1), channel: .exclusive, itemID: 1011,
                                name: "Anby", kind: .agent, rarity: .a, time: america(12, 31, 18, 42, 1))
        let wire = try #require(JSONSerialization.jsonObject(with: PublicFixture.gachaLog([record], uid: "42",
                                                                                          page: 1, size: 20)) as? [String: Any])
        let data = try #require(wire["data"] as? [String: Any])
        let rows = try #require(data["list"] as? [[String: String]])
        #expect(rows.map { $0["time"] } == ["2026-12-31 18:42:01"])
    }
}
