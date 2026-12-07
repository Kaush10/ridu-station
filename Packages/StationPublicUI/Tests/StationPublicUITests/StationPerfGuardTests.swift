import Foundation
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

    @Test func liveServicesUseThePublishedCatalog() {
        let url = PublicServices.live().catalogURL
        #expect(url == PublicCatalog.defaultOTAURL)
    }

    @Test func codexMemoSurvivesClockAndLoadingChanges() async throws {
        let station = try await openScene(.codex)
        station.inputs.now.addTimeInterval(-60)
        let initial = station.codexBoard
        #expect(!initial.isOffline)
        #expect(initial.filteredWEngines(CodexQuery(text: "Deep Sea")).map(\.name) == ["Deep Sea Visitor"])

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
    }

    @Test func firstHistoryReadDefersPercentile() async throws {
        let station = try await openScene(.pulls)
        let initial = PullsHistoryBoard(station.inputs, channel: .exclusive)
        #expect(initial.rowsMeta == "7 in 548 pulls")
        #expect(initial.percentile == nil)
    }

    @Test func mainActorEnkaClientsReceivePreparedTables() throws {
        let sources = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Sources/StationPublicUI/Station")
        for file in ["PublicStation+Agents.swift", "PublicStation+Account.swift", "PublicStation+Companion.swift"] {
            let source = try String(contentsOf: sources.appending(path: file), encoding: .utf8)
            for line in source.components(separatedBy: .newlines) where line.contains("EnkaZZZClient(") {
                #expect(!line.contains("tables: .bundled"))
            }
        }
    }

    @Test func pullsMemoReusesCalculationDuringClockTicks() async throws {
        let station = try await openScene(.pulls)
        station.inputs.now.addTimeInterval(-60)
        let initial = station.pullsBoard()

        station.inputs.isReading.toggle()
        #expect(station.pullsBoard() == initial)
        #expect(station.pullsBoardMemo.buildCount == 1)

        station.tick()
        let current = station.pullsBoard()
        #expect(current.odds == initial.odds)
        #expect(current == PullsBoard(station.inputs))
        #expect(station.pullsBoardMemo.buildCount == 1)

        let horizon = day("2026-12-30")
        #expect(station.pullsBoard(horizon: horizon).wallet.horizon == horizon)
        #expect(station.pullsBoardMemo.buildCount == 2)

        let schedule = SignalBannerSchedule(station.inputs.banners?.content ?? [],
                                            region: station.inputs.region, at: station.inputs.now)
        let opening = try #require(schedule.next)
        station.inputs.now = opening.interval.start
        let next = station.pullsBoard()
        #expect(next.onNow?.detail.hasPrefix("Phase 2") == true)
        #expect(next == PullsBoard(station.inputs))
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
