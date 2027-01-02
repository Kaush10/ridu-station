import Foundation
import Testing
@testable import StationCore

struct ActivityBackfillTests {
    private let role = HoYoLABFixtures.america

    @Test func readsBothHistoriesAndClassifiesServerGameDays() async throws {
        let server = StubServer { request in
            switch (request.url.lastPathComponent, request.query("month"), request.query("current_page")) {
            case ("month_info", _, _):
                .json(#"{"retcode":0,"data":{"optional_month":["202612","202611","202612","invalid"]}}"#)
            case ("month_detail", "202612", "1"):
                .json(#"""
                {"retcode":0,"data":{"data_month":"202612","current_page":1,"total":7,"list":[
                    {"id":"1","time":"2026-12-03T08:58:00Z","num":30,"action":"daily_activity_rewards"},
                    {"id":"2","time":"2026-12-03 16:59:59","num":"30","action":"daily_activity_rewards"},
                    {"id":"3","time":"2026-12-03T09:00:00Z","num":59,"action":"daily_activity_rewards"},
                    {"time":"2026-12-03T16:00:00Z","num":60,"action":"unknown_rewards"},
                    {"time":"2026-12-01T18:00:00Z","num":10,"action_name":"New income source"},
                    {"time":"no date","num":100}
                ]}}
                """#)
            case ("month_detail", "202612", "2"):
                .json(#"{"retcode":0,"data":{"data_month":"202612","current_page":2,"total":7,"list":[{"num":100}]}}"#)
            case ("month_detail", "202611", "1"):
                .json(#"{"retcode":0,"data":null}"#)
            case ("award", _, "1"):
                .json(#"""
                {"retcode":0,"data":{"total":3,"list":[
                    {"created_at":"2026-12-03T08:00:00Z"},{"created_at":"2026-11-30T14:00:00Z"}
                ]}}
                """#)
            case ("award", _, "2"):
                .json(#"{"retcode":0,"data":{"total":3,"list":[{"created_at":"2026-10-27T12:00:00Z"}]}}"#)
            default:
                .json("{}", status: 404)
            }
        }
        let backfill = try #require(await HoYoLABFixtures.client(server).activityBackfill(for: role))
        var matrix = PlayActivityMatrix()
        matrix.mergeBackfill(backfill, for: role.uid)
        let cells = matrix.cells(of: role.uid, from: day("2026-11-29"), through: day("2026-12-04"))
        #expect(cells.map(\.state) == [.unobserved, .active, .active, .dailiesComplete, .active, .unobserved])
        #expect(cells.allSatisfy { $0.peakEngagement == nil })
        #expect(matrix.state(of: role.uid, on: day("2026-10-27")) == .unobserved)
        #expect(matrix.firstObservedDay(of: role.uid) == day("2026-11-30"))
        let summary = matrix.summary(of: role.uid, from: day("2026-11-29"), through: day("2026-12-04"))
        #expect(summary.activeDays == 4)
        #expect(summary.currentStreak == 4)
        #expect(!matrix.needsBackfill(for: role.uid))

        let requests = server.requests
        #expect(requests.allSatisfy { $0.method == "GET" && $0.body.isEmpty && $0.header("DS") != nil })
        let details = requests.filter { $0.url.lastPathComponent == "month_detail" }
        #expect(details.count == 3)
        #expect(details.allSatisfy { $0.query("uid") == role.uid.rawValue && $0.query("region") == "prod_gf_us" })
        #expect(details.allSatisfy { $0.query("type") == "PolychromesData" && $0.query("page_size") == "20" })
        let awards = requests.filter { $0.url.lastPathComponent == "award" }
        #expect(awards.map { $0.query("current_page") } == ["1", "2"])
        #expect(awards.allSatisfy { $0.header("x-rpc-signgame") == "zzz" })
    }

    @Test func backfillAndBackupsKeepLivePeaksAndOneCompletionPerUID() async throws {
        let server = StubServer { request in
            switch request.url.lastPathComponent {
            case "month_info":
                .json(#"{"retcode":0,"data":{"data_month":"202612"}}"#)
            case "month_detail":
                .json(#"""
                {"retcode":0,"data":{"data_month":"202612","list":[
                    {"time":"2026-12-03T16:00:00Z","num":60,"action":"daily_activity_rewards"},
                    {"time":"2026-12-04T13:00:00Z","num":60,"action":"daily_activity_rewards"}
                ]}}
                """#)
            default:
                .json("{}", status: 404)
            }
        }
        let backfill = try #require(await HoYoLABFixtures.client(server).activityBackfill(for: role, includeCheckInHistory: false))
        var archive = PublicArchive()
        archive.profiles.upsert(role, linkedAccount: nil)
        try archive.recordToday(StoreFixtures.today(engagement: 0))
        var historical = PublicArchive()
        historical.activity.mergeBackfill(backfill, for: role.uid)
        let merged = historical.merging(archive)
        archive.activity.mergeBackfill(backfill, for: role.uid)
        let once = archive
        archive.activity.mergeBackfill(backfill, for: role.uid)
        #expect(archive == once)
        #expect(archive.today[role.uid] == merged.today[role.uid])
        for matrix in [archive.activity, merged.activity] {
            #expect(matrix.state(of: role.uid, on: day("2026-12-03")) == .dailiesComplete)
            #expect(matrix.state(of: role.uid, on: day("2026-12-04")) == .noEngagement)
            #expect(matrix.state(of: StoreFixtures.otherUID, on: day("2026-12-03")) == .unobserved)
            #expect(matrix.needsBackfill(for: StoreFixtures.otherUID))
        }

        let restored = try JSONDecoder().decode(PublicArchive.self, from: JSONEncoder().encode(archive))
        #expect(restored == archive)
        #expect(!restored.activity.needsBackfill(for: role.uid))
        let legacy = try JSONDecoder().decode(PlayActivityMatrix.self, from: Data(#"{"peaks":{}}"#.utf8))
        #expect(legacy.needsBackfill(for: role.uid))
        #expect(server.requests.allSatisfy { $0.url.lastPathComponent != "award" })
    }

    @Test func respectsAsiaResetAndBoundsAPageThatRepeatsLedgerIDs() async throws {
        let asia = GameRole(uid: GameUID(rawValue: "1300000042")!, region: .asia, nickname: "Asia", level: 60)
        let server = StubServer { request in
            if request.url.lastPathComponent == "month_info" {
                return .json(#"{"retcode":0,"data":{"optional_month":["202612"]}}"#)
            }
            return .json(#"""
            {"retcode":0,"data":{"data_month":"202612","total":10000,"list":[
                {"id":"1","time":"2026-12-03T19:59:59Z","num":30,"action":"daily_activity_rewards"},
                {"id":"2","time":"2026-12-03T20:00:00Z","num":30,"action":"daily_activity_rewards"}
            ]}}
            """#)
        }
        let result = try #require(await HoYoLABFixtures.client(server).activityBackfill(for: asia, includeCheckInHistory: false))
        var activities = PlayActivityMatrix()
        activities.mergeBackfill(result, for: asia.uid)
        #expect(activities.state(of: asia.uid, on: day("2026-12-03")) == .active)
        #expect(activities.state(of: asia.uid, on: day("2026-12-04")) == .active)
        #expect(activities.needsBackfill(for: asia.uid))
        #expect(server.requests.filter { $0.url.lastPathComponent == "month_detail" }.count == 30)
    }

    @Test(arguments: [true, false])
    func checkInHistoryCompletesOnlyWhenTheLastAllowedPageIsExhausted(_ hasMore: Bool) async throws {
        let server = StubServer { request in
            switch request.url.lastPathComponent {
            case "month_info":
                return .json(#"{"retcode":0,"data":{"data_month":"202612"}}"#)
            case "month_detail":
                return .json(#"{"retcode":0,"data":null}"#)
            default:
                let more = request.query("current_page") != "12" || hasMore
                return .json("""
                {"retcode":0,"data":{"has_more":\(more),"list":[{"created_at":"2026-12-02T14:00:00Z"}]}}
                """)
            }
        }
        let result = try #require(await HoYoLABFixtures.client(server).activityBackfill(for: role))
        var activities = PlayActivityMatrix()
        activities.mergeBackfill(result, for: role.uid)
        #expect(activities.state(of: role.uid, on: day("2026-12-02")) == .active)
        #expect(activities.needsBackfill(for: role.uid) == hasMore)
        #expect(server.requests.filter { $0.url.lastPathComponent == "award" }.count == 12)
    }

    @Test func aVersionOneCompletionRemainsVisibleAndCanBeRetried() throws {
        var archive = StoreFixtures.archiveWithProfile()
        archive.activity.mergeBackfill(PlayActivityBackfill(days: [day("2026-12-02"): .full], completedVersion: 1),
                                       for: role.uid)
        let restored = try JSONDecoder().decode(PublicArchive.self, from: JSONEncoder().encode(archive))
        #expect(restored.activity.state(of: role.uid, on: day("2026-12-02")) == .dailiesComplete)
        #expect(restored.activity.needsBackfill(for: role.uid))
    }

    @Test func importsOnlyPositivePolychromeIncome() async throws {
        let server = StubServer { request in
            if request.url.lastPathComponent == "month_info" { return HoYoLABFixtures.json("ledger-month-info") }
            if request.query("type") != "PolychromesData" { return HoYoLABFixtures.retcode(-1) }
            let month = request.query("month") ?? ""
            return .json(#"""
            {"retcode":0,"data":{"data_month":"\#(month)","data_type":"PolychromesData","list":[
                {"id":"1","time":"2026-11-29T18:00:00Z","num":20,"action":"shiyu_rewards"},
                {"id":"2","time":"2026-11-28T18:00:00Z","num":0,"action":"shiyu_rewards"}
            ]}}
            """#)
        }
        let result = try #require(await HoYoLABFixtures.client(server).activityBackfill(for: role, includeCheckInHistory: false))
        var activities = PlayActivityMatrix()
        activities.mergeBackfill(result, for: role.uid)
        #expect(activities.state(of: role.uid, on: day("2026-11-29")) == .active)
        #expect(activities.state(of: role.uid, on: day("2026-11-28")) == .unobserved)
        #expect(!activities.needsBackfill(for: role.uid))
        #expect(server.requests.filter { $0.query("type") == "PolychromesData" }.count == 3)
    }

    @Test(arguments: [StubReply.json("{}", status: 500), .json(#"{"retcode":0,"data":{"list":{}}}"#),
                      .json(#"{"retcode":0}"#), .json(#"{"retcode":0,"data":{}}"#),
                      .json(#"{"retcode":0,"data":{"list":null}}"#)])
    func aFailedLedgerDetailStillAllowsCheckInHistoryAndRemainsRetryable(_ reply: StubReply) async throws {
        let server = StubServer { request in
            switch request.url.lastPathComponent {
            case "month_info":
                .json(#"{"retcode":0,"data":{"optional_month":["202612"]}}"#)
            case "month_detail":
                reply
            default:
                .json(#"{"retcode":0,"data":{"list":[{"created_at":"2026-12-02 17:00:00"}]}}"#)
            }
        }
        let result = try #require(await HoYoLABFixtures.client(server).activityBackfill(for: role))
        var activities = PlayActivityMatrix()
        activities.mergeBackfill(result, for: role.uid)
        #expect(activities.state(of: role.uid, on: day("2026-12-02")) == .active)
        #expect(activities.needsBackfill(for: role.uid))
    }

    @Test(arguments: [HoYoLABFixtures.retcode(-1), .json("{}", status: 502),
                      .json(#"{"retcode":0,"data":{}}"#)])
    func failedMonthDiscoveryImportsAwardsAndLeavesTheLedgerRetryable(_ failure: StubReply) async throws {
        let server = StubServer { request in
            switch request.url.lastPathComponent {
            case "month_info": failure
            case "award": .json(#"{"retcode":0,"data":{"list":[{"created_at":"2026-12-02 17:00:00"}]}}"#)
            default: .json("{}", status: 404)
            }
        }
        let backfill = await HoYoLABFixtures.client(server).activityBackfill(for: role)
        #expect(server.requests.map { $0.url.lastPathComponent } == ["month_info", "award"])
        let result = try #require(backfill)
        #expect(result.days == [day("2026-12-02"): .partial])
        #expect(result.completedVersion == nil)
    }

    @Test func failedSecondAwardPagePreservesAlreadyClaimedDays() async throws {
        let server = StubServer { request in
            switch (request.url.lastPathComponent, request.query("current_page")) {
            case ("month_info", _): .json(#"{"retcode":0,"data":{"data_month":"202612"}}"#)
            case ("month_detail", _): .json(#"{"retcode":0,"data":{"data_month":"202612","list":[]}}"#)
            case ("award", "1"):
                .json(#"{"retcode":0,"data":{"total":2,"list":[{"created_at":"2026-12-02 17:00:00"}]}}"#)
            case ("award", "2"): .json("{}", status: 502)
            default: .json("{}", status: 404)
            }
        }
        let result = try #require(await HoYoLABFixtures.client(server).activityBackfill(for: role))
        #expect(result.days == [day("2026-12-02"): .partial])
        #expect(result.completedVersion == nil)
    }

    @Test func ledgerUnixSecondsStraddleTheAmericaReset() async throws {
        let server = StubServer { request in
            if request.url.lastPathComponent == "month_info" { return HoYoLABFixtures.json("ledger-month-info") }
            let month = request.query("month") ?? ""
            if month != "202612" { return .json(#"{"retcode":0,"data":{"data_month":"\#(month)","list":[]}}"#) }
            return .json(#"""
            {"retcode":0,"data":{"data_month":"202612","current_page":1,"total":2,"data_type":"PolychromesData","list":[
                {"id":"1","time":"1796288399","num":60,"action":"daily_activity_rewards"},
                {"id":"2","time":"1796288400","num":60,"action":"event_rewards"}
            ]}}
            """#)
        }
        let result = try #require(await HoYoLABFixtures.client(server).activityBackfill(for: role, includeCheckInHistory: false))
        #expect(result.days == [day("2026-12-02"): .full, day("2026-12-03"): .partial])
        #expect(result.completedVersion == 4)
    }

    @Test func versionThreeArchiveRetriesUntilVersionFourCompletes() async throws {
        var archive = StoreFixtures.archiveWithProfile()
        let oldDay = day("2026-11-28")
        archive.activity.mergeBackfill(.init(days: [oldDay: .full], completedVersion: 3), for: role.uid)
        var restored = try JSONDecoder().decode(PublicArchive.self, from: JSONEncoder().encode(archive))
        #expect(restored.activity.needsBackfill(for: role.uid))

        let server = StubServer { request in
            switch request.url.lastPathComponent {
            case "month_info": .json(#"{"retcode":0,"data":{"data_month":"202612"}}"#)
            case "month_detail": .json(#"{"retcode":0,"data":{"data_month":"202612","list":[]}}"#)
            default: .json(#"{"retcode":0,"data":{"list":[{"created_at":"2026-12-02 17:00:00"}]}}"#)
            }
        }
        let result = try #require(await HoYoLABFixtures.client(server).activityBackfill(for: role))
        restored.activity.mergeBackfill(result, for: role.uid)
        let once = restored
        restored.activity.mergeBackfill(result, for: role.uid)
        #expect(restored == once)
        #expect(restored.activity.state(of: role.uid, on: oldDay) == .dailiesComplete)
        #expect(restored.activity.state(of: role.uid, on: day("2026-12-02")) == .active)
        #expect(!restored.activity.needsBackfill(for: role.uid))
    }

    @Test(arguments: [HoYoLABFixtures.retcode(-100), .json("{}", status: 429)])
    func globalMonthFailureStopsBeforeAwards(_ failure: StubReply) async {
        let server = StubServer { _ in failure }
        #expect(await HoYoLABFixtures.client(server).activityBackfill(for: role) == nil)
        #expect(server.requests.map { $0.url.lastPathComponent } == ["month_info"])
    }

    @Test func awardRateLimitPreservesLedgerDaysAndReportsGlobalFailure() async throws {
        let server = StubServer { request in
            switch request.url.lastPathComponent {
            case "month_info":
                .json(#"{"retcode":0,"data":{"optional_month":["202611"]}}"#)
            case "month_detail":
                .json(#"{"retcode":0,"data":{"data_month":"202611","list":[{"time":"2026-11-22T16:00:00Z","num":60,"action":"daily_activity_rewards"}]}}"#)
            case "award":
                .json("{}", status: 429)
            default:
                .json("{}", status: 404)
            }
        }
        let read = await HoYoLABFixtures.client(server).readActivityHistory(for: role, includeCheckInHistory: true)
        #expect(read.globalFailure == .rateLimited)
        let backfill = try #require(read.backfill)
        #expect(backfill.days == [day("2026-11-22"): .full])
        #expect(backfill.completedVersion == nil)
    }

    @Test func cancellationStopsBackfillBeforeReadingAwards() async {
        let server = StubServer { _ in .failure(.cancelled) }
        #expect(await HoYoLABFixtures.client(server).activityBackfill(for: role) == nil)
        #expect(server.requests.map { $0.url.lastPathComponent } == ["month_info"])
    }

    private func day(_ value: String) -> GameDay { GameDay(value)! }
}
