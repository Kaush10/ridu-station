import Foundation
import Synchronization
import Testing
@testable import StationCore

/// Corrupt clocks and corrupt HoYoLAB answers must end in a clamped value or a thrown error, never a trap, a wasted
/// request, or a wait the server chose.
struct HoYoLABHardeningTests {
    private let now = HoYoLABFixtures.fixtureNow
    private let role = HoYoLABFixtures.america

    // MARK: - Dates no integer holds

    @Test func dynamicSecretSignsATimeNoIntegerHolds() {
        let cases: [(seconds: TimeInterval, timestamp: Int64)] = [
            (TimeInterval.infinity, Int64.max), (-TimeInterval.infinity, Int64.min), (TimeInterval.nan, 0),
            (TimeInterval.greatestFiniteMagnitude, Int64.max), (-TimeInterval.greatestFiniteMagnitude, Int64.min),
            (1e19, Int64.max), (-1e19, Int64.min),
        ]
        for (seconds, timestamp) in cases {
            let secret = HoYoLABDynamicSecret(now: { Date(timeIntervalSince1970: seconds) }, nonce: { 0x0A1B2C })
            let parts = secret.header().split(separator: ",").map(String.init)
            #expect(parts.count == 3, "\(seconds)")
            #expect(parts.first == String(timestamp), "\(seconds)")
            #expect(parts.last?.count == 32, "\(seconds)")
        }
    }

    /// Milliseconds overflow `Int64` at a date whose seconds still fit, so the redemption stamp needs its own clamp.
    @Test func redemptionStampsATimeNoIntegerHolds() async throws {
        let code = try #require(CodeRedemption.Code(rawValue: "ZZZ2026FIXTURE"))
        let cases: [(seconds: TimeInterval, stamp: Int64)] = [
            (1e17, Int64.max), (-1e17, Int64.min), (TimeInterval.infinity, Int64.max),
            (-TimeInterval.infinity, Int64.min), (TimeInterval.nan, 0),
        ]
        for (seconds, stamp) in cases {
            let server = StubServer { _ in .json(#"{"retcode":0,"message":"OK","data":null}"#) }
            let client = HoYoLABFixtures.client(server, now: Date(timeIntervalSince1970: seconds))
            #expect(await client.redeem(code, for: role) == .redeemed, "\(seconds)")
            #expect(server.requests.first?.query("t") == String(stamp), "\(seconds)")
        }
    }

    // MARK: - Activity history

    /// The oldest month opens at its first midnight in UTC+8, which is 16:00 UTC the day before.
    @Test(arguments: [("2026-11-30T15:59:59Z", false), ("2026-11-30T16:00:00Z", true)])
    func backfillWindowOpensAtTheOldestMonthsFirstMidnight(time: String, counted: Bool) async throws {
        let server = StubServer { request in
            switch request.url.lastPathComponent {
            case "month_info":
                .json(#"{"retcode":0,"data":{"optional_month":["202612"]}}"#)
            default:
                .json(#"""
                {"retcode":0,"data":{"data_month":"202612","list":[
                    {"id":"1","time":"\#(time)","num":10,"action":"event_rewards"}
                ]}}
                """#)
            }
        }
        let client = HoYoLABFixtures.client(server)
        let result = try #require(await client.activityBackfill(for: role, includeCheckInHistory: false))
        let day = try #require(GameDay("2026-11-30"))
        let expected: [GameDay: PlayActivityBackfill.Day] = counted ? [day: .partial] : [:]
        #expect(result.days == expected)
    }

    @Test func anEmptyHistoryPageEndsPagingHoweverMuchTheServerSaysIsLeft() async throws {
        let server = StubServer { request in
            switch request.url.lastPathComponent {
            case "month_info":
                .json(#"{"retcode":0,"data":{"optional_month":["202612"]}}"#)
            case "month_detail":
                .json(#"{"retcode":0,"data":{"data_month":"202612","has_more":true,"total":500,"list":[]}}"#)
            default:
                .json(#"{"retcode":0,"data":{"has_more":true,"total":500,"list":[]}}"#)
            }
        }
        let result = try #require(await HoYoLABFixtures.client(server).activityBackfill(for: role))
        #expect(result.days.isEmpty)
        #expect(result.completedVersion == PlayActivityBackfill.version)
        #expect(server.requests.map { $0.url.lastPathComponent } == ["month_info", "month_detail", "award"])
    }

    @Test func rowsReadBeforeAnEmptyPageAreKept() async throws {
        let server = StubServer { request in
            switch (request.url.lastPathComponent, request.query("current_page")) {
            case ("month_info", _):
                .json(#"{"retcode":0,"data":{"optional_month":["202612"]}}"#)
            case ("month_detail", "1"):
                .json(#"""
                {"retcode":0,"data":{"data_month":"202612","current_page":1,"has_more":true,"list":[
                    {"id":"1","time":"2026-12-02T12:00:00Z","num":10,"action":"event_rewards"}
                ]}}
                """#)
            default:
                .json(#"{"retcode":0,"data":{"data_month":"202612","has_more":true,"list":[]}}"#)
            }
        }
        let client = HoYoLABFixtures.client(server)
        let result = try #require(await client.activityBackfill(for: role, includeCheckInHistory: false))
        let day = try #require(GameDay("2026-12-02"))
        #expect(result.days == [day: .partial])
        #expect(result.completedVersion == PlayActivityBackfill.version)
        #expect(server.requests.compactMap { $0.query("current_page") } == ["1", "2"])
    }

    @Test func cancellingMidHistoryStopsBeforeTheNextPage() async {
        let running = RunningRead()
        let server = StubServer { request in
            if request.url.lastPathComponent == "month_info" {
                return .json(#"{"retcode":0,"data":{"optional_month":["202612"]}}"#)
            }
            running.cancel()
            return .json(#"""
            {"retcode":0,"data":{"data_month":"202612","has_more":true,"list":[
                {"id":"1","time":"2026-12-02T12:00:00Z","num":10,"action":"event_rewards"}
            ]}}
            """#)
        }
        let client = HoYoLABFixtures.client(server)
        let role = HoYoLABFixtures.america
        // The read waits for this signal, so the stub always finds the task it has to cancel.
        let (held, hold) = AsyncStream<Void>.makeStream()
        let task = Task<HoYoLABActivityRead, Never> {
            for await _ in held { break }
            return await client.readActivityHistory(for: role, includeCheckInHistory: true)
        }
        running.hold(task)
        hold.yield()
        let read = await task.value
        #expect(read.backfill == nil)
        #expect(read.globalFailure == nil)
        #expect(server.requests.map { $0.url.lastPathComponent } == ["month_info", "month_detail"])
    }

    @Test(arguments: ["9223372036854775807", "-9223372036854775808", "99999999999999", "-99999999999999"])
    func historyRejectsUnixSecondsOutsideTheSupportedCalendar(text: String) {
        #expect(HoYoLABPublicClient.historyInstant(text) == nil)
    }

    @Test(arguments: ["1796288340", "2026-12-03 16:59:00", "2026-12-03T08:59:00Z"])
    func historyStillReadsEveryTimeFormat(text: String) {
        #expect(HoYoLABPublicClient.historyInstant(text) == HoYoLABFixtures.time("2026-12-03T08:59:00Z"))
    }

    @Test func aLedgerRowDatedOutsideTheCalendarLeavesNoDay() async throws {
        let server = StubServer { request in
            switch request.url.lastPathComponent {
            case "month_info":
                .json(#"{"retcode":0,"data":{"optional_month":["202612"]}}"#)
            default:
                .json(#"""
                {"retcode":0,"data":{"data_month":"202612","list":[
                    {"id":"1","time":"9223372036854775807","num":60,"action":"daily_activity_rewards"},
                    {"id":"2","time":"-9223372036854775808","num":60,"action":"daily_activity_rewards"}
                ]}}
                """#)
            }
        }
        let client = HoYoLABFixtures.client(server)
        let result = try #require(await client.activityBackfill(for: role, includeCheckInHistory: false))
        #expect(result.days.isEmpty)
        #expect(result.completedVersion == PlayActivityBackfill.version)
    }

    // MARK: - Ledger

    @Test func aMonthTheLedgerListsTwiceIsOfferedOnce() async throws {
        let server = StubServer { _ in
            .json(#"""
            {"retcode":0,"message":"OK","data":{"data_month":"202612",
             "optional_month":["202612","202610","202611","202612","202610"],
             "month_data":{"list":[{"data_type":"PolychromesData","count":3140}]}}}
            """#)
        }
        let october = try #require(PolychromeLedger.MonthID(year: 2026, month: 10))
        let november = try #require(PolychromeLedger.MonthID(year: 2026, month: 11))
        let december = try #require(PolychromeLedger.MonthID(year: 2026, month: 12))
        let ledger = await HoYoLABFixtures.client(server).polychromeLedger(for: role)
        #expect(ledger == .available(.init(month: december, polychromes: 3140, masterTapes: nil, boopons: nil, sources: [],
                                           availableMonths: [october, november, december])))
    }

    // MARK: - Today

    @Test(arguments: [
        (#""vitality":{"max":400,"current":400}"#, #""vitality":{"max":400,"current":-1}"#),
        (#""vitality":{"max":400,"current":400}"#, #""vitality":{"max":-400,"current":0}"#),
        (#""weekly_task":{"refresh_time":238740,"cur_point":700,"max_point":1300}"#,
         #""weekly_task":{"refresh_time":238740,"cur_point":-700,"max_point":1300}"#),
        (#""weekly_task":{"refresh_time":238740,"cur_point":700,"max_point":1300}"#,
         #""weekly_task":{"refresh_time":238740,"cur_point":0,"max_point":-1300}"#),
        (#""bounty_commission":{"num":2,"total":4,"refresh_time":238740}"#,
         #""bounty_commission":{"num":-2,"total":4,"refresh_time":238740}"#),
        (#""bounty_commission":{"num":2,"total":4,"refresh_time":238740}"#,
         #""bounty_commission":{"num":0,"total":-4,"refresh_time":238740}"#),
    ])
    func todayRejectsANegativeMeter(field: String, corrupt: String) async throws {
        let fixture = try Fixture.data("HoYoLAB/note.json")
        let note = String(decoding: fixture, as: UTF8.self)
        try #require(note.contains(field))
        let server = StubServer { _ in .json(note.replacingOccurrences(of: field, with: corrupt)) }
        let client = HoYoLABFixtures.client(server)
        await #expect(throws: HoYoLABError.decodeError) {
            try await client.today(for: HoYoLABFixtures.america)
        }
    }

    @Test func todayStillReadsAnEmptyMeter() async throws {
        let field = #""vitality":{"max":400,"current":400}"#
        let fixture = try Fixture.data("HoYoLAB/note.json")
        let note = String(decoding: fixture, as: UTF8.self)
        try #require(note.contains(field))
        let server = StubServer { _ in
            .json(note.replacingOccurrences(of: field, with: #""vitality":{"max":0,"current":0}"#))
        }
        let today = try await HoYoLABFixtures.client(server).today(for: role)
        #expect(today.engagement == TodaySnapshot.Meter(current: 0, max: 0))
    }

    // MARK: - Read gate

    @Test(arguments: [
        (-3_600.0, 1_800.0), (0.0, 1_800.0), (60.0, 60.0), (86_400.0, 86_400.0), (86_401.0, 86_400.0),
        (2_592_000.0, 86_400.0),
    ])
    func aMaintenanceWaitEndsAfterNowAndWithinADay(endsIn: TimeInterval, wait: TimeInterval) {
        let error = HoYoLABError.maintenance(endsAt: now.addingTimeInterval(endsIn))
        let gate = HoYoLABReadGate.open.on(.readFailed(error, at: now))
        #expect(gate == .retryLater(error, at: now.addingTimeInterval(wait)))
        #expect(!gate.allowsBackgroundRead(at: now))
        #expect(!gate.allowsBackgroundRead(at: now.addingTimeInterval(wait - 1)))
        #expect(gate.allowsBackgroundRead(at: now.addingTimeInterval(wait)))
    }

    @Test func aMaintenanceEndFarOutsideTheCalendarStillGivesAWait() {
        let cases: [(endsAt: Date, wait: TimeInterval)] = [
            (Date.distantPast, 1_800), (Date.distantFuture, 86_400),
            (Date(timeIntervalSince1970: -TimeInterval.infinity), 1_800),
            (Date(timeIntervalSince1970: TimeInterval.infinity), 86_400),
            (Date(timeIntervalSince1970: TimeInterval.nan), 1_800),
        ]
        for (endsAt, wait) in cases {
            let gate = HoYoLABReadGate.open.on(.readFailed(.maintenance(endsAt: endsAt), at: now))
            guard case .retryLater(_, let at) = gate else {
                Issue.record("Expected a \(wait) second wait, got \(gate)")
                continue
            }
            #expect(at == now.addingTimeInterval(wait), "\(endsAt.timeIntervalSince1970)")
            #expect(!gate.allowsBackgroundRead(at: now), "\(endsAt.timeIntervalSince1970)")
        }
    }

    // MARK: - Redirects

    @Test(arguments: ["HTTPS://sg-public-api.hoyolab.com/note", "Https://public-operation-nap.hoyoverse.com/note"])
    func aRedirectSchemeMatchesWhateverItsCase(target: String) async throws {
        let server = StubServer { request in
            request.url.path().hasSuffix("/api/zzz/note") ? .redirect(to: target) : HoYoLABFixtures.json("note")
        }
        _ = try await HoYoLABFixtures.client(server).today(for: role)
        #expect(server.requests.count == 2)
        #expect(server.requests.last?.url.absoluteString.lowercased() == target.lowercased())
    }

    @Test(arguments: ["HTTP://sg-act-public-api.hoyolab.com/note", "HTTPS://example.com/note",
                      "HTTPS://hoyolab.com.example.com/note"])
    func anUppercaseSchemeDoesNotWidenTheRedirectAllowlist(target: String) async {
        let server = StubServer { request in
            request.url.path().hasSuffix("/api/zzz/note") ? .redirect(to: target) : HoYoLABFixtures.json("note")
        }
        let client = HoYoLABFixtures.client(server)
        await #expect(throws: HoYoLABError.self) {
            try await client.today(for: HoYoLABFixtures.america)
        }
        #expect(server.requests.map { $0.url.host() } == ["sg-act-public-api.hoyolab.com"])
    }

    // MARK: - Endpoints

    @Test func everyEndpointKeepsItsExactURL() {
        let record = "https://sg-act-public-api.hoyolab.com/event/game_record_zzz/api/zzz"
        let reads: [(endpoint: HoYoLABEndpoint.Read, url: String)] = [
            (.gameRoles, "https://api-account-os.hoyolab.com/binding/api/getUserGameRolesByCookie?game_biz=nap_global"),
            (.note, "\(record)/note"), (.index, "\(record)/index"), (.agents, "\(record)/avatar/basic"),
            (.bangboos, "\(record)/buddy/info"), (.agentDetail, "\(record)/avatar/info"),
            (.shiyu, "\(record)/hadal_info_v2"), (.assault, "\(record)/hadal_mem_detail_v2"),
        ]
        for (endpoint, url) in reads {
            #expect(endpoint.url.absoluteString == url)
        }
        let checkIn = "https://sg-public-api.hoyolab.com/event/luna/zzz/os"
        let ledger = "https://sg-public-api.hoyolab.com/event/nap_ledger"
        let actions: [(endpoint: HoYoLABEndpoint.Action, url: String)] = [
            (.checkInStatus, "\(checkIn)/info"), (.checkInRewards, "\(checkIn)/home"),
            (.checkInHistory, "\(checkIn)/award"), (.checkInSign, "\(checkIn)/sign"),
            (.redeemCode, "https://public-operation-nap.hoyoverse.com/common/apicdkey/api/webExchangeCdkeyHyl"),
            (.ledgerMonth, "\(ledger)/month_info"), (.ledgerDetail, "\(ledger)/month_detail"),
        ]
        for (endpoint, url) in actions {
            #expect(endpoint.url.absoluteString == url)
        }
    }

    @Test func fastNoteAndBuildsParsersMatchStandardDecoderAndFallbackOnEdgePayloads() async throws {
        let noteFixture = try Fixture.data("HoYoLAB/note.json")
        let noteText = String(decoding: noteFixture, as: UTF8.self)
        let noteStandard = try await HoYoLABFixtures.client(StubServer { _ in .json(noteText) }).today(for: role)
        let noteEscaped = noteText.replacingOccurrences(of: #""member_card""#, with: #""member\u005fcard""#)
        let noteFromFallback = try await HoYoLABFixtures.client(StubServer { _ in .json(noteEscaped) }).today(for: role)
        #expect(noteStandard == noteFromFallback)

        let buildFixture = try Fixture.data("HoYoLAB/avatar-info-1261.json")
        let buildText = String(decoding: buildFixture, as: UTF8.self)
        let buildStandard = try await HoYoLABFixtures.client(StubServer { _ in .json(buildText) })
            .agentBuilds([AgentID(1261)], for: role)
        let buildEscaped = buildText.replacingOccurrences(of: #""avatar_list""#, with: #""avatar\u005flist""#)
        let buildFromFallback = try await HoYoLABFixtures.client(StubServer { _ in .json(buildEscaped) })
            .agentBuilds([AgentID(1261)], for: role)
        #expect(buildStandard == buildFromFallback)
        #expect(buildStandard.count == 1)
    }
}

/// Lets a stub handler, which runs outside the task, cancel the read that called it.
private final class RunningRead: Sendable {
    private let task = Mutex<Task<HoYoLABActivityRead, Never>?>(nil)

    func hold(_ read: Task<HoYoLABActivityRead, Never>) {
        task.withLock { $0 = read }
    }

    func cancel() {
        task.withLock { $0 }?.cancel()
    }
}
