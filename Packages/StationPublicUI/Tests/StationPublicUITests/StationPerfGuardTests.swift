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

    @Test func codexMemoSurvivesClockAndLoadingChanges() async throws {
        let station = try await openScene(.codex)
        station.inputs.now.addTimeInterval(-60)
        let initial = station.codexBoard
        #expect(!initial.isOffline)
        #expect(initial.wEngines.map(\.name).contains("Deep Sea Visitor"))

        station.tick()
        station.inputs.companion.isLoadingCycle.toggle()
        #expect(station.codexBoard == initial)
        #expect(station.codexBoardMemo.buildCount == 1)

        station.inputs.companion.isOffline = true
        #expect(station.codexBoard.isOffline)
        #expect(station.codexBoardMemo.buildCount == 2)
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
        #expect(initial.rowsMeta == "7 in 548 pulls")
        #expect(initial.percentile == nil)
        let input = try #require(initial.percentileInput)
        let result = await PullsHistoryBoard.Percentile.calculate(input)
        #expect(PullsHistoryBoard(station.inputs, channel: .stable, result: result).percentile == nil)
        #expect(PullsHistoryBoard(station.inputs, channel: .exclusive, result: result).percentile == 37)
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
        (ServerRegion.america, "18:42", "Thu Dec 31, 6:42 PM", "Dec 2026"),
        (.europe, "00:42", "Fri Jan 1, 12:42 AM", "Jan 2027"),
        (.asia, "07:42", "Fri Jan 1, 7:42 AM", "Jan 2027"),
        (.twHKMO, "07:42", "Fri Jan 1, 7:42 AM", "Jan 2027"),
    ])
    func datesKeepTheirServerWallTime(region: ServerRegion, time: String, endgame: String, monthYear: String) {
        let date = america(12, 31, 18, 42)
        #expect(CodexFormat.savedTime(date, timeZone: region.timeZone) == time)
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
