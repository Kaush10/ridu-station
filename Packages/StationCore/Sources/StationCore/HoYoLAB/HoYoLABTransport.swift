import Foundation

struct HoYoLABTransport: Sendable {
    static let sharedHeaders = [
        "x-rpc-app_version": "1.5.0",
        "x-rpc-client_type": "5",
        "x-rpc-language": "en-us",
        "Referer": "https://act.hoyolab.com/",
        "Origin": "https://act.hoyolab.com",
    ]

    let session: URLSession
    let jar: HoYoLABCookieJar
    let dynamicSecret: HoYoLABDynamicSecret
    let now: @Sendable () -> Date
    let retryPolicy: HTTPRetryPolicy
    let circuitBreaker: HostCircuitBreaker<HoYoLABError>
    let sleep: @Sendable (Duration) async throws -> Void
    let randomUnit: @Sendable () -> Double

    init(
        session: URLSession,
        jar: HoYoLABCookieJar,
        dynamicSecret: HoYoLABDynamicSecret,
        now: @escaping @Sendable () -> Date = { Date() },
        retryPolicy: HTTPRetryPolicy = .hoYoLAB,
        circuitBreaker: HostCircuitBreaker<HoYoLABError>? = nil,
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
        randomUnit: @escaping @Sendable () -> Double = { Double.random(in: 0...1) }
    ) {
        self.session = session
        self.jar = jar
        self.dynamicSecret = dynamicSecret
        self.now = now
        self.retryPolicy = retryPolicy
        self.circuitBreaker = circuitBreaker ?? HostCircuitBreaker()
        self.sleep = sleep
        self.randomUnit = randomUnit
    }

    func read(_ endpoint: HoYoLABEndpoint.Read, role: GameRole, extra: [URLQueryItem] = [])
        async throws(HoYoLABError) -> HoYoLABEnvelope {
        try await send(request(endpoint.url, query: endpoint.query(for: role) + extra, headers: [:], body: nil),
                       operation: .read(endpoint))
    }

    func readRoles() async throws(HoYoLABError) -> HoYoLABEnvelope {
        try await send(request(HoYoLABEndpoint.Read.gameRoles.url, query: [], headers: [:], body: nil),
                       operation: .read(.gameRoles))
    }

    func perform(_ endpoint: HoYoLABEndpoint.Action, query: [URLQueryItem], body: Data? = nil)
        async throws(HoYoLABError) -> HoYoLABEnvelope {
        try await send(request(endpoint.url, query: query, headers: endpoint.headers, body: body),
                       operation: .action(endpoint))
    }

    func tripCircuit(for operation: HoYoLABEndpoint.Operation, error: HoYoLABError, retryAfter: TimeInterval? = nil) {
        tripCircuit(forHost: operation.host, error: error, retryAfter: retryAfter)
        StationLog.recordHoYoLABFailure(error, during: operation)
    }

    private func request(_ url: URL, query: [URLQueryItem], headers: [String: String], body: Data?) -> URLRequest {
        var request = URLRequest(url: query.isEmpty ? url : url.appending(queryItems: query),
                                 cachePolicy: .reloadIgnoringLocalCacheData)
        request.httpMethod = body == nil ? "GET" : "POST"
        request.httpBody = body
        for (name, value) in Self.sharedHeaders {
            request.setValue(value, forHTTPHeaderField: name)
        }
        for (name, value) in headers {
            request.setValue(value, forHTTPHeaderField: name)
        }
        if body != nil { request.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        request.setValue(dynamicSecret.header(), forHTTPHeaderField: "DS")
        request.setValue(jar.headerValue, forHTTPHeaderField: "Cookie")
        request.httpShouldHandleCookies = false
        // `reloadIgnoringLocalCacheData` only skips reading. Without this, URLCache writes the Cookie header to disk.
        request.setValue("no-store", forHTTPHeaderField: "Cache-Control")
        return request
    }

    private func send(_ request: URLRequest, operation: HoYoLABEndpoint.Operation) async throws(HoYoLABError)
        -> HoYoLABEnvelope {
        if Task.isCancelled { throw .cancelled }
        let host = request.url?.host()?.lowercased() ?? operation.host
        if let host, let active = circuitBreaker.activeState(for: host, scope: jar.sessionFingerprint, at: now()) {
            StationLog.record(.network(.hostCircuitShortCircuited))
            StationLog.recordHoYoLABFailure(active.failure, during: operation)
            throw active.failure
        }
        do throws(TransportFailure) {
            let envelope = try await receive(request, operation: operation)
            if let error = HoYoLABError.retcodes[envelope.retcode] {
                tripCircuit(forHost: host, error: error, retryAfter: nil)
                StationLog.recordHoYoLABFailure(error, during: operation)
            } else if envelope.retcode == 0, let host {
                circuitBreaker.recordSuccess(for: host, scope: jar.sessionFingerprint, at: now())
            }
            return envelope
        } catch {
            tripCircuit(forHost: host, error: error.error, retryAfter: error.retryAfter)
            StationLog.recordHoYoLABFailure(error.error, during: operation)
            throw error.error
        }
    }

    private func receive(_ request: URLRequest, operation: HoYoLABEndpoint.Operation) async throws(TransportFailure)
        -> HoYoLABEnvelope {
        let data: Data
        let response: HTTPURLResponse
        let effectivePolicy = operation.isIdempotentRead ? retryPolicy : .none
        do {
            try Task.checkCancellation()
            (data, response) = try await session.httpData(
                for: request,
                delegate: SessionRedirectGuard(),
                retryPolicy: effectivePolicy,
                allowRetry: operation.isIdempotentRead,
                now: now,
                sleep: sleep,
                randomUnit: randomUnit
            )
        } catch is CancellationError {
            throw TransportFailure(error: .cancelled)
        } catch let error as URLError {
            throw TransportFailure(error: HoYoLABError(urlError: error))
        } catch {
            throw TransportFailure(error: Task.isCancelled ? .cancelled : .offline)
        }
        guard (200..<300).contains(response.statusCode) else {
            let timestamp = now()
            let retryAfter = response.retryAfterDelay(now: timestamp,
                                                      maxDelay: HostCircuitBreaker<HoYoLABError>.defaultMaxCooldown)
            let endsAt = response.statusCode == 503 ? retryAfter.map { timestamp.addingTimeInterval($0) } : nil
            throw TransportFailure(error: HoYoLABError(httpStatus: response.statusCode, retryAfterEndsAt: endsAt),
                                   retryAfter: retryAfter)
        }
        let retcode: Int
        if let fast = Self.parseFastRetcode(in: data) {
            retcode = fast
        } else if let status = try? JSONDecoder().decode(WireStatus.self, from: data) {
            retcode = status.retcode
        } else {
            throw TransportFailure(error: .decodeError)
        }
        return HoYoLABEnvelope(retcode: retcode, body: data, operation: operation)
    }

    private static let retcodeKey: StaticString = "retcode"

    /// Validates a clean RFC 8259 JSON envelope and extracts top-level `"retcode"` without allocating a Foundation
    /// JSON object graph. Returns `nil` on escapes, non-ASCII keys or a duplicate retcode so `JSONDecoder`
    /// handles every edge case identically.
    private static func parseFastRetcode(in data: Data) -> Int? {
        data.withUnsafeBytes { raw in
            guard let ptr = raw.bindMemory(to: UInt8.self).baseAddress else { return nil }
            let count = raw.count
            var i = 0
            PlainJSON.skipWS(ptr, count, &i)
            guard i < count, ptr[i] == 0x7B else { return nil } // '{'
            i &+= 1
            PlainJSON.skipWS(ptr, count, &i)
            guard i < count, ptr[i] != 0x7D else { return nil }
            var foundRetcode: Int?
            while true {
                PlainJSON.skipWS(ptr, count, &i)
                guard i < count else { return nil }
                let kStart = i
                // JSONDecoder validates every top-level key even when the value is ignored.
                guard PlainJSON.skipPlainString(ptr, count, &i, asciiOnly: true) else { return nil }
                let keyStart = kStart &+ 1
                let keyLen = (i &- 1) &- keyStart
                PlainJSON.skipWS(ptr, count, &i)
                guard i < count, ptr[i] == 0x3A else { return nil }
                i &+= 1
                PlainJSON.skipWS(ptr, count, &i)
                if keyLen == 7, memcmp(ptr + keyStart, Self.retcodeKey.utf8Start, 7) == 0 {
                    guard foundRetcode == nil, let parsed = parseSignedInt(ptr, count, &i) else { return nil }
                    foundRetcode = parsed
                } else {
                    guard PlainJSON.skipJSONValue(ptr, count, &i) else { return nil }
                }
                PlainJSON.skipWS(ptr, count, &i)
                guard i < count else { return nil }
                if ptr[i] == 0x2C { i &+= 1; continue }
                if ptr[i] == 0x7D { i &+= 1; break }
                return nil
            }
            PlainJSON.skipWS(ptr, count, &i)
            guard i == count else { return nil }
            return foundRetcode
        }
    }

    @inline(__always)
    private static func parseSignedInt(_ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int) -> Int? {
        guard i < count else { return nil }
        var negative = false
        if ptr[i] == 0x2D {
            negative = true
            i &+= 1
        }
        let start = i
        var value: UInt64 = 0
        while i < count {
            let d = ptr[i] &- 0x30
            if d > 9 { break }
            let (mul, o1) = value.multipliedReportingOverflow(by: 10)
            let (add, o2) = mul.addingReportingOverflow(UInt64(d))
            guard !o1, !o2 else { return nil }
            value = add
            i &+= 1
        }
        guard i > start else { return nil }
        if i &- start > 1, ptr[start] == 0x30 { return nil }
        if i < count, (ptr[i] == 0x2E || ptr[i] == 0x65 || ptr[i] == 0x45) { return nil }
        if negative {
            if value == UInt64(Int.max) + 1 { return Int.min }
            guard value <= UInt64(Int.max) else { return nil }
            return -Int(value)
        }
        guard value <= UInt64(Int.max) else { return nil }
        return Int(value)
    }

    private func tripCircuit(forHost host: String?, error: HoYoLABError, retryAfter: TimeInterval?) {
        guard let host, let cooldown = error.circuitCooldown else { return }
        circuitBreaker.trip(
            host: host,
            scope: cooldown.sessionScoped ? jar.sessionFingerprint : nil,
            failure: error,
            baseCooldown: cooldown.baseSeconds,
            retryAfter: retryAfter,
            at: now()
        )
        StationLog.record(.network(.hostCircuitOpened))
    }
}

private struct TransportFailure: Error, Sendable {
    let error: HoYoLABError
    let retryAfter: TimeInterval?

    init(error: HoYoLABError, retryAfter: TimeInterval? = nil) {
        self.error = error
        self.retryAfter = retryAfter
    }
}

/// URLSession copies the Cookie header onto a redirected request whatever its host. This stops any redirect that would
/// carry the session outside HoYoverse; the caller then sees the 3xx status.
private final class SessionRedirectGuard: NSObject, URLSessionTaskDelegate {
    private static let domains = ["hoyolab.com", "hoyoverse.com"]

    func urlSession(_: URLSession, task _: URLSessionTask, willPerformHTTPRedirection _: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? {
        guard let url = request.url, url.scheme?.lowercased() == "https", let host = url.host()?.lowercased(),
              Self.domains.contains(where: { host == $0 || host.hasSuffix("." + $0) }) else { return nil }
        return request
    }
}

struct HoYoLABEnvelope: Sendable {
    let retcode: Int
    let body: Data
    let operation: HoYoLABEndpoint.Operation

    func payload<Payload: Decodable>(_ type: Payload.Type) throws(HoYoLABError) -> Payload {
        guard let payload = try nullablePayload(type) else { throw malformedPayload() }
        return payload
    }

    func nullablePayload<Payload: Decodable>(_ type: Payload.Type) throws(HoYoLABError) -> Payload? {
        if retcode != 0 {
            guard let known = HoYoLABError.retcodes[retcode] else { throw malformedPayload() }
            throw known
        }
        guard let wire = decodedData(type) else { throw malformedPayload() }
        return wire.data
    }

    func optionalPayload<Payload: Decodable>(_ type: Payload.Type) -> Payload? {
        decodedData(type)?.data
    }

    private func malformedPayload() -> HoYoLABError {
        StationLog.recordHoYoLABFailure(.decodeError, during: operation)
        return .decodeError
    }

    private func decodedData<Payload: Decodable>(_: Payload.Type) -> WireData<Payload?>? {
        let decoder = JSONDecoder()
        if Payload.self is any HoYoLABDirectKeyDecodable.Type {
            if Self.hasNoncanonicalKeys(body) {
                decoder.keyDecodingStrategy = .custom { path in
                    let key = path.last!
                    let name = key.stringValue
                    guard !name.hasPrefix("_"), !name.hasSuffix("_") else { return key }
                    if name.contains("_") {
                        return name.split(separator: "_").joined(separator: "_").lowercased().codingKey
                    }
                    return name.replacing(/[A-Z]/) { "_" + $0.output.lowercased() }.codingKey
                }
            }
        } else {
            decoder.keyDecodingStrategy = .convertFromSnakeCase
        }
        return try? decoder.decode(WireData<Payload?>.self, from: body)
    }

    // A lossy array or optional property can silently discard a mixed-case key, so a
    // failed decode alone cannot tell us when to handle alternate spellings.
    private static func hasNoncanonicalKeys(_ body: Data) -> Bool {
        body.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
            if bytes.prefix(4).contains(0) { return true } // UTF-16 or UTF-32
            for colon in bytes.indices where bytes[colon] == 0x3A {
                var end = colon
                while end > 0, bytes[end - 1] <= 0x20 { end -= 1 }
                guard end > 0, bytes[end - 1] == 0x22 else { continue }
                var i = end - 1
                while i > 0 {
                    i -= 1
                    let byte = bytes[i]
                    if byte == 0x22 { break }
                    if byte == 0x5C || byte >= 0x80 || (65...90).contains(byte)
                        || (byte == 0x5F && bytes[i + 1] == 0x5F) { return true }
                }
            }
            return false
        }
    }
}

/// Marker for HoYoLAB wire payloads whose `CodingKeys` match snake_case directly, skipping `.convertFromSnakeCase`.
protocol HoYoLABDirectKeyDecodable: Decodable {}

private struct WireStatus: Decodable {
    let retcode: Int
}

private struct WireData<Payload: Decodable>: Decodable {
    let data: Payload
}
