import Foundation

struct HoYoLABTransport: Sendable {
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

    private static let redirectGuard = SessionRedirectGuard()
    private static let baseReadHeaders: [String: String] = [
        "x-rpc-app_version": "1.5.0",
        "x-rpc-client_type": "5",
        "x-rpc-language": "en-us",
        "Referer": "https://act.hoyolab.com/",
        "Origin": "https://act.hoyolab.com",
        // `reloadIgnoringLocalCacheData` only skips reading. Without this, URLCache writes the Cookie header to disk.
        "Cache-Control": "no-store",
    ]

    func read(_ endpoint: HoYoLABEndpoint.Read, role: GameRole, extra: [URLQueryItem] = [])
        async throws(HoYoLABError) -> HoYoLABEnvelope {
        try await send(request(url: endpoint.url(for: role, extra: extra), headers: [:], body: nil),
                       operation: .read(endpoint))
    }

    func readAgentDetail(agents: [AgentID], role: GameRole) async throws(HoYoLABError) -> HoYoLABEnvelope {
        try await send(request(url: HoYoLABEndpoint.Read.agentDetail.agentDetailURL(for: role, agents: agents),
                               headers: [:], body: nil),
                       operation: .read(.agentDetail))
    }

    func readRoles() async throws(HoYoLABError) -> HoYoLABEnvelope {
        try await send(request(url: HoYoLABEndpoint.Read.gameRoles.url, headers: [:], body: nil),
                       operation: .read(.gameRoles))
    }

    func perform(_ endpoint: HoYoLABEndpoint.Action, query: [URLQueryItem], body: Data? = nil)
        async throws(HoYoLABError) -> HoYoLABEnvelope {
        let target = query.isEmpty ? endpoint.url : endpoint.url.appending(queryItems: query)
        return try await send(request(url: target, headers: endpoint.headers, body: body),
                              operation: .action(endpoint))
    }

    func tripCircuit(for operation: HoYoLABEndpoint.Operation, error: HoYoLABError, retryAfter: TimeInterval? = nil) {
        tripCircuit(forHost: operation.host, error: error, retryAfter: retryAfter)
        StationLog.recordHoYoLABFailure(error, during: operation)
    }

    private func request(url: URL, headers: [String: String], body: Data?) -> URLRequest {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.httpMethod = body == nil ? "GET" : "POST"
        request.httpBody = body
        var allHeaders = Self.baseReadHeaders
        if !headers.isEmpty {
            for (name, value) in headers {
                allHeaders[name] = value
            }
        }
        if body != nil { allHeaders["Content-Type"] = "application/json" }
        allHeaders["DS"] = dynamicSecret.header()
        allHeaders["Cookie"] = jar.headerValue
        request.allHTTPHeaderFields = allHeaders
        request.httpShouldHandleCookies = false
        return request
    }

    private func send(_ request: URLRequest, operation: HoYoLABEndpoint.Operation) async throws(HoYoLABError)
        -> HoYoLABEnvelope {
        if Task.isCancelled { throw .cancelled }
        let host = operation.host ?? request.url?.host()?.lowercased()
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
                delegate: Self.redirectGuard,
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
        let fastDataRange: Range<Int>?
        if let fast = Self.parseFastEnvelope(in: data) {
            retcode = fast.retcode
            fastDataRange = fast.dataRange
        } else if let status = try? JSONDecoder().decode(WireStatus.self, from: data) {
            retcode = status.retcode
            fastDataRange = nil
        } else {
            throw TransportFailure(error: .decodeError)
        }
        return HoYoLABEnvelope(retcode: retcode, body: data, operation: operation, fastDataRange: fastDataRange)
    }

    private static let retcodeKey: StaticString = "retcode"
    private static let dataKey: StaticString = "data"

    /// Validates a clean RFC 8259 JSON envelope and extracts top-level `"retcode"` (and `"data"` byte range)
    /// without allocating a Foundation JSON object graph. Returns `nil` on escapes, non-ASCII keys or duplicate
    /// retcode so `JSONDecoder` handles every edge case identically.
    private static func parseFastEnvelope(in data: Data) -> (retcode: Int, dataRange: Range<Int>?)? {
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
            var foundDataRange: Range<Int>?
            var dataDuplicate = false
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
                    guard foundRetcode == nil, let parsed = PlainJSON.parseSignedInt(ptr, count, &i) else { return nil }
                    foundRetcode = parsed
                } else if keyLen == 4, memcmp(ptr + keyStart, Self.dataKey.utf8Start, 4) == 0 {
                    let valStart = i
                    guard PlainJSON.skipJSONValue(ptr, count, &i) else { return nil }
                    if foundDataRange != nil {
                        dataDuplicate = true
                    } else {
                        foundDataRange = valStart..<i
                    }
                } else {
                    if !PlainJSON.isCanonicalSnakeKey(ptr, keyStart, keyLen) {
                        dataDuplicate = true
                    }
                    guard PlainJSON.skipJSONValue(ptr, count, &i) else { return nil }
                }
                PlainJSON.skipWS(ptr, count, &i)
                guard i < count else { return nil }
                if ptr[i] == 0x2C { i &+= 1; continue }
                if ptr[i] == 0x7D { i &+= 1; break }
                return nil
            }
            PlainJSON.skipWS(ptr, count, &i)
            guard i == count, let retcode = foundRetcode else { return nil }
            return (retcode, dataDuplicate ? nil : foundDataRange)
        }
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
private final class SessionRedirectGuard: NSObject, URLSessionTaskDelegate, Sendable {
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
    let fastDataRange: Range<Int>?

    init(retcode: Int, body: Data, operation: HoYoLABEndpoint.Operation, fastDataRange: Range<Int>? = nil) {
        self.retcode = retcode
        self.body = body
        self.operation = operation
        self.fastDataRange = fastDataRange
    }

    func fastPayload<Value>(parse: (UnsafePointer<UInt8>, Range<Int>) -> Value?) -> Value? {
        guard retcode == 0, let range = fastDataRange else { return nil }
        return body.withUnsafeBytes { raw in
            guard let ptr = raw.bindMemory(to: UInt8.self).baseAddress else { return nil }
            return parse(ptr, range)
        }
    }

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
