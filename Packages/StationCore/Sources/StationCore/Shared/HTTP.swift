import Foundation
import Synchronization

public struct HTTPRetryPolicy: Hashable, Sendable {
    public static let retryableStatusCodes: Set<Int> = [429, 502, 503, 504]
    public static let `default` = HTTPRetryPolicy(
        maxAttempts: 3,
        baseDelay: 0.25,
        maxDelay: 8.0,
        maxRetryAfter: 15.0,
        jitterFraction: 0.25,
        retryableStatusCodes: retryableStatusCodes
    )
    /// HoYoLAB HTTP 429 must fail immediately without retries so the per-host circuit breaker and global read gate halt traffic.
    public static let hoYoLAB = HTTPRetryPolicy(
        maxAttempts: 3,
        baseDelay: 0.25,
        maxDelay: 8.0,
        maxRetryAfter: 15.0,
        jitterFraction: 0.25,
        retryableStatusCodes: [502, 503, 504]
    )
    public static let none = HTTPRetryPolicy(
        maxAttempts: 1,
        baseDelay: 0,
        maxDelay: 0,
        maxRetryAfter: 0,
        jitterFraction: 0,
        retryableStatusCodes: []
    )

    public let maxAttempts: Int
    public let baseDelay: TimeInterval
    public let maxDelay: TimeInterval
    public let maxRetryAfter: TimeInterval
    public let jitterFraction: Double
    public let retryableStatusCodes: Set<Int>

    public init(maxAttempts: Int = 3, baseDelay: TimeInterval = 0.25, maxDelay: TimeInterval = 8.0,
                maxRetryAfter: TimeInterval = 15.0, jitterFraction: Double = 0.25,
                retryableStatusCodes: Set<Int> = Self.retryableStatusCodes) {
        self.maxAttempts = max(1, maxAttempts)
        self.baseDelay = max(0, baseDelay)
        self.maxDelay = max(0, maxDelay)
        self.maxRetryAfter = max(0, maxRetryAfter)
        self.jitterFraction = min(max(0, jitterFraction), 1)
        self.retryableStatusCodes = retryableStatusCodes
    }

    public static func isRetryable(statusCode: Int) -> Bool {
        retryableStatusCodes.contains(statusCode)
    }

    public func isRetryable(statusCode: Int) -> Bool {
        retryableStatusCodes.contains(statusCode)
    }

    public static func isSafeMethod(_ method: String?) -> Bool {
        switch (method ?? "GET").uppercased() {
        case "GET", "HEAD": true
        default: false
        }
    }

    public func retryDelay(forAttempt attempt: Int, retryAfterHeader: String? = nil, now: Date = Date(),
                           randomUnit: Double = Double.random(in: 0...1)) -> TimeInterval {
        if let headerDelay = HTTPRetryAfter.parse(retryAfterHeader, now: now, maxDelay: maxRetryAfter) {
            return headerDelay
        }
        let exponent = Double(max(0, attempt - 1))
        let exponential = min(baseDelay * pow(2.0, exponent), maxDelay)
        guard exponential > 0 else { return 0 }
        let unit = min(max(randomUnit, 0), 1)
        let factor = 1.0 + (unit * 2.0 - 1.0) * jitterFraction
        return min(max(0, exponential * factor), maxDelay)
    }
}

public enum HTTPRetryAfter {
    private static let dateFormats = [
        "EEE, dd MMM yyyy HH:mm:ss zzz",
        "EEEE, dd-MMM-yy HH:mm:ss zzz",
        "EEE MMM d HH:mm:ss yyyy",
        "EEE MMM  d HH:mm:ss yyyy",
    ]

    private static let formatters = Mutex<[DateFormatter]>({
        let posix = Locale(identifier: "en_US_POSIX")
        let gmt = TimeZone(secondsFromGMT: 0)!
        return dateFormats.map { format in
            let formatter = DateFormatter()
            formatter.locale = posix
            formatter.timeZone = gmt
            formatter.dateFormat = format
            return formatter
        }
    }())

    /// Parses numeric delta-seconds or an RFC 9110 HTTP-date `Retry-After` header value.
    public static func parse(_ headerValue: String?, now: Date = Date(),
                             maxDelay: TimeInterval = .infinity) -> TimeInterval? {
        guard let raw = headerValue?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        let cap = maxDelay.isNaN ? .infinity : max(0, maxDelay)
        if let seconds = Double(raw), seconds.isFinite {
            guard seconds >= 0 else { return nil }
            return min(seconds, cap)
        }
        let parsedDate: Date? = formatters.withLock { cached in
            for formatter in cached {
                if let date = formatter.date(from: raw) {
                    return date
                }
            }
            return nil
        }
        guard let parsedDate else { return nil }
        return min(max(0, parsedDate.timeIntervalSince(now)), cap)
    }
}

extension HTTPURLResponse {
    public func retryAfterDelay(now: Date = Date(), maxDelay: TimeInterval = .infinity) -> TimeInterval? {
        HTTPRetryAfter.parse(value(forHTTPHeaderField: "Retry-After"), now: now, maxDelay: maxDelay)
    }
}

public final class HostCircuitBreaker<Failure: Hashable & Sendable>: Sendable {
    public struct State: Hashable, Sendable {
        public let host: String
        public let failure: Failure
        public let openedAt: Date
        public let until: Date
        public let consecutiveTrips: Int
    }

    private struct Key: Hashable, Sendable {
        let host: String
        let scope: String?
    }

    public static var defaultMaxCooldown: TimeInterval { 900 }
    static var maxClockDrift: TimeInterval { 86_400 }

    private let states = Mutex<[Key: State]>([:])

    public init() {}

    public func activeState(for host: String, scope: String? = nil, at now: Date) -> State? {
        states.withLock { table in
            guard !table.isEmpty else { return nil }
            let normalized = host.lowercased()
            if let hostWide = activeState(for: Key(host: normalized, scope: nil), in: &table, at: now) {
                return hostWide
            }
            if let scope {
                return activeState(for: Key(host: normalized, scope: scope), in: &table, at: now)
            }
            return nil
        }
    }

    @discardableResult
    public func trip(host: String, scope: String? = nil, failure: Failure, baseCooldown: TimeInterval,
                     retryAfter: TimeInterval? = nil, maxCooldown: TimeInterval = HostCircuitBreaker.defaultMaxCooldown,
                     at now: Date) -> State {
        let normalized = host.lowercased()
        let key = Key(host: normalized, scope: scope)
        let cap: TimeInterval = if maxCooldown.isFinite {
            max(0, maxCooldown)
        } else if maxCooldown.isInfinite && maxCooldown < 0 {
            0
        } else {
            Self.defaultMaxCooldown
        }
        let sanitizedBase: TimeInterval = baseCooldown.isFinite ? max(0, baseCooldown) : 0
        let sanitizedRetryAfter: TimeInterval = retryAfter.flatMap { $0.isFinite ? max(0, $0) : nil } ?? 0
        return states.withLock { table in
            let previous = table[key]
            let trips: Int
            if let previous, now.timeIntervalSince(previous.openedAt) >= 0,
               now.timeIntervalSince(previous.openedAt) <= max(cap * 2, 60) {
                trips = min(previous.consecutiveTrips + 1, 6)
            } else {
                trips = 1
            }
            let escalated = sanitizedBase * pow(2.0, Double(trips - 1))
            let desired = max(escalated, sanitizedRetryAfter)
            let bounded = desired.isFinite ? min(desired, cap) : cap
            let until = now.addingTimeInterval(bounded)
            // Another in-flight request may already have received a longer Retry-After.
            if let previous, previous.openedAt <= now, previous.until > until { return previous }
            let state = State(host: normalized, failure: failure, openedAt: now,
                              until: until, consecutiveTrips: trips)
            table[key] = state
            return state
        }
    }

    public func recordSuccess(for host: String, scope: String? = nil, at now: Date = .distantFuture) {
        states.withLock { table in
            guard !table.isEmpty else { return }
            let normalized = host.lowercased()
            // A request admitted before another request tripped the breaker can finish during its cooldown.
            func clearExpired(_ key: Key) {
                if let state = table[key], state.until <= now { table.removeValue(forKey: key) }
            }
            clearExpired(Key(host: normalized, scope: nil))
            if let scope { clearExpired(Key(host: normalized, scope: scope)) }
        }
    }

    public func reset(host: String? = nil) {
        states.withLock { table in
            if let host {
                let normalized = host.lowercased()
                table = table.filter { $0.key.host != normalized }
            } else {
                table.removeAll()
            }
        }
    }

    private func activeState(for key: Key, in table: inout [Key: State], at now: Date) -> State? {
        guard let state = table[key] else { return nil }
        let remaining = state.until.timeIntervalSince(now)
        if !remaining.isFinite || remaining > Self.maxClockDrift {
            table.removeValue(forKey: key)
            return nil
        }
        if now >= state.until {
            return nil
        }
        return state
    }
}

final class SessionCircuitRegistry<Failure: Hashable & Sendable>: Sendable {
    private struct Storage {
        var breakers: NSMapTable<URLSession, HostCircuitBreaker<Failure>>?
    }

    private let storage = Mutex(Storage())

    func breaker(for session: URLSession) -> HostCircuitBreaker<Failure> {
        storage.withLock { current in
            let table: NSMapTable<URLSession, HostCircuitBreaker<Failure>>
            if let existing = current.breakers {
                table = existing
            } else {
                table = NSMapTable(keyOptions: .weakMemory, valueOptions: .strongMemory, capacity: 0)
                current.breakers = table
            }
            if let existing = table.object(forKey: session) {
                return existing
            }
            let created = HostCircuitBreaker<Failure>()
            table.setObject(created, forKey: session)
            return created
        }
    }
}

extension URLSession {
    func httpData(for request: URLRequest,
                  delegate: (any URLSessionTaskDelegate)? = nil) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await data(for: request, delegate: delegate)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        return (data, http)
    }

    func httpData(
        for request: URLRequest,
        delegate: (any URLSessionTaskDelegate)? = nil,
        retryPolicy: HTTPRetryPolicy,
        allowRetry: Bool = true,
        now: @Sendable () -> Date = { Date() },
        sleep: @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
        randomUnit: @Sendable () -> Double = { Double.random(in: 0...1) }
    ) async throws -> (Data, HTTPURLResponse) {
        let canRetry = allowRetry && HTTPRetryPolicy.isSafeMethod(request.httpMethod)
        let maxAttempts = canRetry ? retryPolicy.maxAttempts : 1
        var attempt = 1
        while true {
            try Task.checkCancellation()
            do {
                let (data, http) = try await httpData(for: request, delegate: delegate)
                guard canRetry, attempt < maxAttempts, retryPolicy.isRetryable(statusCode: http.statusCode) else {
                    return (data, http)
                }
                let delay = retryPolicy.retryDelay(
                    forAttempt: attempt,
                    retryAfterHeader: http.value(forHTTPHeaderField: "Retry-After"),
                    now: now(),
                    randomUnit: randomUnit()
                )
                try Task.checkCancellation()
                if delay > 0 {
                    try await sleep(.seconds(delay))
                }
                try Task.checkCancellation()
                attempt += 1
            } catch is CancellationError {
                throw CancellationError()
            } catch let error as URLError {
                if error.code == .cancelled || Task.isCancelled {
                    throw error
                }
                guard canRetry, attempt < maxAttempts, error.isTransientRetryable else {
                    throw error
                }
                let delay = retryPolicy.retryDelay(
                    forAttempt: attempt,
                    retryAfterHeader: nil,
                    now: now(),
                    randomUnit: randomUnit()
                )
                try Task.checkCancellation()
                if delay > 0 {
                    try await sleep(.seconds(delay))
                }
                try Task.checkCancellation()
                attempt += 1
            } catch {
                throw error
            }
        }
    }
}

extension URLError {
    public var meansOffline: Bool {
        switch code {
        case .notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .cannotConnectToHost,
             .dnsLookupFailed, .timedOut, .dataNotAllowed, .internationalRoamingOff:
            true
        default:
            false
        }
    }

    public var isTransientRetryable: Bool {
        switch code {
        case .timedOut, .networkConnectionLost, .cannotConnectToHost:
            true
        default:
            false
        }
    }
}
