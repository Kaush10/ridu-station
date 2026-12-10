#if DEBUG
import Foundation
import StationCore
import Synchronization

nonisolated enum FixtureReply: Sendable {
    case file(String)
    case data(Data)
    case status(Int)
    /// Never answers, as a page HoYo is still sending: the request waits until it is cancelled.
    case hold
    case failure(URLError.Code)
    /// Fetched from the real network, for remote art a scene opts into.
    case network
    /// Answers with the reply after that many seconds, like a slow network. The loading thread stays free meanwhile.
    indirect case late(Double, FixtureReply)
}

nonisolated final class PublicFixtureProtocol: URLProtocol, @unchecked Sendable {
    static let header = "X-Public-Fixture"
    private static let routers = Mutex<[String: @Sendable (URLRequest) -> FixtureReply?]>([:])

    static func session(answering router: @escaping @Sendable (URLRequest) -> FixtureReply?) -> URLSession {
        let id = UUID().uuidString
        routers.withLock { $0[id] = router }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [PublicFixtureProtocol.self]
        configuration.httpAdditionalHeaders = [header: id]
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 3600
        return URLSession(configuration: configuration)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    private var passthrough: URLSessionDataTask?
    private var delay: Timer?

    override func startLoading() {
        let id = request.value(forHTTPHeaderField: Self.header) ?? ""
        answer(Self.routers.withLock({ $0[id] }).flatMap { $0(request) })
    }

    private func answer(_ routed: FixtureReply?) {
        if case .hold = routed { return }
        if case .late(let seconds, let reply) = routed {
            // A timer on this loading thread's run loop, so the client hears back on the thread that started loading.
            let timer = Timer(timeInterval: seconds, repeats: false) { [weak self] _ in self?.answer(reply) }
            RunLoop.current.add(timer, forMode: .common)
            delay = timer
            return
        }
        if case .network = routed {
            var live = request
            live.setValue(nil, forHTTPHeaderField: Self.header)
            passthrough = URLSession.shared.dataTask(with: live) { [weak self] data, response, error in
                guard let self else { return }
                if let response { client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed) }
                if let data { client?.urlProtocol(self, didLoad: data) }
                if let error { client?.urlProtocol(self, didFailWithError: error) } else { client?.urlProtocolDidFinishLoading(self) }
            }
            passthrough?.resume()
            return
        }
        guard let url = request.url, let reply = routed, let data = Self.data(for: reply) else {
            let code = if case .failure(let code) = routed { code } else { URLError.Code.unsupportedURL }
            client?.urlProtocol(self, didFailWithError: URLError(code))
            return
        }
        let status = if case .status(let code) = reply { code } else { 200 }
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1",
                                       headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {
        passthrough?.cancel()
        delay?.invalidate()
    }

    private static func data(for reply: FixtureReply) -> Data? {
        switch reply {
        case .data(let data): data
        case .file(let name): FixtureFiles.data(name)
        case .status: Data()
        case .hold, .failure, .network, .late: nil
        }
    }
}

nonisolated enum FixtureFiles {
    private static let directory: URL? = {
        if let hosted = Bundle.main.url(forResource: "Fixture", withExtension: nil) { return hosted }
        let testBundle = Bundle.module.bundleURL.deletingLastPathComponent()
            .appending(path: "StationPublicUI_StationPublicFixtureData.bundle", directoryHint: .isDirectory)
        return Bundle(url: testBundle)?.url(forResource: "Fixture", withExtension: nil)
    }()

    static func data(_ name: String) -> Data? {
        directory.flatMap { try? Data(contentsOf: $0.appending(path: name)) }
    }
}

nonisolated final class MemorySecretStorage: SecretStorage {
    private let secrets = Mutex<[String: Data]>([:])

    func write(_ secret: Data, account: String) throws(HoYoLABVaultError) {
        secrets.withLock { $0[account] = secret }
    }

    func read(account: String) throws(HoYoLABVaultError) -> Data? {
        secrets.withLock { $0[account] }
    }

    func remove(account: String) throws(HoYoLABVaultError) {
        _ = secrets.withLock { $0.removeValue(forKey: account) }
    }

    func accounts() throws(HoYoLABVaultError) -> [String] {
        secrets.withLock { $0.keys.sorted() }
    }
}
#endif
