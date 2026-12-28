import Foundation
import Synchronization
import Testing
@testable import StationCore

struct HTTPResilienceTests {
    private static let fixedNow = ISO8601DateFormatter().date(from: "2026-12-04T14:41:00Z")!

    @Test func overlappingFailuresCannotShortenRetryAfter() {
        let breaker = HostCircuitBreaker<EnkaError>()
        breaker.trip(host: "enka.network", failure: .rateLimited, baseCooldown: 60, retryAfter: 300, at: Self.fixedNow)
        breaker.trip(host: "enka.network", failure: .unavailable, baseCooldown: 60, at: Self.fixedNow + 1)
        #expect(breaker.activeState(for: "enka.network", at: Self.fixedNow + 299)?.failure == .rateLimited)
    }

    @Test func exponentialBackoffWithJitterIsBounded() {
        let policy = HTTPRetryPolicy(maxAttempts: 5, baseDelay: 0.5, maxDelay: 4.0, maxRetryAfter: 10.0, jitterFraction: 0.25)

        // Attempt 1: base 0.5, jitter +/-25% -> [0.375, 0.625]
        #expect(policy.retryDelay(forAttempt: 1, randomUnit: 0.0) == 0.375)
        #expect(policy.retryDelay(forAttempt: 1, randomUnit: 0.5) == 0.5)
        #expect(policy.retryDelay(forAttempt: 1, randomUnit: 1.0) == 0.625)

        // Attempt 2: base 1.0 -> [0.75, 1.25]
        #expect(policy.retryDelay(forAttempt: 2, randomUnit: 0.0) == 0.75)
        #expect(policy.retryDelay(forAttempt: 2, randomUnit: 0.5) == 1.0)
        #expect(policy.retryDelay(forAttempt: 2, randomUnit: 1.0) == 1.25)

        // Attempt 3: base 2.0 -> [1.5, 2.5]
        #expect(policy.retryDelay(forAttempt: 3, randomUnit: 0.5) == 2.0)

        // Attempt 10: capped strictly at maxDelay (4.0) even at maximum jitter
        #expect(policy.retryDelay(forAttempt: 10, randomUnit: 1.0) == 4.0)
        #expect(policy.retryDelay(forAttempt: 10, randomUnit: 0.0) == 3.0)
    }

    @Test func parsesNumericAndHTTPDateRetryAfterHeadersWithCap() {
        #expect(HTTPRetryAfter.parse("0", now: Self.fixedNow, maxDelay: 15) == 0)
        #expect(HTTPRetryAfter.parse(" 3 ", now: Self.fixedNow, maxDelay: 15) == 3)
        #expect(HTTPRetryAfter.parse("2.5", now: Self.fixedNow, maxDelay: 15) == 2.5)
        #expect(HTTPRetryAfter.parse("9999", now: Self.fixedNow, maxDelay: 15) == 15)
        #expect(HTTPRetryAfter.parse("-5", now: Self.fixedNow, maxDelay: 15) == nil)
        #expect(HTTPRetryAfter.parse("not-a-date", now: Self.fixedNow, maxDelay: 15) == nil)
        #expect(HTTPRetryAfter.parse("   ", now: Self.fixedNow, maxDelay: 15) == nil)

        // IMF-fixdate (RFC 9110): 7 seconds after fixedNow (2026-12-04T14:41:00Z)
        #expect(HTTPRetryAfter.parse("Fri, 04 Dec 2026 14:41:07 GMT", now: Self.fixedNow, maxDelay: 15) == 7)
        // IMF-fixdate far in the future is capped sensibly
        #expect(HTTPRetryAfter.parse("Fri, 04 Dec 2026 15:41:00 GMT", now: Self.fixedNow, maxDelay: 15) == 15)
        // Past HTTP-date clamps to 0
        #expect(HTTPRetryAfter.parse("Fri, 04 Dec 2026 14:40:00 GMT", now: Self.fixedNow, maxDelay: 15) == 0)
        // Obsolete RFC 850 and asctime formats
        #expect(HTTPRetryAfter.parse("Friday, 04-Dec-26 14:41:09 GMT", now: Self.fixedNow, maxDelay: 15) == 9)
        #expect(HTTPRetryAfter.parse("Fri Dec  4 14:41:04 2026", now: Self.fixedNow, maxDelay: 15) == 4)
    }

    @Test(arguments: [URLError.Code.timedOut, .networkConnectionLost, .cannotConnectToHost])
    func retriesTransientURLErrorsWithBackoffAndRecovers(code: URLError.Code) async throws {
        let attempts = Mutex(0)
        let sleeps = Mutex<[Duration]>([])
        let server = StubServer { _ in
            let current = attempts.withLock { count -> Int in
                count += 1
                return count
            }
            return current < 3 ? .failure(code) : .json(#"{"ok":true}"#)
        }
        let policy = HTTPRetryPolicy(maxAttempts: 3, baseDelay: 0.5, maxDelay: 4.0, maxRetryAfter: 10.0, jitterFraction: 0)
        let request = URLRequest(url: URL(string: "https://example.test/read")!)

        let (data, response) = try await server.session.httpData(
            for: request,
            retryPolicy: policy,
            now: { Self.fixedNow },
            sleep: { delay in sleeps.withLock { $0.append(delay) } },
            randomUnit: { 0.5 }
        )

        #expect(response.statusCode == 200)
        #expect(String(decoding: data, as: UTF8.self) == #"{"ok":true}"#)
        #expect(server.requests.count == 3)
        #expect(sleeps.withLock { $0 } == [.seconds(0.5), .seconds(1.0)])
    }

    @Test(arguments: [429, 502, 503, 504])
    func retriesRetryableHTTPStatusesAndHonorsRetryAfter(status: Int) async throws {
        let attempts = Mutex(0)
        let sleeps = Mutex<[Duration]>([])
        let server = StubServer { _ in
            let current = attempts.withLock { count -> Int in
                count += 1
                return count
            }
            switch current {
            case 1:
                return .json(status, Data("{}".utf8), headers: ["Retry-After": "3"])
            case 2:
                return .json(status, Data("{}".utf8), headers: ["Retry-After": "Fri, 04 Dec 2026 14:41:45 GMT"])
            default:
                return .json(#"{"recovered":true}"#)
            }
        }
        let policy = HTTPRetryPolicy(maxAttempts: 3, baseDelay: 0.25, maxDelay: 4.0, maxRetryAfter: 10.0, jitterFraction: 0)
        let request = URLRequest(url: URL(string: "https://example.test/read")!)

        let (_, response) = try await server.session.httpData(
            for: request,
            retryPolicy: policy,
            now: { Self.fixedNow },
            sleep: { delay in sleeps.withLock { $0.append(delay) } },
            randomUnit: { 0.5 }
        )

        #expect(response.statusCode == 200)
        #expect(server.requests.count == 3)
        // Attempt 1 uses numeric Retry-After (3s); attempt 2 caps 45s HTTP-date Retry-After at maxRetryAfter (10s).
        #expect(sleeps.withLock { $0 } == [.seconds(3), .seconds(10)])
    }

    @Test(arguments: [400, 401, 403, 404])
    func exitsImmediatelyOnNonRetryable4xx(status: Int) async throws {
        let sleeps = Mutex<[Duration]>([])
        let server = StubServer { _ in .json(status, Data("{}".utf8), headers: ["Retry-After": "1"]) }
        let request = URLRequest(url: URL(string: "https://example.test/read")!)

        let (_, response) = try await server.session.httpData(
            for: request,
            retryPolicy: .default,
            now: { Self.fixedNow },
            sleep: { delay in sleeps.withLock { $0.append(delay) } },
            randomUnit: { 0.5 }
        )

        #expect(response.statusCode == status)
        #expect(server.requests.count == 1)
        #expect(sleeps.withLock { $0 }.isEmpty)
    }

    @Test(arguments: [URLError.Code.notConnectedToInternet, .secureConnectionFailed, .cancelled])
    func exitsImmediatelyOnNonRetryableURLErrors(code: URLError.Code) async {
        let sleeps = Mutex<[Duration]>([])
        let server = StubServer { _ in .failure(code) }
        let request = URLRequest(url: URL(string: "https://example.test/read")!)

        await #expect(throws: URLError.self) {
            try await server.session.httpData(
                for: request,
                retryPolicy: .default,
                now: { Self.fixedNow },
                sleep: { delay in sleeps.withLock { $0.append(delay) } },
                randomUnit: { 0.5 }
            )
        }
        #expect(server.requests.count == 1)
        #expect(sleeps.withLock { $0 }.isEmpty)
    }

    @Test func exitsImmediatelyOnTaskCancellationDuringBackoff() async {
        let sleeps = Mutex(0)
        let server = StubServer { _ in .json(503, Data("{}".utf8), headers: ["Retry-After": "5"]) }
        let request = URLRequest(url: URL(string: "https://example.test/read")!)

        let task = Task<Void, any Error> {
            _ = try await server.session.httpData(
                for: request,
                retryPolicy: .default,
                now: { Self.fixedNow },
                sleep: { _ in
                    sleeps.withLock { $0 += 1 }
                    withUnsafeCurrentTask { $0?.cancel() }
                    try Task.checkCancellation()
                },
                randomUnit: { 0.5 }
            )
        }

        await #expect(throws: CancellationError.self) {
            try await task.value
        }
        #expect(server.requests.count == 1)
        #expect(sleeps.withLock { $0 } == 1)
    }

    @Test func neverRetriesNonIdempotentPOSTEvenOn503OrTimeout() async throws {
        let sleeps = Mutex<[Duration]>([])
        let server503 = StubServer { _ in .json(503, Data("{}".utf8), headers: ["Retry-After": "1"]) }
        var post = URLRequest(url: URL(string: "https://example.test/mutate")!)
        post.httpMethod = "POST"
        post.httpBody = Data(#"{"action":"claim"}"#.utf8)

        let (_, response) = try await server503.session.httpData(
            for: post,
            retryPolicy: .default,
            allowRetry: true,
            now: { Self.fixedNow },
            sleep: { delay in sleeps.withLock { $0.append(delay) } }
        )
        #expect(response.statusCode == 503)
        #expect(server503.requests.count == 1)
        #expect(sleeps.withLock { $0 }.isEmpty)

        let serverTimeout = StubServer { _ in .failure(.timedOut) }
        await #expect(throws: URLError.self) {
            try await serverTimeout.session.httpData(
                for: post,
                retryPolicy: .default,
                allowRetry: true,
                now: { Self.fixedNow },
                sleep: { delay in sleeps.withLock { $0.append(delay) } }
            )
        }
        #expect(serverTimeout.requests.count == 1)
        #expect(sleeps.withLock { $0 }.isEmpty)
    }

    @Test func hostCircuitBreakerEscalatesBoundedAndResetsOnSuccessOrClockSetback() {
        let breaker = HostCircuitBreaker<String>()
        let first = breaker.trip(host: "api.example.test", failure: "rateLimited", baseCooldown: 60, at: Self.fixedNow)
        #expect(first.until == Self.fixedNow.addingTimeInterval(60))
        #expect(first.consecutiveTrips == 1)
        #expect(breaker.activeState(for: "API.EXAMPLE.TEST", at: Self.fixedNow.addingTimeInterval(59))?.failure == "rateLimited")
        #expect(breaker.activeState(for: "other.example.test", at: Self.fixedNow) == nil)
        #expect(breaker.activeState(for: "api.example.test", at: Self.fixedNow.addingTimeInterval(60)) == nil)

        // Second consecutive trip escalates exponentially, still capped at maxCooldown.
        let second = breaker.trip(host: "api.example.test", failure: "rateLimited", baseCooldown: 60,
                                  maxCooldown: 180, at: Self.fixedNow.addingTimeInterval(61))
        #expect(second.consecutiveTrips == 2)
        #expect(second.until == Self.fixedNow.addingTimeInterval(61 + 120))

        let third = breaker.trip(host: "api.example.test", failure: "rateLimited", baseCooldown: 60,
                                 retryAfter: 9999, maxCooldown: 180, at: Self.fixedNow.addingTimeInterval(200))
        #expect(third.until == Self.fixedNow.addingTimeInterval(200 + 180))

        // Clock setback more than 24h clears the stale cooldown.
        #expect(breaker.activeState(for: "api.example.test", at: Self.fixedNow.addingTimeInterval(-90_000)) == nil)

        // Success clears the breaker and resets trip count.
        breaker.trip(host: "api.example.test", failure: "rateLimited", baseCooldown: 60, at: Self.fixedNow)
        breaker.recordSuccess(for: "api.example.test")
        #expect(breaker.activeState(for: "api.example.test", at: Self.fixedNow) == nil)
        let afterSuccess = breaker.trip(host: "api.example.test", failure: "rateLimited", baseCooldown: 60, at: Self.fixedNow)
        #expect(afterSuccess.consecutiveTrips == 1)
    }

    @Test func hostCircuitBreakerGuardsNonFiniteCooldownsAndNeverPoisonsHost() {
        let breaker = HostCircuitBreaker<String>()

        let nanBase = breaker.trip(host: "nan-base.test", failure: "rateLimited",
                                   baseCooldown: .nan, maxCooldown: 180, at: Self.fixedNow)
        #expect(nanBase.until.timeIntervalSinceReferenceDate.isFinite)
        #expect(nanBase.until == Self.fixedNow)
        #expect(breaker.activeState(for: "nan-base.test", at: Self.fixedNow) == nil)

        let nanRetryAfter = breaker.trip(host: "nan-retry.test", failure: "rateLimited",
                                         baseCooldown: 60, retryAfter: .nan, maxCooldown: 180, at: Self.fixedNow)
        #expect(nanRetryAfter.until == Self.fixedNow.addingTimeInterval(60))
        #expect(breaker.activeState(for: "nan-retry.test", at: Self.fixedNow.addingTimeInterval(61)) == nil)

        let infRetryAfter = breaker.trip(host: "inf-retry.test", failure: "rateLimited",
                                         baseCooldown: 45, retryAfter: .infinity, maxCooldown: 180, at: Self.fixedNow)
        #expect(infRetryAfter.until == Self.fixedNow.addingTimeInterval(45))

        let nanMax = breaker.trip(host: "nan-max.test", failure: "rateLimited",
                                  baseCooldown: 60, maxCooldown: .nan, at: Self.fixedNow)
        #expect(nanMax.until == Self.fixedNow.addingTimeInterval(60))

        let infMax = breaker.trip(host: "inf-max.test", failure: "rateLimited",
                                  baseCooldown: 60, retryAfter: 5_000, maxCooldown: .infinity, at: Self.fixedNow)
        #expect(infMax.until == Self.fixedNow.addingTimeInterval(HostCircuitBreaker<String>.defaultMaxCooldown))

        let negInfMax = breaker.trip(host: "neginf-max.test", failure: "rateLimited",
                                     baseCooldown: 60, maxCooldown: -.infinity, at: Self.fixedNow)
        #expect(negInfMax.until == Self.fixedNow)

        let overflowBase = breaker.trip(host: "overflow.test", failure: "rateLimited",
                                        baseCooldown: .greatestFiniteMagnitude, maxCooldown: 120, at: Self.fixedNow)
        #expect(overflowBase.until == Self.fixedNow.addingTimeInterval(120))
        let escalatedOverflow = breaker.trip(host: "overflow.test", failure: "rateLimited",
                                             baseCooldown: .greatestFiniteMagnitude, maxCooldown: 120,
                                             at: Self.fixedNow.addingTimeInterval(10))
        #expect(escalatedOverflow.until == Self.fixedNow.addingTimeInterval(130))
    }

    @Test func sessionCircuitRegistryReturnsConsistentBreakerUnderConcurrentAccess() async {
        let registry = SessionCircuitRegistry<String>()
        let sessionA = URLSession(configuration: .ephemeral)
        let sessionB = URLSession(configuration: .ephemeral)
        defer {
            sessionA.invalidateAndCancel()
            sessionB.invalidateAndCancel()
        }

        let results = await withTaskGroup(of: (Int, ObjectIdentifier).self) { group in
            for idx in 0..<24 {
                let session = idx.isMultiple(of: 2) ? sessionA : sessionB
                group.addTask {
                    let breaker = registry.breaker(for: session)
                    return (idx % 2, ObjectIdentifier(breaker))
                }
            }
            var grouped: [Int: Set<ObjectIdentifier>] = [:]
            for await (bucket, id) in group {
                grouped[bucket, default: []].insert(id)
            }
            return grouped
        }

        #expect(results[0]?.count == 1)
        #expect(results[1]?.count == 1)
        #expect(results[0] != results[1])
        #expect(registry.breaker(for: sessionA) === registry.breaker(for: sessionA))
        #expect(registry.breaker(for: sessionA) !== registry.breaker(for: sessionB))
    }
}
