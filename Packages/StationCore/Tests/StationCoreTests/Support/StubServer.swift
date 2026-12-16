import Foundation
import Synchronization

struct RecordedRequest: Sendable {
    let method: String
    let url: URL
    let headers: [String: String]
    let body: Data

    func header(_ name: String) -> String? {
        headers.first { $0.key.caseInsensitiveCompare(name) == .orderedSame }?.value
    }

    func query(_ name: String) -> String? {
        URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == name }?.value
    }
}

enum StubReply: Sendable {
    case json(Int, Data, headers: [String: String] = [:])
    case failure(URLError.Code)
    case redirect(to: String)

    static func json(_ text: String, status: Int = 200) -> StubReply { .json(status, Data(text.utf8)) }
}

final class StubServer: Sendable {
    static let header = "X-Stub-Server"

    let session: URLSession
    private let id = UUID().uuidString
    private let handler: @Sendable (RecordedRequest) -> StubReply
    private let log = Mutex<[RecordedRequest]>([])

    init(_ handler: @escaping @Sendable (RecordedRequest) -> StubReply) {
        self.handler = handler
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        config.httpAdditionalHeaders = [Self.header: id]
        session = URLSession(configuration: config)
        StubURLProtocol.servers.withLock { $0[id] = self }
    }

    var requests: [RecordedRequest] { log.withLock { $0 } }

    fileprivate func answer(_ request: RecordedRequest) -> StubReply {
        log.withLock { $0.append(request) }
        return handler(request)
    }
}

final class StubURLProtocol: URLProtocol, @unchecked Sendable {
    static let servers = Mutex<[String: StubServer]>([:])

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let url = request.url!
        let serverID = request.value(forHTTPHeaderField: StubServer.header) ?? ""
        guard let server = Self.servers.withLock({ $0[serverID] }) else {
            client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
            return
        }
        let recorded = RecordedRequest(method: request.httpMethod ?? "GET", url: url,
                                       headers: request.allHTTPHeaderFields ?? [:], body: bodyData())
        switch server.answer(recorded) {
        case .json(let status, let data, let headers):
            let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1",
                                           headerFields: headers.merging(["Content-Type": "application/json"]) { first, _ in first })!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        case .failure(let code):
            client?.urlProtocol(self, didFailWithError: URLError(code))
        case .redirect(let target):
            // CFNetwork copies every header, `Cookie` included, onto the request it builds for the new host.
            var next = request
            next.url = URL(string: target)!
            let response = HTTPURLResponse(url: url, statusCode: 302, httpVersion: "HTTP/1.1",
                                           headerFields: ["Location": target])!
            client?.urlProtocol(self, wasRedirectedTo: next, redirectResponse: response)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    override func stopLoading() {}

    private func bodyData() -> Data {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 65_536)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count <= 0 { break }
            data.append(buffer, count: count)
        }
        return data
    }
}
