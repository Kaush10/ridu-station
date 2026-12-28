import Foundation
import Synchronization

public actor EnkaZZZClient {
    static let userAgent = "StationPublic/1.0"
    static let maxCacheEntries = 32
    private static let endpoint = URL(string: "https://enka.network/api/zzz/uid/")!
    private static let host = "enka.network"
    static let defaultCircuitRegistry = SessionCircuitRegistry<EnkaError>()

    private struct CacheEntry {
        let showcase: EnkaShowcase
        let fetchedAt: Date
        var accessOrder: UInt64
    }

    private let session: URLSession
    private let calculator: StatCalculator
    private let now: @Sendable () -> Date
    private let retryPolicy: HTTPRetryPolicy
    private let circuitBreaker: HostCircuitBreaker<EnkaError>
    private let sleep: @Sendable (Duration) async throws -> Void
    private let randomUnit: @Sendable () -> Double
    private var cache: [GameUID: CacheEntry] = [:]
    private var accessCounter: UInt64 = 0
    private var inFlight: [GameUID: InFlightShowcaseFetch] = [:]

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
        let currentNow = now()
        if let cached = cache[uid] {
            if cached.fetchedAt <= currentNow && currentNow < cached.showcase.refreshesAt {
                touchCacheEntry(uid)
                return cached.showcase
            }
            cache.removeValue(forKey: uid)
        }
        if Task.isCancelled {
            throw .network(.cancelled)
        }

        let flight: InFlightShowcaseFetch
        let waiterID: UUID
        if let existing = inFlight[uid], let joinedWaiter = existing.addWaiter() {
            flight = existing
            waiterID = joinedWaiter
        } else {
            let initialWaiter = UUID()
            let flightID = UUID()
            let created = InFlightShowcaseFetch(id: flightID, initialWaiter: initialWaiter) { [weak self] in
                guard let self else { return }
                Task {
                    await self.removeInFlight(uid: uid, id: flightID)
                }
            }
            inFlight[uid] = created
            let task = Task {
                await self.runInFlightFetch(uid: uid, flight: created)
            }
            created.attach(task: task)
            flight = created
            waiterID = initialWaiter
        }

        let result = await flight.wait(waiterID: waiterID)
        switch result {
        case .success(let showcase):
            return showcase
        case .failure(let error):
            throw error
        }
    }

    var cachedCount: Int { cache.count }

    func inFlightWaiterCount(for uid: GameUID) -> Int {
        inFlight[uid]?.waiterCount ?? 0
    }

    private func touchCacheEntry(_ uid: GameUID) {
        guard var entry = cache[uid] else { return }
        accessCounter &+= 1
        entry.accessOrder = accessCounter
        cache[uid] = entry
    }

    private func storeCache(_ showcase: EnkaShowcase, for uid: GameUID, fetchedAt: Date) {
        guard fetchedAt < showcase.refreshesAt else {
            cache.removeValue(forKey: uid)
            return
        }
        accessCounter &+= 1
        cache[uid] = CacheEntry(showcase: showcase, fetchedAt: fetchedAt, accessOrder: accessCounter)
        guard cache.count > Self.maxCacheEntries else { return }
        cache = cache.filter { $0.value.fetchedAt <= fetchedAt && fetchedAt < $0.value.showcase.refreshesAt }
        while cache.count > Self.maxCacheEntries {
            guard let oldest = cache.min(by: { $0.value.accessOrder < $1.value.accessOrder })?.key else { break }
            cache.removeValue(forKey: oldest)
        }
    }

    private func removeInFlight(uid: GameUID, id: UUID) {
        if inFlight[uid]?.id == id {
            inFlight.removeValue(forKey: uid)
        }
    }

    private func runInFlightFetch(uid: GameUID, flight: InFlightShowcaseFetch) async {
        let outcome: Result<EnkaShowcase, EnkaError>
        var fetchedAt: Date?
        do throws(EnkaError) {
            let data = try await fetch(uid)
            let timestamp = now()
            let showcase = try EnkaShowcase(response: data, uid: uid, calculator: calculator, fetchedAt: timestamp)
            fetchedAt = timestamp
            outcome = .success(showcase)
        } catch {
            if !Task.isCancelled, error != .network(.cancelled) {
                StationLog.record(.network(.enkaRequestFailed))
            }
            outcome = .failure(error)
        }
        if inFlight[uid]?.id == flight.id {
            inFlight.removeValue(forKey: uid)
        }
        let (waiters, accepted) = flight.complete(with: outcome)
        if accepted, case .success(let showcase) = outcome, let fetchedAt {
            storeCache(showcase, for: uid, fetchedAt: fetchedAt)
        }
        for continuation in waiters {
            continuation.resume(returning: outcome)
        }
    }

    private func fetch(_ uid: GameUID) async throws(EnkaError) -> Data {
        if Task.isCancelled { throw .network(.cancelled) }
        if let active = circuitBreaker.activeState(for: Self.host, at: now()) {
            StationLog.record(.network(.hostCircuitShortCircuited))
            throw active.failure
        }
        var request = URLRequest(url: Self.endpoint.appending(path: uid.rawValue),
                                 cachePolicy: .reloadIgnoringLocalCacheData)
        request.httpShouldHandleCookies = false
        request.setValue("no-store", forHTTPHeaderField: "Cache-Control")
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
            circuitBreaker.recordSuccess(for: Self.host, at: now())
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

private final class InFlightShowcaseFetch: Sendable {
    let id: UUID
    private let onCancelLastWaiter: @Sendable () -> Void

    private struct State {
        var task: Task<Void, Never>?
        var completed: Result<EnkaShowcase, EnkaError>?
        var waiters: Set<UUID>
        var continuations: [UUID: CheckedContinuation<Result<EnkaShowcase, EnkaError>, Never>] = [:]
        var cancelled = false
    }

    private let state: Mutex<State>

    init(id: UUID = UUID(), initialWaiter: UUID, onCancelLastWaiter: @escaping @Sendable () -> Void) {
        self.id = id
        self.onCancelLastWaiter = onCancelLastWaiter
        self.state = Mutex(State(waiters: [initialWaiter]))
    }

    var waiterCount: Int {
        state.withLock { $0.waiters.count }
    }

    func attach(task: Task<Void, Never>) {
        let shouldCancel = state.withLock { current -> Bool in
            guard current.completed == nil else { return false }
            current.task = task
            return current.cancelled
        }
        if shouldCancel {
            task.cancel()
        }
    }

    func addWaiter() -> UUID? {
        state.withLock { current in
            guard !current.cancelled, current.completed == nil else { return nil }
            let waiterID = UUID()
            current.waiters.insert(waiterID)
            return waiterID
        }
    }

    func wait(waiterID: UUID) async -> Result<EnkaShowcase, EnkaError> {
        await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Result<EnkaShowcase, EnkaError>, Never>) in
                enum WaitAction {
                    case resume(Result<EnkaShowcase, EnkaError>)
                    case cancelAndResumeCancelled(Task<Void, Never>?)
                    case suspended
                }
                let action = state.withLock { current -> WaitAction in
                    if let completed = current.completed {
                        current.waiters.remove(waiterID)
                        return .resume(completed)
                    }
                    guard current.waiters.contains(waiterID), !current.cancelled else {
                        current.waiters.remove(waiterID)
                        return .resume(.failure(.network(.cancelled)))
                    }
                    if Task.isCancelled {
                        current.waiters.remove(waiterID)
                        if current.waiters.isEmpty {
                            current.cancelled = true
                            return .cancelAndResumeCancelled(current.task)
                        }
                        return .resume(.failure(.network(.cancelled)))
                    }
                    current.continuations[waiterID] = continuation
                    return .suspended
                }
                switch action {
                case .resume(let value):
                    continuation.resume(returning: value)
                case .cancelAndResumeCancelled(let taskToCancel):
                    continuation.resume(returning: .failure(.network(.cancelled)))
                    taskToCancel?.cancel()
                    onCancelLastWaiter()
                case .suspended:
                    break
                }
            }
        } onCancel: {
            cancelWaiter(waiterID)
        }
    }

    func complete(with result: Result<EnkaShowcase, EnkaError>)
        -> (waiters: [CheckedContinuation<Result<EnkaShowcase, EnkaError>, Never>], accepted: Bool) {
        state.withLock { current in
            let wasCancelled = current.cancelled
            current.completed = result
            current.task = nil
            current.waiters.removeAll()
            let pending = Array(current.continuations.values)
            current.continuations.removeAll()
            return (pending, !wasCancelled)
        }
    }

    private func cancelWaiter(_ waiterID: UUID) {
        let outcome = state.withLock { current -> (
            continuation: CheckedContinuation<Result<EnkaShowcase, EnkaError>, Never>?,
            taskToCancel: Task<Void, Never>?,
            cancelledLast: Bool
        ) in
            let continuation = current.continuations.removeValue(forKey: waiterID)
            let removed = current.waiters.remove(waiterID) != nil
            guard removed, current.completed == nil, current.waiters.isEmpty, !current.cancelled else {
                return (continuation, nil, false)
            }
            current.cancelled = true
            return (continuation, current.task, true)
        }
        outcome.continuation?.resume(returning: .failure(.network(.cancelled)))
        if outcome.cancelledLast {
            outcome.taskToCancel?.cancel()
            onCancelLastWaiter()
        }
    }
}
