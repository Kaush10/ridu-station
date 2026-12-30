import Foundation
import Synchronization
import Testing
@testable import StationCore

final class ControlledServer: Sendable {
    static let header = "X-Controlled-Server"

    private struct Pending: @unchecked Sendable {
        let proto: ControlledURLProtocol
        let request: RecordedRequest
    }

    private struct ThresholdWaiter: Sendable {
        let target: Int
        let continuation: CheckedContinuation<Void, Never>
    }

    private struct State {
        var requests: [RecordedRequest] = []
        var pending: [ObjectIdentifier: Pending] = [:]
        var stopCount = 0
        var handler: (@Sendable (RecordedRequest) -> StubReply?)?
        var pendingWaiters: [ThresholdWaiter] = []
        var stopWaiters: [ThresholdWaiter] = []
    }

    let session: URLSession
    private let id = UUID().uuidString
    private let state = Mutex(State())

    init(handler: (@Sendable (RecordedRequest) -> StubReply?)? = nil) {
        state.withLock { $0.handler = handler }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [ControlledURLProtocol.self]
        config.httpAdditionalHeaders = [Self.header: id]
        session = URLSession(configuration: config)
        ControlledURLProtocol.servers.withLock { $0[id] = self }
    }

    func setHandler(_ handler: @escaping @Sendable (RecordedRequest) -> StubReply?) {
        state.withLock { $0.handler = handler }
    }

    func unregister() {
        let (remaining, waiters) = state.withLock { current -> ([Pending], [CheckedContinuation<Void, Never>]) in
            let copy = Array(current.pending.values)
            current.pending.removeAll()
            let pendingContinuations = (current.pendingWaiters + current.stopWaiters).map(\.continuation)
            current.pendingWaiters.removeAll()
            current.stopWaiters.removeAll()
            return (copy, pendingContinuations)
        }
        for item in remaining {
            item.proto.deliver(.failure(.cancelled))
        }
        for continuation in waiters {
            continuation.resume()
        }
        ControlledURLProtocol.servers.withLock { _ = $0.removeValue(forKey: id) }
    }

    var requests: [RecordedRequest] { state.withLock { $0.requests } }
    var pendingCount: Int { state.withLock { $0.pending.count } }
    var stopCount: Int { state.withLock { $0.stopCount } }

    func waitForPending(_ count: Int) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let ready = state.withLock { current -> Bool in
                if current.pending.count >= count {
                    return true
                }
                current.pendingWaiters.append(ThresholdWaiter(target: count, continuation: continuation))
                return false
            }
            if ready {
                continuation.resume()
            }
        }
    }

    func waitForStops(_ count: Int) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let ready = state.withLock { current -> Bool in
                if current.stopCount >= count {
                    return true
                }
                current.stopWaiters.append(ThresholdWaiter(target: count, continuation: continuation))
                return false
            }
            if ready {
                continuation.resume()
            }
        }
    }

    func releaseAll(using handler: @escaping @Sendable (RecordedRequest) -> StubReply) {
        let items = state.withLock { current -> [Pending] in
            current.handler = { request in handler(request) }
            let copy = Array(current.pending.values)
            current.pending.removeAll()
            return copy
        }
        for item in items {
            item.proto.deliver(handler(item.request))
        }
    }

    fileprivate func start(_ proto: ControlledURLProtocol, request: RecordedRequest) {
        let (reply, toResume) = state.withLock { current -> (StubReply?, [CheckedContinuation<Void, Never>]) in
            current.requests.append(request)
            if let handler = current.handler, let immediate = handler(request) {
                return (immediate, [])
            }
            if proto.isFinished {
                current.stopCount += 1
                return (nil, Self.popReady(&current.stopWaiters, reached: current.stopCount))
            }
            current.pending[ObjectIdentifier(proto)] = Pending(proto: proto, request: request)
            return (nil, Self.popReady(&current.pendingWaiters, reached: current.pending.count))
        }
        for continuation in toResume {
            continuation.resume()
        }
        if let reply {
            proto.deliver(reply)
        }
    }

    fileprivate func stop(_ proto: ControlledURLProtocol) {
        let toResume = state.withLock { current -> [CheckedContinuation<Void, Never>] in
            guard current.pending.removeValue(forKey: ObjectIdentifier(proto)) != nil else { return [] }
            current.stopCount += 1
            return Self.popReady(&current.stopWaiters, reached: current.stopCount)
        }
        for continuation in toResume {
            continuation.resume()
        }
    }

    private static func popReady(_ waiters: inout [ThresholdWaiter], reached count: Int) -> [CheckedContinuation<Void, Never>] {
        var ready: [CheckedContinuation<Void, Never>] = []
        var remaining: [ThresholdWaiter] = []
        for waiter in waiters {
            if count >= waiter.target {
                ready.append(waiter.continuation)
            } else {
                remaining.append(waiter)
            }
        }
        waiters = remaining
        return ready
    }
}

private final class ControlledURLProtocol: URLProtocol, @unchecked Sendable {
    static let servers = Mutex<[String: ControlledServer]>([:])
    private let finished = Mutex(false)

    var isFinished: Bool { finished.withLock { $0 } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else {
            deliver(.failure(.badURL))
            return
        }
        let serverID = request.value(forHTTPHeaderField: ControlledServer.header) ?? ""
        guard let server = Self.servers.withLock({ $0[serverID] }) else {
            deliver(.failure(.unsupportedURL))
            return
        }
        let recorded = RecordedRequest(
            method: request.httpMethod ?? "GET",
            url: url,
            headers: request.allHTTPHeaderFields ?? [:],
            body: bodyData()
        )
        server.start(self, request: recorded)
    }

    override func stopLoading() {
        let shouldNotify = finished.withLock { done -> Bool in
            if done { return false }
            done = true
            return true
        }
        guard shouldNotify else { return }
        let serverID = request.value(forHTTPHeaderField: ControlledServer.header) ?? ""
        if let server = Self.servers.withLock({ $0[serverID] }) {
            server.stop(self)
        }
    }

    func deliver(_ reply: StubReply) {
        let shouldDeliver = finished.withLock { done -> Bool in
            if done { return false }
            done = true
            return true
        }
        guard shouldDeliver, let url = request.url else { return }
        switch reply {
        case .json(let status, let data, let headers):
            let response = HTTPURLResponse(
                url: url, statusCode: status, httpVersion: "HTTP/1.1",
                headerFields: headers.merging(["Content-Type": "application/json"]) { first, _ in first }
            )!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        case .failure(let code):
            client?.urlProtocol(self, didFailWithError: URLError(code))
        case .redirect(let target):
            guard let targetURL = URL(string: target) else {
                client?.urlProtocol(self, didFailWithError: URLError(.badURL))
                return
            }
            var next = request
            next.url = targetURL
            let response = HTTPURLResponse(url: url, statusCode: 302, httpVersion: "HTTP/1.1",
                                           headerFields: ["Location": target])!
            client?.urlProtocol(self, wasRedirectedTo: next, redirectResponse: response)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocolDidFinishLoading(self)
        }
    }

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

struct CompanionClientsHardeningTests {
    private let start = Date(timeIntervalSince1970: 1_796_400_000)

    // MARK: - HoYoWikiArtwork

    @Test func hoyoWikiGallerySkipsMalformedComponentAndUsesLaterValidComponent() async throws {
        let directory = EnkaFixtures.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let goodURL = "https://act-upload.hoyoverse.com/recovered-disc.gif"
        let validGallery = try JSONEncoder().encode([
            "list": [["key": "Interface Animation", "img": goodURL]],
        ])
        let page = try JSONSerialization.data(withJSONObject: [
            "retcode": 0,
            "data": [
                "page": [
                    "modules": [
                        [
                            "components": [
                                ["component_id": "gallery_character", "data": "{malformed json"],
                                ["component_id": "gallery_character", "data": #"{"unexpected":123}"#],
                                ["component_id": "gallery_character", "data": String(decoding: validGallery, as: UTF8.self)],
                            ],
                        ],
                    ],
                ],
            ],
        ])
        let server = StubServer { request in
            switch request.url.lastPathComponent {
            case "get_entry_page_list":
                .json(#"{"retcode":0,"data":{"total":1,"list":[{"entry_page_id":"782","name":"Test Engine"}]}}"#)
            case "entry_page" where request.query("entry_page_id") == "782":
                .json(200, page)
            default:
                .failure(.resourceUnavailable)
            }
        }
        let wiki = HoYoWikiArtwork(session: server.session, directory: directory, retryPolicy: .none, now: { start })
        let resolved = try await wiki.interfaceAnimation(named: "Test Engine")
        #expect(resolved?.absoluteString == goodURL)
    }

    @Test func aMalformedGalleryDoesNotCacheAMissingDiscForAWeek() async throws {
        let folder = TemporaryFolder()
        let repaired = Mutex(false)
        let image = "https://act-upload.hoyoverse.com/disc.gif"
        let gallery = #"{"list":[{"key":"Interface Animation","img":"\#(image)"}]}"#
        func page(_ data: String) throws -> Data {
            let components = [["component_id": "gallery_character", "data": data]]
            return try JSONSerialization.data(withJSONObject: [
                "retcode": 0, "data": ["page": ["modules": [["components": components]]]],
            ])
        }
        let broken = try page("{"), valid = try page(gallery)
        let server = StubServer { request in
            if request.url.lastPathComponent == "get_entry_page_list" {
                return .json(#"{"retcode":0,"data":{"total":1,"list":[{"entry_page_id":"782","name":"Test Engine"}]}}"#)
            }
            return .json(200, repaired.withLock { $0 } ? valid : broken)
        }
        let wiki = HoYoWikiArtwork(session: server.session, directory: folder.url, negativeCacheTTL: 0)
        await #expect(throws: CompanionAssetError.invalidPayload) { try await wiki.interfaceAnimation(named: "Test Engine") }
        repaired.withLock { $0 = true }
        #expect(try await wiki.interfaceAnimation(named: "Test Engine")?.absoluteString == image)
    }

    @Test func hoyoWikiRejectsEmptyEngineListWithoutCachingEmptyDictionary() async throws {
        let directory = EnkaFixtures.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let goodURL = "https://act-upload.hoyoverse.com/valid-disc.gif"
        let validGallery = try JSONEncoder().encode([
            "list": [["key": "Interface Animation", "img": goodURL]],
        ])
        let page = try JSONSerialization.data(withJSONObject: [
            "retcode": 0,
            "data": [
                "page": [
                    "modules": [
                        [
                            "components": [
                                ["component_id": "gallery_character", "data": String(decoding: validGallery, as: UTF8.self)],
                            ],
                        ],
                    ],
                ],
            ],
        ])
        let returnValid = Mutex(false)
        let server = StubServer { request in
            switch request.url.lastPathComponent {
            case "get_entry_page_list":
                if returnValid.withLock({ $0 }) {
                    return .json(#"{"retcode":0,"data":{"total":1,"list":[{"entry_page_id":"782","name":"Test Engine"}]}}"#)
                }
                return .json(#"{"retcode":0,"data":{"total":0,"list":[]}}"#)
            case "entry_page":
                return .json(200, page)
            default:
                return .failure(.resourceUnavailable)
            }
        }
        let wiki = HoYoWikiArtwork(
            session: server.session,
            directory: directory,
            retryPolicy: .none,
            negativeCacheTTL: 0,
            now: { start }
        )
        await #expect(throws: URLError.self) {
            _ = try await wiki.interfaceAnimation(named: "Test Engine")
        }

        returnValid.withLock { $0 = true }
        let recovered = try await wiki.interfaceAnimation(named: "Test Engine")
        #expect(recovered?.absoluteString == goodURL)
    }

    @Test func hoyoWikiPaginationChecksCancellationBetweenPages() async throws {
        let directory = EnkaFixtures.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let page1Items = (1...50).map { ["entry_page_id": "\($0)", "name": "Engine \($0)"] }
        let page1Data = try JSONSerialization.data(withJSONObject: [
            "retcode": 0,
            "data": ["total": 100, "list": page1Items],
        ])
        let server = ControlledServer()
        defer { server.unregister() }

        let pageCalls = Mutex(0)
        server.setHandler { request in
            if request.url.lastPathComponent == "get_entry_page_list" {
                let call = pageCalls.withLock { count -> Int in
                    count += 1
                    return count
                }
                if call == 1 {
                    return .json(200, page1Data)
                }
                return nil
            }
            return .failure(.resourceUnavailable)
        }

        let wiki = HoYoWikiArtwork(session: server.session, directory: directory, retryPolicy: .none, now: { start })
        let task = Task { try await wiki.interfaceAnimation(named: "Engine 1") }
        await server.waitForPending(1)

        task.cancel()
        await #expect(throws: CancellationError.self) {
            _ = try await task.value
        }
        await server.waitForStops(1)
        #expect(pageCalls.withLock { $0 } == 2)

        // Pre-cancelled task makes zero pagination requests.
        let preCancelledDirectory = EnkaFixtures.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: preCancelledDirectory) }
        let preCancelledServer = StubServer { _ in .json(200, page1Data) }
        let preCancelledWiki = HoYoWikiArtwork(
            session: preCancelledServer.session,
            directory: preCancelledDirectory,
            retryPolicy: .none,
            now: { start }
        )
        let gate = AsyncStream<Void>.makeStream()
        let preCancelled = Task {
            for await _ in gate.stream {}
            return try await preCancelledWiki.interfaceAnimation(named: "Engine 1")
        }
        preCancelled.cancel()
        gate.continuation.finish()
        await #expect(throws: CancellationError.self) {
            _ = try await preCancelled.value
        }
        #expect(preCancelledServer.requests.isEmpty)
    }

    // MARK: - GearCodexClient

    @Test func gearCodexRefreshIdentityPreCancelledMakesNoRequestsAndUsesDefaultMediaWikiURL() async throws {
        let cache = EnkaFixtures.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: cache) }
        let server = StubServer { _ in
            .json(#"{"query":{"categorymembers":[{"title":"Fixture Engine"}]}}"#)
        }
        let codex = GearCodexClient(cacheDirectory: cache, session: server.session)

        let gate = AsyncStream<Void>.makeStream()
        let cancelled = Task {
            for await _ in gate.stream {}
            await codex.refreshIdentity()
        }
        cancelled.cancel()
        gate.continuation.finish()
        await cancelled.value
        #expect(server.requests.isEmpty)

        let titles = try await codex.wikiTitles(for: .wEngines)
        #expect(titles == ["Fixture Engine"])
        #expect(server.requests.first?.url.host() == MediaWikiClient.apiURL.host())
        #expect(server.requests.first?.url.path() == MediaWikiClient.apiURL.path())
    }

    // MARK: - DeadlyAssaultCycleClient

    @Test func deadlyAssaultCountdownHandlesExtremeDatesWithoutTrapping() {
        let epoch = Date(timeIntervalSince1970: 0)
        let distantFuture = DeadlyAssaultCycleBrief.countdown(endingAt: .distantFuture, at: epoch, region: .asia)
        #expect(distantFuture.hasPrefix("ENDS "))

        let extreme = DeadlyAssaultCycleBrief.countdown(
            endingAt: Date(timeIntervalSince1970: 1e30),
            at: epoch,
            region: .america
        )
        #expect(extreme.hasPrefix("ENDS "))
        #expect(extreme.contains("D "))

        let ended = DeadlyAssaultCycleBrief.countdown(endingAt: epoch, at: epoch.addingTimeInterval(60), region: .europe)
        #expect(ended.hasPrefix("ENDED "))

        let short = DeadlyAssaultCycleBrief.countdown(
            endingAt: epoch.addingTimeInterval(2 * 3_600 + 15 * 60),
            at: epoch,
            region: .asia
        )
        #expect(short.hasSuffix("2H 15M"))
    }

    @Test func encounterWikiEarliestCycleStartAvoidsSignedIntOverflow() throws {
        let maxEpoch = EncounterWikiMarkup.earliestCycleStartEpoch(for: GameDay(index: Int.max))
        #expect(maxEpoch.isFinite)
        #expect(maxEpoch > 0)

        let minEpoch = EncounterWikiMarkup.earliestCycleStartEpoch(for: GameDay(index: Int.min))
        #expect(minEpoch.isFinite)
        #expect(minEpoch < 0)

        let day = try #require(GameDay("2026-11-20"))
        #expect(EncounterWikiMarkup.earliestCycleStartEpoch(for: day) == Double(day.index) * 86_400 - 14 * 3_600)
    }

    @Test func deadlyAssaultBuffIconFailureFallsBackGracefullyWhenNotCancelled() async throws {
        let directory = EnkaFixtures.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let markup = """
        {{Event Infobox
        |time_start=2026-11-20 04:00:00
        |time_end=2026-12-02 04:00:00
        }}
        ==Buffs==
        {| class="wikitable"
        |-
        | {{Icon|Deadly Assault Buff (ATK)|45}} || Last Stand ||
        * Restore 2 Energy.
        |}
        ==Challenges==
        ===Trial Mode===
        {{Deadly Assault Stage|enemy=Clockwork Sentinel|enemylv=70|mechanics1=Test mechanic.}}
        """
        let server = StubServer { request in
            if request.query("prop") == "imageinfo" {
                return .failure(.notConnectedToInternet)
            }
            return Self.wikiArticle(title: "Deadly Assault/2026-11-20", markup: markup)
        }
        let client = DeadlyAssaultCycleClient(session: server.session, cacheDirectory: directory)
        let cycle = try await client.cycle(id: "2026-11-20")
        #expect(cycle.selectableBuffs.count == 1)
        #expect(cycle.selectableBuffs.first?.name == "Last Stand")
        #expect(cycle.selectableBuffs.first?.iconURL == nil)
    }

    // MARK: - ShiyuCycleClient

    @Test func shiyuSortsRoomsByNumberAndParsesSRankObjectiveAfterPrecedingTemplates() async throws {
        let directory = EnkaFixtures.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let markup = """
        {{Event Infobox
        |time_start=2026-11-27 04:00:00
        |time_end=2026-12-11 03:59:59
        }}
        ==First Frontier==
        ===Objectives===
        <!-- {{Icon|Objective Rank S}} - Ignored comment objective -->
        * {{Color|Gold|S-Rank}} {{Icon|Star}} Prefix {{Icon|Objective Rank S|size={{Small|24}}}} - '''Clear within 300 seconds'''
        ===Room 4===
        {{Challenge Stage Table|node=Room 4|eWeak=Fire|eRes=Ice|w1=Enemy D}}
        ===Room 1===
        {{Challenge Stage Table|node=Room 1|eWeak=Ether|eRes=Physical|w1=Enemy A}}
        ===Room 3===
        {{Challenge Stage Table|node=Room 3|eWeak=Wind|eRes=Fire|w1=Enemy C}}
        ===Room 2===
        {{Challenge Stage Table|node=Room 2|eWeak=Ice|eRes=Electric|w1=Enemy B}}
        """
        let server = StubServer { _ in
            Self.wikiArticle(title: "Shiyu Defense/Critical Node/2026-11-27", markup: markup)
        }
        let client = ShiyuCycleClient(session: server.session, cacheDirectory: directory)
        let cycle = try await client.cycle(id: "2026-11-27")
        let stage = try #require(cycle.stages.first)

        #expect(stage.rooms.map(\.number) == [1, 2, 3, 4])
        #expect(stage.rooms.map(\.encounter.enemyNames) == [["Enemy A"], ["Enemy B"], ["Enemy C"], ["Enemy D"]])
        #expect(stage.targetSRankCondition?.text == "Clear within 300 seconds")
        #expect(stage.targetSRankTimeSeconds == 300)
    }

    @Test func shiyuPropagatesCancellationDuringCurrentCycleAndAffinityLookup() async throws {
        let directory = EnkaFixtures.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let server = ControlledServer()
        defer { server.unregister() }

        let cycleMarkup = """
        {{Event Infobox
        |time_start=2026-11-27 04:00:00
        |time_end=2026-12-11 03:59:59
        }}
        ===First Frontier===
        {{Shiyu Defense Stage|enemylv=50|t1w1=Patrolboo}}
        """
        server.setHandler { request in
            if request.query("titles") == "Patrolboo" {
                return nil
            }
            return Self.wikiArticle(title: "Shiyu Defense/Critical Node/2026-11-27", markup: cycleMarkup)
        }

        let client = ShiyuCycleClient(session: server.session, cacheDirectory: directory)
        let task = Task { try await client.cycle(id: "2026-11-27") }
        await server.waitForPending(1)

        task.cancel()
        await #expect(throws: CancellationError.self) {
            _ = try await task.value
        }
        await server.waitForStops(1)
        #expect(server.stopCount >= 1)

        // Pre-cancelled currentCycle and recentCycles loops stop without network fetches.
        let rotationServer = StubServer { _ in
            .json(#"{"query":{"categorymembers":[{"title":"Shiyu Defense/Critical Node/2026-11-27"}]}}"#)
        }
        let shiyuDirectory = EnkaFixtures.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: shiyuDirectory) }
        let shiyu = ShiyuCycleClient(session: rotationServer.session, cacheDirectory: shiyuDirectory)
        let gate = AsyncStream<Void>.makeStream()
        let cancelledCurrent = Task {
            for await _ in gate.stream {}
            return try await shiyu.currentCycle()
        }
        cancelledCurrent.cancel()
        gate.continuation.finish()
        await #expect(throws: CancellationError.self) {
            _ = try await cancelledCurrent.value
        }
        #expect(rotationServer.requests.isEmpty)
    }

    @Test func deadlyAssaultCurrentCycleRespectsCancellation() async throws {
        let directory = EnkaFixtures.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let server = StubServer { _ in
            .json(#"{"query":{"categorymembers":[{"title":"Deadly Assault/2026-11-20"}]}}"#)
        }
        let client = DeadlyAssaultCycleClient(session: server.session, cacheDirectory: directory)
        let gate = AsyncStream<Void>.makeStream()
        let cancelled = Task {
            for await _ in gate.stream {}
            return try await client.currentCycle()
        }
        cancelled.cancel()
        gate.continuation.finish()
        await #expect(throws: CancellationError.self) {
            _ = try await cancelled.value
        }
        #expect(server.requests.isEmpty)
    }

    // MARK: - RiduStrollClient

    @Test func riduStrollRejectsEmptyCursorWithoutWastedSecondFetch() async throws {
        let directory = EnkaFixtures.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let emptyCursorServer = StubServer { _ in
            .json(#"{"retcode":0,"data":{"list":[],"is_last":false,"last_id":""}}"#)
        }
        let client = RiduStrollClient(
            cacheDirectory: directory,
            session: emptyCursorServer.session,
            url: RiduStrollClient.catalogURL,
            retryPolicy: .none,
            negativeCacheTTL: 0,
            now: { start }
        )
        await #expect(throws: CatalogError.malformed) {
            _ = try await client.catalog()
        }
        #expect(emptyCursorServer.requests.count == 1)

        let whitespaceDirectory = EnkaFixtures.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: whitespaceDirectory) }
        let whitespaceCursorServer = StubServer { _ in
            .json(#"{"retcode":0,"data":{"list":[],"is_last":false,"last_id":"   "}}"#)
        }
        let whitespaceClient = RiduStrollClient(
            cacheDirectory: whitespaceDirectory,
            session: whitespaceCursorServer.session,
            url: RiduStrollClient.catalogURL,
            retryPolicy: .none,
            negativeCacheTTL: 0,
            now: { start }
        )
        await #expect(throws: CatalogError.malformed) {
            _ = try await whitespaceClient.catalog()
        }
        #expect(whitespaceCursorServer.requests.count == 1)
    }

    @Test func riduStrollStripsExistingManagedQueryItemsWithoutDroppingCustomParams() async throws {
        let directory = EnkaFixtures.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let customBase = try #require(
            URL(string: "https://bbs-api-os.hoyolab.com/community/pendant/wapi/pendant/list?foo=bar&type=99&gids=1&page_size=5&last_id=stale")
        )
        let server = StubServer { request in
            switch request.query("last_id") {
            case nil:
                .json("""
                {"retcode":0,"data":{"list":[{"id":"8","title":"Ridu Stroll Pack 8","details":[
                  {"id":"81","url":"https://art.example/81.png","sort":1}]}],"is_last":false,"last_id":"99"}}
                """)
            case "99":
                .json("""
                {"retcode":0,"data":{"list":[{"id":"9","title":"Ridu Stroll Pack 9","details":[
                  {"id":"91","url":"https://art.example/91.png","sort":1}]}],"is_last":true,"last_id":"0"}}
                """)
            default:
                .failure(.unsupportedURL)
            }
        }
        let client = RiduStrollClient(cacheDirectory: directory, session: server.session, url: customBase, now: { start })
        let catalog = try await client.catalog()
        #expect(catalog.packs.map(\.id) == ["8", "9"])
        #expect(server.requests.count == 2)

        for (index, request) in server.requests.enumerated() {
            let items = try #require(URLComponents(url: request.url, resolvingAgainstBaseURL: false)?.queryItems)
            #expect(items.filter { $0.name == "foo" }.map(\.value) == ["bar"])
            #expect(items.filter { $0.name == "type" }.map(\.value) == ["3"])
            #expect(items.filter { $0.name == "gids" }.map(\.value) == ["8"])
            #expect(items.filter { $0.name == "page_size" }.map(\.value) == ["100"])
            if index == 0 {
                #expect(items.filter { $0.name == "last_id" }.isEmpty)
            } else {
                #expect(items.filter { $0.name == "last_id" }.map(\.value) == ["99"])
            }
        }
    }

    // MARK: - EventArtworkClient

    @Test func eventArtworkRespectsCancellationWithoutFallbackPollutionOrNegativeCaching() async throws {
        let directory = EnkaFixtures.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let server = ControlledServer()
        defer { server.unregister() }

        let gif = try #require(URL(string: "https://art.example/cover.gif"))
        let fallback = try #require(URL(string: "https://art.example/fallback.png"))
        let window = try #require(EventWindow(start: .instant(start), end: .instant(start.addingTimeInterval(3_600))))
        let event = GameEvent(id: "cancel-ev", name: "Cancel Event", kind: .other, window: window,
                              rewards: [], summary: "", cover: gif)

        let events = EventArtworkClient(cacheDirectory: directory, session: server.session, now: { start })

        // Pre-cancelled candidates returns known only without network work or fallback.
        let gate = AsyncStream<Void>.makeStream()
        let preCancelled = Task {
            for await _ in gate.stream {}
            return await events.candidates(for: event, fallback: fallback)
        }
        preCancelled.cancel()
        gate.continuation.finish()
        let preCancelledResult = await preCancelled.value
        #expect(preCancelledResult == [gif])
        #expect(server.requests.isEmpty)

        // Mid-flight cancellation returns known without fallback and does not poison cache.
        let inFlight = Task { await events.candidates(for: event, fallback: fallback) }
        await server.waitForPending(1)
        inFlight.cancel()
        let cancelledResult = await inFlight.value
        #expect(cancelledResult == [gif])
        await server.waitForStops(1)

        // Subsequent non-cancelled call succeeds and discovers the static wiki still.
        server.releaseAll { request in
            if request.query("prop") == "imageinfo" {
                return .json(#"{"query":{"pages":{"1":{"title":"File:Still.png","imageinfo":[{"url":"https://art.example/still.png"}]}}}}"#)
            }
            return Self.wikiArticle(title: "Cancel Event", markup: "{{Event Infobox|image=Still.png}}")
        }
        let recovered = await events.candidates(for: event, fallback: fallback)
        #expect(recovered.map(\.absoluteString) == [
            "https://art.example/still.png",
            gif.absoluteString,
            fallback.absoluteString,
        ])
        #expect(server.requests.first?.url.host() == MediaWikiClient.apiURL.host())
    }

    @Test func eventArtworkLoadCoverThrowsCancellationErrorWhenCancelled() async throws {
        let directory = EnkaFixtures.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let server = ControlledServer()
        defer { server.unregister() }

        let window = try #require(EventWindow(start: .instant(start), end: .instant(start.addingTimeInterval(3_600))))
        let event = GameEvent(id: "empty-cancel", name: "Empty Cancel", kind: .other, window: window,
                              rewards: [], summary: "", cover: nil)
        let events = EventArtworkClient(cacheDirectory: directory, session: server.session, now: { start })

        let task = Task { try await events.loadCover(for: event) }
        await server.waitForPending(1)
        task.cancel()
        await #expect(throws: CancellationError.self) {
            _ = try await task.value
        }
        await server.waitForStops(1)
    }

    private static func wikiArticle(title: String, markup: String) -> StubReply {
        let payload: [String: Any] = [
            "query": ["pages": [["title": title, "revisions": [["*": markup]]]]],
        ]
        return .json(200, try! JSONSerialization.data(withJSONObject: payload))
    }
}
