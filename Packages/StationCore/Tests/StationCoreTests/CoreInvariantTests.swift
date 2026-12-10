import Foundation
import Testing
@testable import StationCore

struct CoreInvariantTests {
    #if os(macOS)
    @Test func acceptedBalancesHaveSaturatingTotals() async {
        await #expect(processExitsWith: .success) {
            let wallet = PullWallet(polychromes: 160, encryptedMasterTapes: Int.max, residualSignal: 20)!
            if wallet.limitedPulls != Int.max || wallet.totalLimitedPullsWithResidualSignal != Int.max { exit(1) }
        }
    }
    #endif

    @Test func noTapeCanBeBoughtBeforeTheSecondGoal() throws {
        // Both featured items are guaranteed. At most two non-S results can occur,
        // worth eight signal apiece. Starting from zero cannot buy a 20-signal tape.
        let result = try PullSimulationEngine().solve(
            goals: [.generic(channel: .exclusive), .generic(channel: .wEngine)],
            pity: [.exclusive: .init(pulls: 88, guaranteed: true), .wEngine: .init(pulls: 78, guaranteed: true)],
            budget: 3, startingResidualSignal: 0, cashbackProfile: .early)
        let exact = 0.99789625
        #expect(abs(result.rawProbability(within: 3) - exact) < 1e-12)
        let cashback = result.cashbackProbability(within: 3)
        #expect(abs(cashback - exact) < 1e-12)
        #expect(result.refundDistribution.expectedRefundedPulls == 0)
        #expect(abs(result.cashbackOutcome.milestoneStopProbabilities[2] - exact) < 1e-12)
    }

    @Test func failedScheduleDoesNotRetireTheLastKnownCycle() async throws {
        let role = HoYoLABFixtures.america
        var archive = EndgameArchive()
        for failPrevious in [false, true] {
            let server = StubServer { request in
                if failPrevious, request.url.path().hasSuffix("/hadal_info_v2"), request.query("schedule_type") == "2" {
                    return .json("{}", status: 500)
                }
                return RefreshTests.routed(request)
            }
            let result = await HoYoLABFixtures.client(server).refresh(role, gate: .open)
            for case .shiyu(let cycles, let complete) in result.reads {
                let readAt = StoreFixtures.now.addingTimeInterval(failPrevious ? 1 : 0)
                archive.recordShiyuRead(cycles, for: role.uid, readAt: readAt, complete: complete)
            }
            let list = archive.shiyuCycles(of: role.uid)
            #expect(list.count == 2)
            #expect(list[1].availability == .onThisPhoneAndHoYoLAB)
        }
    }

    @Test func wrongLedgerMonthLeavesHistoryRetryable() async throws {
        let role = HoYoLABFixtures.america
        let server = StubServer { request in
            if request.url.lastPathComponent == "month_info" {
                return .json(#"{"retcode":0,"data":{"optional_month":["202612","202611"]}}"#)
            }
            return .json(#"{"retcode":0,"data":{"data_month":"202612","current_page":1,"total":0,"list":[]}}"#)
        }
        let history = try #require(await HoYoLABFixtures.client(server).activityBackfill(for: role, includeCheckInHistory: false))
        var matrix = PlayActivityMatrix()
        matrix.mergeBackfill(history, for: role.uid)
        #expect(server.requests.compactMap { $0.query("month") }.contains("202611"))
        #expect(matrix.needsBackfill(for: role.uid))
    }

    @Test func separateStoreHandlesPreserveBothCommittedPulls() async throws {
        let folder = TemporaryFolder()
        let first = try StationPublicStore(folder: folder.url)
        let second = try StationPublicStore(folder: folder.url)
        let uid = StoreFixtures.uid
        try await first.update { _ = $0.pulls.merge([StoreFixtures.pull(1)], for: uid) }
        let check = try StationPublicStore(folder: folder.url)
        #expect(await check.archive.pulls.history(of: uid).records.count == 1)
        try await second.update { _ = $0.pulls.merge([StoreFixtures.pull(2)], for: uid) }
        let reopened = try StationPublicStore(folder: folder.url)
        let records = await reopened.archive.pulls.history(of: uid).records
        #expect(records == [StoreFixtures.pull(1), StoreFixtures.pull(2)])

        async let third: Void = first.update { _ = $0.pulls.merge([StoreFixtures.pull(3)], for: uid) }
        async let fourth: Void = second.update { _ = $0.pulls.merge([StoreFixtures.pull(4)], for: uid) }
        _ = try await (third, fourth)
        let afterConcurrentWrites = try StationPublicStore(folder: folder.url)
        #expect(await afterConcurrentWrites.archive.pulls.history(of: uid).records.map(\.id.rawValue) == [1, 2, 3, 4])
    }

    @Test func racingHandlesAndAliasesKeepEveryPull() async throws {
        let folder = TemporaryFolder()
        let alias = TemporaryFolder()
        let first = try StationPublicStore(folder: folder.url)
        try FileManager.default.createSymbolicLink(at: alias.url, withDestinationURL: folder.url)
        let stores = [first, try StationPublicStore(folder: folder.url),
                      try StationPublicStore(folder: alias.url), try StationPublicStore(folder: alias.url)]
        let uid = StoreFixtures.uid
        try await withThrowingTaskGroup { group in
            for (index, store) in stores.enumerated() {
                group.addTask {
                    for step in 0..<25 {
                        try await store.update { _ = $0.pulls.merge([StoreFixtures.pull(UInt64(index * 25 + step + 1))], for: uid) }
                    }
                }
            }
            try await group.waitForAll()
        }
        let reopened = try StationPublicStore(folder: folder.url)
        #expect(await reopened.archive.pulls.history(of: uid).records.map(\.id.rawValue) == Array(1...100))
    }

    @Test func migrationWithTargetAliasPreservesHistory() async throws {
        let folder = TemporaryFolder()
        let store = try StationPublicStore(folder: folder.url)
        let uid = StoreFixtures.uid
        try await store.update { _ = $0.pulls.merge([StoreFixtures.pull(1)], for: uid) }
        #expect(folder.bytes("archive.json") != nil)
        let alias = folder.file("alias")
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: folder.url)
        let migrated = try StationPublicStore(folder: folder.url, migratingFrom: [alias])
        #expect(await migrated.archive.pulls.history(of: uid).records.count == 1)
        #expect(folder.bytes("archive.json") != nil)
    }

    @Test func aLedgerRowBeforeTheFirstServerResetStillRecordsItsGameDay() async throws {
        let role = HoYoLABFixtures.america
        let server = StubServer { req in
            if req.url.lastPathComponent == "month_info" { return .json(#"{"retcode":0,"data":{"data_month":"202612"}}"#) }
            // Dec 1 at 08:00 UTC is Dec 1 in the ledger, Nov 30 in America's game calendar.
            return .json(#"{"retcode":0,"data":{"data_month":"202612","list":[{"id":"1","time":"2026-12-01T08:00:00Z","num":60,"action":"daily_activity_rewards"}]}}"#)
        }
        let history = try #require(await HoYoLABFixtures.client(server).activityBackfill(for: role, includeCheckInHistory: false))
        var matrix = PlayActivityMatrix()
        matrix.mergeBackfill(history, for: role.uid)
        #expect(!matrix.needsBackfill(for: role.uid))
        let day = try #require(GameDay("2026-11-30"))
        #expect(matrix.state(of: role.uid, on: day) == .dailiesComplete)
    }

    @Test func fallbackShiyuDoesNotAdvanceBeforeTheServerReset() throws {
        for (region, time) in [(ServerRegion.america, "2026-12-11T09:00:00Z"),
                               (.europe, "2026-12-11T03:00:00Z"),
                               (.asia, "2026-12-10T20:00:00Z"),
                               (.twHKMO, "2026-12-10T20:00:00Z")] {
            let boundary = HoYoLABFixtures.time(time)
            let catalog = CatalogEndgame.none
            let before = catalog.shiyuWindow(at: boundary.addingTimeInterval(-2), on: region)
            #expect(before.opens < boundary)
            #expect(catalog.shiyuWindow(at: boundary, on: region).opens == boundary)
            let lastSecond = catalog.shiyuWindow(at: boundary.addingTimeInterval(-1), on: region)
            #expect(lastSecond.opens == before.opens)
        }
    }
}
