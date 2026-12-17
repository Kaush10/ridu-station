import Foundation

public actor EnkaZZZClient {
    static let userAgent = "StationPublic/1.0"
    private static let endpoint = URL(string: "https://enka.network/api/zzz/uid/")!
    private static let host = "enka.network"
    static let defaultCircuitRegistry = SessionCircuitRegistry<EnkaError>()

    private let session: URLSession
    private let calculator: StatCalculator
    private let now: @Sendable () -> Date
    private let retryPolicy: HTTPRetryPolicy
    private let circuitBreaker: HostCircuitBreaker<EnkaError>
    private let sleep: @Sendable (Duration) async throws -> Void
    private let randomUnit: @Sendable () -> Double
    private var cache: [GameUID: EnkaShowcase] = [:]

    public init(session: URLSession, tables: EnkaTables, now: @escaping @Sendable () -> Date = { Date() },
                retryPolicy: HTTPRetryPolicy = .default,
                circuitBreaker: HostCircuitBreaker<EnkaError>? = nil) {
        self.init(
            session: session,
            tables: tables,
            now: now,
            retryPolicy: retryPolicy,
            circuitBreaker: circuitBreaker,
            sleep: { try await Task.sleep(for: $0) },
            randomUnit: { Double.random(in: 0...1) }
        )
    }

    init(session: URLSession, tables: EnkaTables, now: @escaping @Sendable () -> Date = { Date() },
         retryPolicy: HTTPRetryPolicy = .default,
         circuitBreaker: HostCircuitBreaker<EnkaError>? = nil,
         sleep: @escaping @Sendable (Duration) async throws -> Void,
         randomUnit: @escaping @Sendable () -> Double = { Double.random(in: 0...1) }) {
        self.session = session
        calculator = StatCalculator(tables: tables)
        self.now = now
        self.retryPolicy = retryPolicy
        self.circuitBreaker = circuitBreaker ?? Self.defaultCircuitRegistry.breaker(for: session)
        self.sleep = sleep
        self.randomUnit = randomUnit
    }

    public func showcase(uid: GameUID) async throws(EnkaError) -> EnkaShowcase {
        if let cached = cache[uid], now() < cached.refreshesAt { return cached }
        do throws(EnkaError) {
            let data = try await fetch(uid)
            let showcase = try EnkaShowcase(response: data, uid: uid, calculator: calculator, fetchedAt: now())
            cache[uid] = showcase
            return showcase
        } catch {
            if !Task.isCancelled, error != .network(.cancelled) {
                StationLog.record(.network(.enkaRequestFailed))
            }
            throw error
        }
    }

    private func fetch(_ uid: GameUID) async throws(EnkaError) -> Data {
        if Task.isCancelled { throw .network(.cancelled) }
        if let active = circuitBreaker.activeState(for: Self.host, at: now()) {
            StationLog.record(.network(.hostCircuitShortCircuited))
            throw active.failure
        }
        var request = URLRequest(url: Self.endpoint.appending(path: uid.rawValue))
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let data: Data
        let response: HTTPURLResponse
        do {
            (data, response) = try await session.httpData(
                for: request,
                retryPolicy: retryPolicy,
                allowRetry: true,
                now: now,
                sleep: sleep,
                randomUnit: randomUnit
            )
        } catch is CancellationError {
            throw .network(.cancelled)
        } catch let error as URLError {
            if error.code == .cancelled || Task.isCancelled {
                throw .network(.cancelled)
            }
            throw error.meansOffline ? .offline : .network(error.code)
        } catch {
            throw Task.isCancelled ? .network(.cancelled) : .network(.unknown)
        }
        if response.statusCode == 200 {
            circuitBreaker.recordSuccess(for: Self.host)
            return data
        }
        let mapped: EnkaError = switch response.statusCode {
        case 400: .invalidUID
        case 404: .playerNotFound
        case 424: .unavailable
        case 429: .rateLimited
        case 500...599: .serverError(status: response.statusCode)
        default: .unexpectedStatus(response.statusCode)
        }
        if let baseCooldown = mapped.circuitCooldownSeconds {
            let timestamp = now()
            let retryAfter = response.retryAfterDelay(now: timestamp,
                                                      maxDelay: HostCircuitBreaker<EnkaError>.defaultMaxCooldown)
            circuitBreaker.trip(host: Self.host, failure: mapped, baseCooldown: baseCooldown,
                                retryAfter: retryAfter, at: timestamp)
            StationLog.record(.network(.hostCircuitOpened))
        }
        throw mapped
    }
}
