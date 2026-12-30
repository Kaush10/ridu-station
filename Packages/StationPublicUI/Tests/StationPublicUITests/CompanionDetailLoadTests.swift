import Foundation
import StationCore
import Synchronization
import Testing
@testable import StationPublicUI

@Suite(.timeLimit(.minutes(1)))
struct CompanionDetailLoadTests {
    @Test func cancellingOneStickerReaderKeepsTheOtherLoading() async throws {
        let fixture = try Fixture()
        defer { fixture.close() }
        var pending = fixture.requests.makeAsyncIterator()
        let first = Task.immediate { await fixture.station.loadRiduStroll() }
        let request = try #require(await pending.next(isolation: #isolation))
        let second = Task.immediate { await fixture.station.loadRiduStroll() }
        second.cancel()
        await second.value
        #expect(fixture.station.inputs.companion.isLoadingRiduStroll)
        request.failOffline()
        await first.value
        #expect(!fixture.station.inputs.companion.isLoadingRiduStroll)
    }

    @Test(arguments: [Resource.engine, .disc, .boss])
    func aReplacementReaderWaitsForDetailsAfterTheFirstReaderIsCancelled(_ resource: Resource) async throws {
        let fixture = try Fixture()
        defer { fixture.close() }
        var pending = fixture.requests.makeAsyncIterator()
        let first = Task.immediate { await resource.load(fixture.station) }
        let request = try #require(await pending.next(isolation: #isolation))
        #expect(resource.isLoading(in: fixture.station))
        #expect(!resource.hasDetail(in: fixture.station))

        var replacementSawDetail: Bool?
        let replacement = Task.immediate {
            await resource.load(fixture.station)
            replacementSawDetail = resource.hasDetail(in: fixture.station)
        }
        #expect(replacementSawDetail == nil)
        first.cancel()
        try request.succeed()
        await replacement.value
        await first.value

        #expect(replacementSawDetail == true)
        #expect(!resource.isLoading(in: fixture.station))
    }

    @Test(arguments: [Resource.engine, .disc, .boss])
    func offlineReadFinishesAndRetryWaitsForFreshDetail(_ resource: Resource) async throws {
        let fixture = try Fixture()
        defer { fixture.close() }
        var pending = fixture.requests.makeAsyncIterator()
        let first = Task.immediate { await resource.load(fixture.station) }
        let offline = try #require(await pending.next(isolation: #isolation))
        offline.failOffline()
        await first.value

        #expect(!resource.hasDetail(in: fixture.station))
        #expect(!resource.isLoading(in: fixture.station))
        if resource == .boss { #expect(fixture.station.inputs.companion.isOffline) }

        let retry = Task.immediate { await resource.load(fixture.station) }
        let fresh = try #require(await pending.next(isolation: #isolation))
        #expect(resource.isLoading(in: fixture.station))
        try fresh.succeed()
        await retry.value

        #expect(resource.hasDetail(in: fixture.station))
        #expect(!resource.isLoading(in: fixture.station))
        #expect(!fixture.station.inputs.companion.isOffline)
    }

    @Test func differentKeysCanFinishIndependently() async throws {
        let fixture = try Fixture()
        defer { fixture.close() }
        var pending = fixture.requests.makeAsyncIterator()
        let boss = Task.immediate { await Resource.boss.load(fixture.station) }
        let butcher = try #require(await pending.next(isolation: #isolation))
        let otherBoss = Task.immediate { await Resource.otherBoss.load(fixture.station) }
        let sentinel = try #require(await pending.next(isolation: #isolation))

        try sentinel.succeed()
        await otherBoss.value
        #expect(Resource.otherBoss.hasDetail(in: fixture.station))
        #expect(!Resource.otherBoss.isLoading(in: fixture.station))
        #expect(Resource.boss.isLoading(in: fixture.station))
        #expect(!Resource.boss.hasDetail(in: fixture.station))

        try butcher.succeed()
        await boss.value
        #expect(Resource.boss.hasDetail(in: fixture.station))
        #expect(!Resource.boss.isLoading(in: fixture.station))
    }

    @Test func accountChangeReleasesOldLoadWithoutClearingTheNewOne() async throws {
        let fixture = try Fixture()
        defer { fixture.close() }
        await fixture.station.openArchiveIfNeeded()
        var pending = fixture.requests.makeAsyncIterator()
        let oldAccount = Task.immediate { await Resource.boss.load(fixture.station) }
        _ = try #require(await pending.next(isolation: #isolation))
        try #require(await fixture.station.signOut())
        #expect(!Resource.boss.isLoading(in: fixture.station))

        let newAccount = Task.immediate { await Resource.boss.load(fixture.station) }
        let current = try #require(await pending.next(isolation: #isolation))
        await oldAccount.value
        #expect(Resource.boss.isLoading(in: fixture.station))
        #expect(!Resource.boss.hasDetail(in: fixture.station))
        #expect(!fixture.station.inputs.companion.isOffline)

        try current.succeed()
        await newAccount.value
        #expect(Resource.boss.hasDetail(in: fixture.station))
        #expect(!Resource.boss.isLoading(in: fixture.station))
    }

    enum Resource: Sendable {
        case engine, disc, boss, otherBoss

        private var bossName: String { self == .boss ? "Dead End Butcher" : "Clockwork Sentinel" }

        func load(_ station: PublicStation) async {
            switch self {
            case .engine: await station.loadWEngine(id: 14137, name: "Qingming Birdcage")
            case .disc: await station.loadDriveDisc(id: 32700, name: "Branch & Blade Song")
            case .boss, .otherBoss: await station.loadBossIntel(named: bossName)
            }
        }

        func isLoading(in station: PublicStation) -> Bool {
            let state = station.inputs.companion
            return switch self {
            case .engine: state.loadingWEngineKeys.contains("id:14137")
            case .disc: state.loadingDriveDiscKeys.contains("id:32700")
            case .boss, .otherBoss: state.loadingBossKeys.contains(CodexKey.normalize(bossName))
            }
        }

        func hasDetail(in station: PublicStation) -> Bool {
            let state = station.inputs.companion
            return switch self {
            case .engine: state.wEngine(id: 14137, name: "Qingming Birdcage")?.baseATK?.upperBound == 743
            case .disc: state.driveDisc(id: 32700, name: "Branch & Blade Song")?.savedAt != nil
            case .boss, .otherBoss: state.bossIntel(named: bossName)?.name == bossName
            }
        }
    }

    private struct Fixture {
        let station: PublicStation
        let requests: AsyncStream<HeldCompanionRequest.Reply>
        private let continuation: AsyncStream<HeldCompanionRequest.Reply>.Continuation
        private let session: URLSession
        private let identifier = UUID().uuidString

        init() throws {
            let base = try PublicFixture.services(for: .codex)
            let configuration = base.session.configuration
            var headers = configuration.httpAdditionalHeaders ?? [:]
            headers[HeldCompanionRequest.header] = identifier
            configuration.httpAdditionalHeaders = headers
            configuration.protocolClasses = [HeldCompanionRequest.self, PublicFixtureProtocol.self]
            configuration.timeoutIntervalForRequest = 10
            (requests, continuation) = AsyncStream.makeStream()
            let channel = continuation
            HeldCompanionRequest.listeners.withLock { [identifier] in $0[identifier] = channel }
            session = URLSession(configuration: configuration)
            station = PublicStation(services: PublicServices(
                storeFolder: base.storeFolder, vault: base.vault, session: session, now: base.now,
                eventsFeed: base.eventsFeed, bannersAPI: base.bannersAPI, catalogURL: base.catalogURL,
                fallbackRegion: base.fallbackRegion, loadGate: base.loadGate, saveGate: base.saveGate,
                remoteArt: false, notifier: base.notifier, loadNotify: base.loadNotify, saveNotify: base.saveNotify,
                webPages: base.webPages, cloudKit: .noEntitlement))
        }

        func close() {
            HeldCompanionRequest.listeners.withLock { _ = $0.removeValue(forKey: identifier) }
            continuation.finish()
            session.invalidateAndCancel()
        }
    }
}

private nonisolated final class HeldCompanionRequest: URLProtocol, @unchecked Sendable {
    struct Reply: Sendable {
        let request: HeldCompanionRequest

        func failOffline() {
            request.client?.urlProtocol(request, didFailWithError: URLError(.notConnectedToInternet))
        }

        func succeed() throws {
            let url = try #require(request.request.url)
            guard case let .data(data) = PublicFixture.codexWikiReply(for: url) else {
                throw URLError(.resourceUnavailable)
            }
            let response = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil))
            request.client?.urlProtocol(request, didReceive: response, cacheStoragePolicy: .notAllowed)
            request.client?.urlProtocol(request, didLoad: data)
            request.client?.urlProtocolDidFinishLoading(request)
        }
    }

    static let header = "X-Held-Companion-Request"
    static let listeners = Mutex<[String: AsyncStream<Reply>.Continuation]>([:])

    override class func canInit(with request: URLRequest) -> Bool {
        request.value(forHTTPHeaderField: header) != nil
            && (request.url?.query()?.contains("prop=revisions") == true || request.url?.path() == RiduStrollClient.catalogURL.path())
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let id = request.value(forHTTPHeaderField: Self.header) ?? ""
        Self.listeners.withLock { $0[id] }?.yield(Reply(request: self))
    }

    override func stopLoading() {}
}
