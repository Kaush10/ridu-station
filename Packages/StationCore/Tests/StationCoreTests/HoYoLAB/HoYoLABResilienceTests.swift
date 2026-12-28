import Foundation
import Synchronization
import Testing
@testable import StationCore

struct HoYoLABResilienceTests {
    private static let start = HoYoLABFixtures.fixtureNow

    @Test func aLateReadCannotReopenARateLimitedHost() async throws {
        let breaker = HostCircuitBreaker<HoYoLABError>()
        let server = StubServer { request in
            breaker.trip(host: request.url.host()!, failure: .rateLimited, baseCooldown: 60, at: Self.start)
            return HoYoLABFixtures.json("note")
        }
        let client = HoYoLABPublicClient(session: server.session, jar: HoYoLABFixtures.jar, now: { Self.start },
                                         circuitBreaker: breaker)
        _ = try await client.today(for: HoYoLABFixtures.america)
        await #expect(throws: HoYoLABError.rateLimited) { try await client.today(for: HoYoLABFixtures.america) }
        #expect(server.requests.count == 1)
    }

    @Test func safeReadsRetryTransient503AndTimeoutAndHonorRetryAfter() async throws {
        let attempts = Mutex(0)
        let sleeps = Mutex<[Duration]>([])
        let server = StubServer { _ in
            let current = attempts.withLock { count -> Int in
                count += 1
                return count
            }
            switch current {
            case 1: return .json(503, Data("{}".utf8), headers: ["Retry-After": "4"])
            case 2: return .failure(.timedOut)
            default: return HoYoLABFixtures.json("note")
            }
        }
        let policy = HTTPRetryPolicy(maxAttempts: 3, baseDelay: 0.5, maxDelay: 4.0, maxRetryAfter: 10.0, jitterFraction: 0)
        let client = HoYoLABPublicClient(
            session: server.session,
            jar: HoYoLABFixtures.jar,
            now: { Self.start },
            dynamicSecret: HoYoLABDynamicSecret(now: { Self.start }, nonce: { 0x0A1B2C }),
            buildRequestPause: .zero,
            retryPolicy: policy,
            sleep: { delay in sleeps.withLock { $0.append(delay) } },
            randomUnit: { 0.5 }
        )

        let today = try await client.today(for: HoYoLABFixtures.america)
        #expect(today.battery.current == 182)
        #expect(server.requests.count == 3)
        #expect(sleeps.withLock { $0 } == [.seconds(4), .seconds(1.0)])
    }

    @Test(arguments: [400, 401, 403, 404])
    func nonRetryable4xxExitsImmediatelyWithoutRetry(status: Int) async {
        let sleeps = Mutex<[Duration]>([])
        let server = StubServer { _ in .json(status, Data("{}".utf8), headers: ["Retry-After": "1"]) }
        let client = HoYoLABPublicClient(
            session: server.session,
            jar: HoYoLABFixtures.jar,
            now: { Self.start },
            buildRequestPause: .zero,
            retryPolicy: .default,
            sleep: { delay in sleeps.withLock { $0.append(delay) } },
            randomUnit: { 0.5 }
        )

        await #expect(throws: HoYoLABError.httpError(status)) {
            try await client.today(for: HoYoLABFixtures.america)
        }
        #expect(server.requests.count == 1)
        #expect(sleeps.withLock { $0 }.isEmpty)
    }

    @Test(arguments: [
        StubReply.json(503, Data("{}".utf8), headers: ["Retry-After": "1"]),
        .json(429, Data("{}".utf8), headers: ["Retry-After": "1"]),
        .failure(.timedOut),
        .failure(.networkConnectionLost),
    ])
    func dailyCheckInSignPOSTIsNeverRetried(reply: StubReply) async {
        let sleeps = Mutex<[Duration]>([])
        let server = StubServer { _ in reply }
        let client = HoYoLABPublicClient(
            session: server.session,
            jar: HoYoLABFixtures.jar,
            now: { Self.start },
            buildRequestPause: .zero,
            retryPolicy: .default,
            sleep: { delay in sleeps.withLock { $0.append(delay) } },
            randomUnit: { 0.5 }
        )

        await #expect(throws: HoYoLABError.self) {
            try await client.signCheckIn()
        }
        #expect(server.requests.count == 1)
        #expect(server.requests.first?.method == "POST")
        #expect(sleeps.withLock { $0 }.isEmpty)
    }

    @Test(arguments: [
        StubReply.json(503, Data("{}".utf8), headers: ["Retry-After": "1"]),
        .json(429, Data("{}".utf8), headers: ["Retry-After": "1"]),
        .failure(.timedOut),
    ])
    func codeRedemptionMutationIsNeverRetriedEvenThoughItUsesGET(reply: StubReply) async throws {
        let sleeps = Mutex<[Duration]>([])
        let server = StubServer { _ in reply }
        let code = try #require(CodeRedemption.Code(rawValue: "ZZZNORETRY"))
        let client = HoYoLABPublicClient(
            session: server.session,
            jar: HoYoLABFixtures.jar,
            now: { Self.start },
            buildRequestPause: .zero,
            retryPolicy: .default,
            sleep: { delay in sleeps.withLock { $0.append(delay) } },
            randomUnit: { 0.5 }
        )

        _ = await client.redeem(code, for: HoYoLABFixtures.america)
        #expect(server.requests.count == 1)
        #expect(server.requests.first?.method == "GET")
        #expect(sleeps.withLock { $0 }.isEmpty)
    }

    @Test func captcha1034ActivatesPerHostCircuitBreakerAcrossFreshClientsAndRecoversAfterCooldown() async throws {
        let clock = Mutex(Self.start)
        let shouldFail = Mutex(true)
        let server = StubServer { request in
            if request.url.host() == "api-account-os.hoyolab.com" {
                return HoYoLABFixtures.json("game-roles")
            }
            return shouldFail.withLock { $0 } ? HoYoLABFixtures.retcode(1034) : HoYoLABFixtures.json("note")
        }

        let breaker = HostCircuitBreaker<HoYoLABError>()

        func makeClient() -> HoYoLABPublicClient {
            HoYoLABPublicClient(
                session: server.session,
                jar: HoYoLABFixtures.jar,
                now: { clock.withLock { $0 } },
                buildRequestPause: .zero,
                retryPolicy: .none,
                circuitBreaker: breaker
            )
        }

        // First call trips the circuit breaker for sg-act-public-api.hoyolab.com.
        await #expect(throws: HoYoLABError.captchaRequired(retcode: 1034)) {
            try await makeClient().today(for: HoYoLABFixtures.america)
        }
        #expect(server.requests.count == 1)

        // A brand-new client sharing the same circuit breaker is short-circuited without hitting the network.
        clock.withLock { $0 = $0.addingTimeInterval(60) }
        await #expect(throws: HoYoLABError.captchaRequired(retcode: 1034)) {
            try await makeClient().today(for: HoYoLABFixtures.america)
        }
        #expect(server.requests.count == 1)

        // A different host (api-account-os.hoyolab.com) is NOT blocked by sg-act-public-api's breaker.
        let roles = try await makeClient().gameRoles()
        #expect(!roles.isEmpty)
        #expect(server.requests.count == 2)

        // Once cooldown expires (120s), the next call goes through and closes the circuit on success.
        shouldFail.withLock { $0 = false }
        clock.withLock { $0 = Self.start.addingTimeInterval(120) }
        let today = try await makeClient().today(for: HoYoLABFixtures.america)
        #expect(today.battery.current == 182)
        #expect(server.requests.count == 3)
    }

    @Test func expiredSession10001BlocksSameJarButAllowsReauthenticatedJarImmediately() async throws {
        let server = StubServer { request in
            if request.header("Cookie")?.contains("fresh-token") == true {
                return HoYoLABFixtures.json("note")
            }
            return HoYoLABFixtures.retcode(10001)
        }
        let breaker = HostCircuitBreaker<HoYoLABError>()
        let staleClient = HoYoLABPublicClient(session: server.session, jar: HoYoLABFixtures.jar, now: { Self.start },
                                              buildRequestPause: .zero, retryPolicy: .none, circuitBreaker: breaker)

        await #expect(throws: HoYoLABError.sessionExpired(retcode: 10001)) {
            try await staleClient.today(for: HoYoLABFixtures.america)
        }
        // Second call with the same expired jar is short-circuited (no retry storm).
        await #expect(throws: HoYoLABError.sessionExpired(retcode: 10001)) {
            try await staleClient.today(for: HoYoLABFixtures.america)
        }
        #expect(server.requests.count == 1)

        // Re-signing in with a new cookie jar bypasses the stale session cooldown immediately.
        let freshJar = try #require(HoYoLABCookieJar(cookieHeader: "ltoken_v2=fresh-token; ltuid_v2=200000042"))
        let freshClient = HoYoLABPublicClient(session: server.session, jar: freshJar, now: { Self.start },
                                              buildRequestPause: .zero, retryPolicy: .none, circuitBreaker: breaker)
        let today = try await freshClient.today(for: HoYoLABFixtures.america)
        #expect(today.battery.current == 182)
        #expect(server.requests.count == 2)
    }

    @Test(arguments: [
        (HoYoLABFixtures.retcode(10102), HoYoLABError.chroniclePrivate(retcode: 10102)),
        (HoYoLABFixtures.retcode(10041), .rateLimited),
        (.json(429, Data("{}".utf8), headers: ["Retry-After": "90"]), .rateLimited),
        (.json(503, Data("{}".utf8), headers: ["Retry-After": "180"]),
         .maintenance(endsAt: HoYoLABFixtures.fixtureNow.addingTimeInterval(180))),
    ])
    func errorClassificationsActivateBoundedPerHostCooldown(reply: StubReply, expected: HoYoLABError) async {
        let server = StubServer { _ in reply }
        let breaker = HostCircuitBreaker<HoYoLABError>()
        let client = HoYoLABPublicClient(
            session: server.session,
            jar: HoYoLABFixtures.jar,
            now: { Self.start },
            buildRequestPause: .zero,
            retryPolicy: .none,
            circuitBreaker: breaker
        )

        await #expect(throws: expected) {
            try await client.today(for: HoYoLABFixtures.america)
        }
        #expect(server.requests.count == 1)

        // Immediate follow-up hits the circuit breaker instead of hammering HoYoLAB.
        await #expect(throws: expected) {
            try await client.today(for: HoYoLABFixtures.america)
        }
        #expect(server.requests.count == 1)
    }

    @Test func taskCancellationDuringBackoffThrowsCancelledImmediately() async {
        let server = StubServer { _ in .json(503, Data("{}".utf8), headers: ["Retry-After": "5"]) }
        let client = HoYoLABPublicClient(
            session: server.session,
            jar: HoYoLABFixtures.jar,
            now: { Self.start },
            buildRequestPause: .zero,
            retryPolicy: .default,
            sleep: { _ in
                withUnsafeCurrentTask { $0?.cancel() }
                try Task.checkCancellation()
            },
            randomUnit: { 0.5 }
        )

        let task = Task<Void, any Error> {
            _ = try await client.today(for: HoYoLABFixtures.america)
        }
        await #expect(throws: HoYoLABError.cancelled) {
            try await task.value
        }
        #expect(server.requests.count == 1)
    }

    @Test func http429NeverRetriesOnDefaultHoYoLABClientAndOpensCircuitBreaker() async {
        let sleeps = Mutex<[Duration]>([])
        let breaker = HostCircuitBreaker<HoYoLABError>()
        let server = StubServer { _ in .json(429, Data("{}".utf8), headers: ["Retry-After": "1"]) }
        let client = HoYoLABPublicClient(
            session: server.session,
            jar: HoYoLABFixtures.jar,
            now: { Self.start },
            buildRequestPause: .zero,
            circuitBreaker: breaker,
            sleep: { delay in sleeps.withLock { $0.append(delay) } },
            randomUnit: { 0.5 }
        )

        await #expect(throws: HoYoLABError.rateLimited) {
            try await client.today(for: HoYoLABFixtures.america)
        }
        #expect(server.requests.count == 1)
        #expect(sleeps.withLock { $0 }.isEmpty)
        #expect(breaker.activeState(for: "sg-act-public-api.hoyolab.com", at: Self.start)?.failure == .rateLimited)

        // Follow-up read is short-circuited immediately with zero extra network calls.
        await #expect(throws: HoYoLABError.rateLimited) {
            try await client.today(for: HoYoLABFixtures.america)
        }
        #expect(server.requests.count == 1)
    }
}
