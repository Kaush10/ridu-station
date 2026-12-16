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

    private func request(_ url: URL, query: [URLQueryItem], headers: [String: String], body: Data?) -> URLRequest {
        var request = URLRequest(url: query.isEmpty ? url : url.appending(queryItems: query),
                                 cachePolicy: .reloadIgnoringLocalCacheData)
        request.httpMethod = body == nil ? "GET" : "POST"
        request.httpBody = body
        for (name, value) in Self.sharedHeaders.merging(headers, uniquingKeysWith: { _, new in new }) {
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
        do {
            let envelope = try await receive(request, operation: operation)
            if let error = HoYoLABError.retcodes[envelope.retcode] {
                StationLog.recordHoYoLABFailure(error, during: operation)
            }
            return envelope
        } catch {
            StationLog.recordHoYoLABFailure(error, during: operation)
            throw error
        }
    }

    private func receive(_ request: URLRequest, operation: HoYoLABEndpoint.Operation) async throws(HoYoLABError)
        -> HoYoLABEnvelope {
        let data: Data
        let response: HTTPURLResponse
        do {
            try Task.checkCancellation()
            (data, response) = try await session.httpData(for: request, delegate: SessionRedirectGuard())
        } catch is CancellationError {
            throw .cancelled
        } catch let error as URLError {
            throw HoYoLABError(urlError: error)
        } catch {
            throw Task.isCancelled ? .cancelled : .offline
        }
        guard (200..<300).contains(response.statusCode) else { throw HoYoLABError(httpStatus: response.statusCode) }
        guard let status = try? JSONDecoder().decode(WireStatus.self, from: data) else { throw .decodeError }
        return HoYoLABEnvelope(retcode: status.retcode, body: data, operation: operation)
    }
}

/// URLSession copies the Cookie header onto a redirected request whatever its host. This stops any redirect that would
/// carry the session outside HoYoverse; the caller then sees the 3xx status.
private final class SessionRedirectGuard: NSObject, URLSessionTaskDelegate {
    private static let domains = ["hoyolab.com", "hoyoverse.com"]

    func urlSession(_: URLSession, task _: URLSessionTask, willPerformHTTPRedirection _: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? {
        guard let url = request.url, url.scheme == "https", let host = url.host()?.lowercased(),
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
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try? decoder.decode(WireData<Payload?>.self, from: body)
    }
}

private struct WireStatus: Decodable {
    let retcode: Int
}

private struct WireData<Payload: Decodable>: Decodable {
    let data: Payload
}
