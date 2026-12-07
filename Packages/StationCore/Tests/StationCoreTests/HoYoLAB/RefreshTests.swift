import Foundation
import Testing
@testable import StationCore

struct RefreshTests {
    static let readFixtures = [
        "/note": "note", "/index": "index", "/avatar/basic": "avatar-basic", "/buddy/info": "buddy-info",
        "/hadal_info_v2": "hadal-info-v2", "/hadal_mem_detail_v2": "hadal-mem-detail-v2",
    ]

    static func routed(_ request: RecordedRequest) -> StubReply {
        guard let name = readFixtures.first(where: { request.url.path().hasSuffix($0.key) })?.value else {
            return HoYoLABFixtures.retcode(-1)
        }
        return HoYoLABFixtures.json(request.query("schedule_type") == "2" ? name + "-previous" : name)
    }

    @Test func aFullRefreshReachesOnlyReadEndpoints() async throws {
        let server = StubServer(Self.routed)
        let refresh = await HoYoLABFixtures.client(server).refresh(HoYoLABFixtures.america, gate: .open)

        #expect(refresh.gate == .open)
        #expect(refresh.reads.count == 6)
        #expect(server.requests.map { HoYoLABFixtures.endpoint($0) + ($0.query("schedule_type").map { "?" + $0 } ?? "") } == [
            "sg-act-public-api.hoyolab.com/event/game_record_zzz/api/zzz/note",
            "sg-act-public-api.hoyolab.com/event/game_record_zzz/api/zzz/index",
            "sg-act-public-api.hoyolab.com/event/game_record_zzz/api/zzz/avatar/basic",
            "sg-act-public-api.hoyolab.com/event/game_record_zzz/api/zzz/buddy/info",
            "sg-act-public-api.hoyolab.com/event/game_record_zzz/api/zzz/hadal_info_v2?1",
            "sg-act-public-api.hoyolab.com/event/game_record_zzz/api/zzz/hadal_info_v2?2",
            "sg-act-public-api.hoyolab.com/event/game_record_zzz/api/zzz/hadal_mem_detail_v2?1",
            "sg-act-public-api.hoyolab.com/event/game_record_zzz/api/zzz/hadal_mem_detail_v2?2",
        ])
        let userTriggered = ["/event/luna/", "/sign", "webExchangeCdkey", "nap_ledger"]
        for request in server.requests {
            #expect(!userTriggered.contains { request.url.absoluteString.contains($0) }, "\(request.url)")
            #expect(request.method == "GET")
        }
        guard case .today(let today) = try #require(refresh.reads.first) else {
            Issue.record("first read is not Today")
            return
        }
        #expect(today.battery.current == 182)
        guard case .shiyu(let shiyu, true) = refresh.reads[4], case .assault(let assault, true) = refresh.reads[5] else {
            Issue.record("the last reads are not Shiyu Defense and Deadly Assault")
            return
        }
        #expect(shiyu.map(\.id) == [62031, 62030])
        #expect(assault.map(\.id) == [1023, 1022])
        #expect(assault.map(\.score) == [14_920, 13_550])
    }

    @Test func captchaPausesReadsSince853AndTheNextRefreshSendsNothing() async throws {
        let pausedAt = HoYoLABFixtures.time("2026-12-04T08:53:00-05:00")
        let server = StubServer { _ in HoYoLABFixtures.retcode(1034) }
        let first = await HoYoLABFixtures.client(server, now: pausedAt).refresh(HoYoLABFixtures.america, gate: .open)
        #expect(first.gate == .paused(.captchaRequired(retcode: 1034), since: pausedAt))
        #expect(first.reads.isEmpty)
        #expect(server.requests.count == 1)

        let second = await HoYoLABFixtures.client(server).refresh(HoYoLABFixtures.america, gate: first.gate)
        #expect(second.gate == first.gate)
        #expect(server.requests.count == 1)
    }

    @Test func sessionExpiredKeepsTheMorningReadAndEstimatesTheBattery() async throws {
        let morning = HoYoLABFixtures.time("2026-12-04T06:29:00-05:00")
        let good = StubServer(Self.routed)
        let early = await HoYoLABFixtures.client(good, now: morning).refresh(HoYoLABFixtures.america, gate: .open)
        let cached = try #require(early.today)

        let expired = StubServer { _ in HoYoLABFixtures.retcode(-100) }
        let later = await HoYoLABFixtures.client(expired).refresh(HoYoLABFixtures.america, gate: early.gate)
        #expect(later.gate == .paused(.sessionExpired(retcode: -100), since: HoYoLABFixtures.fixtureNow))
        #expect(cached.readAt == morning)
        let estimate = cached.battery.estimated(at: HoYoLABFixtures.fixtureNow)
        #expect(estimate.current == 214)
        #expect(estimate.fullAt == HoYoLABFixtures.time("2026-12-04T12:17:00-05:00"))
        #expect(estimate.provenance == .estimated(from: morning))
    }

    @Test func aRateLimitWaitsFifteenMinutesBeforeTheNextRead() async throws {
        let server = StubServer { _ in .json("{}", status: 429) }
        let limited = await HoYoLABFixtures.client(server).refresh(HoYoLABFixtures.america, gate: .open)
        #expect(limited.gate == .retryLater(.rateLimited, at: HoYoLABFixtures.fixtureNow.addingTimeInterval(900)))

        _ = await HoYoLABFixtures.client(server, now: HoYoLABFixtures.fixtureNow.addingTimeInterval(899))
            .refresh(HoYoLABFixtures.america, gate: limited.gate)
        #expect(server.requests.count == 1)
        _ = await HoYoLABFixtures.client(server, now: HoYoLABFixtures.fixtureNow.addingTimeInterval(900))
            .refresh(HoYoLABFixtures.america, gate: limited.gate)
        #expect(server.requests.count == 2)
    }

    @Test func offlineRetriesInFiveMinutes() async {
        let server = StubServer { _ in .failure(.notConnectedToInternet) }
        let refresh = await HoYoLABFixtures.client(server).refresh(HoYoLABFixtures.america, gate: .open)
        #expect(refresh.gate == .retryLater(.offline, at: HoYoLABFixtures.fixtureNow.addingTimeInterval(300)))
    }

    @Test func aPrivateChronicleKeepsWhatWasAlreadyRead() async throws {
        let server = StubServer { request in
            request.url.path().hasSuffix("/note") ? HoYoLABFixtures.json("note") : HoYoLABFixtures.retcode(10102)
        }
        let refresh = await HoYoLABFixtures.client(server).refresh(HoYoLABFixtures.america, gate: .open)
        #expect(refresh.gate == .paused(.chroniclePrivate(retcode: 10102), since: HoYoLABFixtures.fixtureNow))
        #expect(refresh.reads.count == 1)
        #expect(refresh.today?.battery.current == 182)
        #expect(server.requests.count == 2)
    }

    @Test func urlErrorCancelledLeavesGateUnchangedOnTodayAndSecondaryReads() async throws {
        let onTodayServer = StubServer { _ in .failure(.cancelled) }
        let expiredGate = HoYoLABReadGate.retryLater(.offline, at: HoYoLABFixtures.fixtureNow.addingTimeInterval(-60))
        let onToday = await HoYoLABFixtures.client(onTodayServer).refresh(HoYoLABFixtures.america, gate: expiredGate)
        #expect(onToday.gate == expiredGate)
        #expect(onToday.reads.isEmpty)

        let onSecondaryServer = StubServer { request in
            request.url.path().hasSuffix("/index") ? .failure(.cancelled) : Self.routed(request)
        }
        let onSecondary = await HoYoLABFixtures.client(onSecondaryServer).refresh(HoYoLABFixtures.america, gate: .open)
        #expect(onSecondary.gate == .open)
        #expect(onSecondary.today?.battery.current == 182)
        #expect(onSecondary.reads.count == 1)
        #expect(onSecondaryServer.requests.count == 2)
    }

    @Test func expiredGateOpensAfterTodaySucceedsEvenWhenSecondaryIsCancelled() async {
        let expiredGate = HoYoLABReadGate.retryLater(.offline, at: HoYoLABFixtures.fixtureNow.addingTimeInterval(-60))
        let server = StubServer { request in
            request.url.path().hasSuffix("/index") ? .failure(.cancelled) : Self.routed(request)
        }
        let refresh = await HoYoLABFixtures.client(server).refresh(HoYoLABFixtures.america, gate: expiredGate)
        #expect(refresh.gate == .open)
        #expect(refresh.today?.battery.current == 182)
        #expect(refresh.reads.count == 1)
        #expect(server.requests.count == 2)
    }

    @Test func taskCancellationLeavesGateUnchanged() async {
        let server = StubServer(Self.routed)
        let client = HoYoLABFixtures.client(server)
        let cancelledTask = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return await client.refresh(HoYoLABFixtures.america, gate: .open)
        }
        let refresh = await cancelledTask.value
        #expect(refresh.gate == .open)
        #expect(refresh.reads.isEmpty)
    }

    @Test func secondaryDecodeAndHTTPErrorsDoNotPoisonGateAfterTodaySucceeds() async throws {
        let server = StubServer { request in
            if request.url.path().hasSuffix("/buddy/info") { return HoYoLABFixtures.retcode(-1) }
            if request.url.path().hasSuffix("/hadal_info_v2"), request.query("schedule_type") == "2" {
                return .json("<html>broken</html>")
            }
            if request.url.path().hasSuffix("/hadal_mem_detail_v2"), request.query("schedule_type") == "2" {
                return .json("{}", status: 500)
            }
            return Self.routed(request)
        }
        let refresh = await HoYoLABFixtures.client(server).refresh(HoYoLABFixtures.america, gate: .open)
        #expect(refresh.gate == .open)
        #expect(refresh.today?.battery.current == 182)
        #expect(refresh.reads.count == 5)
        let shiyu = refresh.reads.compactMap { if case .shiyu(let cycles, false) = $0 { cycles } else { nil } }.first
        let assault = refresh.reads.compactMap { if case .assault(let cycles, false) = $0 { cycles } else { nil } }.first
        #expect(shiyu?.map(\.id) == [62031])
        #expect(assault?.map(\.id) == [1023])
    }

    @Test(arguments: [
        (StubReply.json("{}", status: 429), HoYoLABError.rateLimited),
        (HoYoLABFixtures.retcode(-100), .sessionExpired(retcode: -100)),
        (HoYoLABFixtures.retcode(1034), .captchaRequired(retcode: 1034)),
        (.failure(.notConnectedToInternet), .offline),
        (.json("{}", status: 503), .maintenance(endsAt: nil)),
    ])
    func globalErrorOnSecondaryEndpointStopsFurtherCallsAndUpdatesGate(
        reply: StubReply,
        expected: HoYoLABError
    ) async {
        let server = StubServer { request in
            request.url.path().hasSuffix("/index") ? reply : Self.routed(request)
        }
        let refresh = await HoYoLABFixtures.client(server).refresh(HoYoLABFixtures.america, gate: .open)
        #expect(refresh.gate == HoYoLABReadGate.open.on(.readFailed(expected, at: HoYoLABFixtures.fixtureNow)))
        #expect(refresh.today?.battery.current == 182)
        #expect(refresh.reads.count == 1)
        #expect(server.requests.count == 2)
    }
}
