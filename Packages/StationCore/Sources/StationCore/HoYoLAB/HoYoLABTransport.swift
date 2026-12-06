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
        try await send(request(endpoint.url, query: endpoint.query(for: role) + extra, headers: [:], body: nil))
    }

    func readRoles() async throws(HoYoLABError) -> HoYoLABEnvelope {
        try await send(request(HoYoLABEndpoint.Read.gameRoles.url, query: [], headers: [:], body: nil))
    }

    func perform(_ endpoint: HoYoLABEndpoint.Action, query: [URLQueryItem], body: Data? = nil)
        async throws(HoYoLABError) -> HoYoLABEnvelope {
        try await send(request(endpoint.url, query: query, headers: endpoint.headers, body: body))
    }

    private func request(_ url: URL, query: [URLQueryItem], headers: [String: String], body: Data?) -> URLRequest {
        var request = URLRequest(url: query.isEmpty ? url : url.appending(queryItems: query))
        request.httpMethod = body == nil ? "GET" : "POST"
        request.httpBody = body
        for (name, value) in Self.sharedHeaders.merging(headers, uniquingKeysWith: { _, new in new }) {
            request.setValue(value, forHTTPHeaderField: name)
        }
        if body != nil { request.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        request.setValue(dynamicSecret.header(), forHTTPHeaderField: "DS")
        request.setValue(jar.headerValue, forHTTPHeaderField: "Cookie")
        request.httpShouldHandleCookies = false
        return request
    }

    private func send(_ request: URLRequest) async throws(HoYoLABError) -> HoYoLABEnvelope {
        do {
            return try await receive(request)
        } catch {
            if error != .cancelled {
                StationDiagnostics.network.error("HoYoLAB \(StationDiagnostics.redactedRequest(request), privacy: .public) failed")
            }
            throw error
        }
    }

    private func receive(_ request: URLRequest) async throws(HoYoLABError) -> HoYoLABEnvelope {
        let data: Data
        let response: HTTPURLResponse
        do {
            try Task.checkCancellation()
            (data, response) = try await session.httpData(for: request)
        } catch is CancellationError {
            throw .cancelled
        } catch let error as URLError {
            throw HoYoLABError(urlError: error)
        } catch {
            throw Task.isCancelled ? .cancelled : .offline
        }
        guard (200..<300).contains(response.statusCode) else { throw HoYoLABError(httpStatus: response.statusCode) }
        guard let status = try? JSONDecoder().decode(WireStatus.self, from: data) else { throw .decodeError }
        return HoYoLABEnvelope(retcode: status.retcode, body: data)
    }
}

struct HoYoLABEnvelope: Sendable {
    let retcode: Int
    let body: Data

    func payload<Payload: Decodable>(_ type: Payload.Type) throws(HoYoLABError) -> Payload {
        guard let payload = try nullablePayload(type) else { throw .decodeError }
        return payload
    }

    func nullablePayload<Payload: Decodable>(_ type: Payload.Type) throws(HoYoLABError) -> Payload? {
        guard retcode == 0 else { throw HoYoLABError(retcode: retcode) }
        guard let wire = decodedData(type) else { throw .decodeError }
        return wire.data
    }

    func optionalPayload<Payload: Decodable>(_ type: Payload.Type) -> Payload? {
        decodedData(type)?.data
    }

    private func decodedData<Payload: Decodable>(_: Payload.Type) -> WireData<Payload>? {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try? decoder.decode(WireData<Payload>.self, from: body)
    }
}

private struct WireStatus: Decodable {
    let retcode: Int
}

private struct WireData<Payload: Decodable>: Decodable {
    let data: Payload?
}
