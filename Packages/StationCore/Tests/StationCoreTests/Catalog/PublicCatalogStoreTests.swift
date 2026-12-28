import Foundation
import Synchronization
import Testing
@testable import StationCore

struct PublicCatalogStoreTests {
    let remoteURL = URL(string: "https://catalog.example.test/zzz/catalog.json")!

    func store() -> PublicCatalogStore {
        PublicCatalogStore(now: { CatalogSample.fixtureNow })
    }

    @Test func startsFromTheBundledCatalog() async {
        let store = store()
        #expect(await store.catalog == PublicCatalog.bundled)
        #expect(await store.origin == .bundled(fallbackFrom: nil))
        #expect(await store.catalog.agents.count == 65)
    }

    @Test func refreshReplacesTheCatalogWithAValidNewerOne() async throws {
        let server = StubServer { _ in .json(200, CatalogSample.json(agents: [CatalogSample.agent(1091, "Miyabi"),
                                                                            CatalogSample.agent(1661, "Robin")])) }
        let store = store()
        let fresh = try await store.refresh(session: server.session, from: remoteURL)
        #expect(fresh.agents.map(\.name) == ["Miyabi", "Robin"])
        #expect(await store.catalog.agents.map(\.name) == ["Miyabi", "Robin"])
        #expect(await store.origin == .live(fetchedAt: CatalogSample.fixtureNow))
        #expect(server.requests.map(\.url) == [remoteURL])
        #expect(server.requests.first?.method == "GET")
    }

    @Test(arguments: [
        (StubReply.failure(.notConnectedToInternet), CatalogError.offline),
        (.failure(.badServerResponse), .transport(.badServerResponse)),
        (.json("Service Unavailable", status: 503), .httpStatus(503)),
        (.json(#"{"schemaVersion": 1, "agents": "none"}"#), .malformed),
        (.json(200, CatalogSample.json(agents: [])), .malformed),
        (.json(200, CatalogSample.json(codes: [CatalogSample.code("  ", regions: ["prod_gf_us"])])), .malformed),
        (.json(200, CatalogSample.json(codes: [
            CatalogSample.code("GIFT", regions: ["prod_gf_us"], expires: "2026-12-")
        ])), .malformed),
        (.json(200, CatalogSample.json(schemaVersion: 7)), .unsupportedSchema(7)),
        (.json(200, CatalogSample.json(agents: [CatalogSample.agent(1011, "Anby"), CatalogSample.agent(1011, "Anby")])),
         .invalid(.duplicateAgent(AgentID(1011)))),
    ])
    func refreshKeepsTheBundledCatalogOnAnyFailure(reply: StubReply, expected: CatalogError) async {
        let server = StubServer { _ in reply }
        let store = store()
        await #expect(throws: expected) { try await store.refresh(session: server.session, from: remoteURL) }
        #expect(await store.catalog == PublicCatalog.bundled)
        #expect(await store.origin == .bundled(fallbackFrom: nil))
    }

    @Test func refreshRefusesACatalogOlderThanTheOneItHas() async {
        let server = StubServer { _ in .json(200, CatalogSample.json(generatedAt: "2026-01-01T00:00:00Z")) }
        let store = store()
        let bundledDate = PublicCatalog.bundled.generatedAt
        await #expect(throws: CatalogError.stale(remote: ISO8601DateFormatter().date(from: "2026-01-01T00:00:00Z")!,
                                                 current: bundledDate)) {
            try await store.refresh(session: server.session, from: remoteURL)
        }
        #expect(await store.catalog.generatedAt == bundledDate)
    }

    @Test func aFailedRefreshKeepsTheLastGoodRemoteCatalog() async throws {
        let replies = [StubReply.json(200, CatalogSample.json()), .failure(.notConnectedToInternet)]
        let counter = CatalogReplyCounter()
        let server = StubServer { _ in replies[counter.next()] }
        let store = store()
        try await store.refresh(session: server.session, from: remoteURL)
        await #expect(throws: CatalogError.offline) { try await store.refresh(session: server.session, from: remoteURL) }
        #expect(await store.catalog.agents.map(\.name) == ["Miyabi"])
        #expect(await store.origin == .live(fetchedAt: CatalogSample.fixtureNow))
    }

    @Test func persistsTheVerifiedBodyAndRevalidatesItAfterRelaunch() async throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "catalog.plist")
        let original = PublicCatalogStore(cacheURL: file, now: { CatalogSample.fixtureNow })
        let tag = #"W/"patch-1""#
        let server = StubServer { _ in .json(200, CatalogSample.json(), headers: ["ETag": tag]) }
        let verified = try await original.refresh(session: server.session, from: remoteURL)
        #expect(server.requests.first?.header("If-None-Match") == nil)

        let later = CatalogSample.fixtureNow.addingTimeInterval(60)
        let restored = PublicCatalogStore(cacheURL: file, now: { later })
        #expect(await restored.catalog == verified)
        #expect(await restored.origin == .live(fetchedAt: CatalogSample.fixtureNow))
        let originalBytes = try Data(contentsOf: file)
        let openReader = try FileHandle(forReadingFrom: file)
        defer { try? openReader.close() }
        let unchanged = StubServer { _ in .json("no catalog body", status: 304) }
        #expect(try await restored.refresh(session: unchanged.session, from: remoteURL) == verified)
        #expect(unchanged.requests.first?.header("If-None-Match") == tag)
        #expect(try openReader.readToEnd() == originalBytes)
        #expect(try Data(contentsOf: file) != originalBytes)

        let corrupt = StubServer { _ in .json("invalid", status: 200) }
        await #expect(throws: CatalogError.malformed) { try await restored.refresh(session: corrupt.session, from: remoteURL) }
        let reopened = PublicCatalogStore(cacheURL: file)
        #expect(await reopened.catalog == verified)
        #expect(await reopened.origin == .live(fetchedAt: later))

        let otherURL = remoteURL.appending(path: "other")
        await #expect(throws: CatalogError.httpStatus(304)) { try await reopened.refresh(session: unchanged.session, from: otherURL) }
        #expect(unchanged.requests.last?.header("If-None-Match") == nil)
    }

    @Test func corruptAndSupersededCacheFallBackToBundleWithoutAValidator() async throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "catalog.plist")
        let old = try PublicCatalog.decode(CatalogSample.json(generatedAt: "2020-01-01T00:00:00Z"))
        let store = PublicCatalogStore(catalog: old, cacheURL: file)
        let server = StubServer { _ in .json(200, CatalogSample.json(generatedAt: "2021-01-01T00:00:00Z"), headers: ["ETag": "old"]) }
        try await store.refresh(session: server.session, from: remoteURL)
        let stale = PublicCatalogStore(cacheURL: file)
        #expect(await stale.catalog == .bundled)
        let offline = StubServer { _ in .failure(.notConnectedToInternet) }
        await #expect(throws: CatalogError.offline) { try await stale.refresh(session: offline.session, from: remoteURL) }
        #expect(offline.requests.first?.header("If-None-Match") == nil)

        try Data("broken cache".utf8).write(to: file)
        let corrupt = PublicCatalogStore(cacheURL: file)
        #expect(await corrupt.origin == .bundled(fallbackFrom: nil))
        #expect(await corrupt.catalog == .bundled)
    }

    @Test func excludesCacheFileFromBackupAndSupportsMultiSourceFailover() async throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "catalog.plist")
        let mirrorURL = URL(string: "https://mirror.example.test/zzz/catalog-v1.json")!
        let server = StubServer { request in
            if request.url == PublicCatalog.defaultOTAURL {
                return .json("Primary failed", status: 500)
            }
            return .json(200, CatalogSample.json(agents: [CatalogSample.agent(1091, "Miyabi")]),
                         headers: ["ETag": #"W/"mirror-1""#])
        }
        let store = PublicCatalogStore(cacheURL: file, now: { CatalogSample.fixtureNow })
        let catalog = try await store.refresh(session: server.session, from: [PublicCatalog.defaultOTAURL, mirrorURL])
        #expect(catalog.agents.map(\.name) == ["Miyabi"])
        #expect(server.requests.map(\.url) == [PublicCatalog.defaultOTAURL, mirrorURL])
        #expect(try file.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    }

    @Test func guardsAgainstFarFutureTimestampPoisoningWhileToleratingBackwardDeviceClockSkew() async throws {
        let skewedBackClock = ISO8601DateFormatter().date(from: "2020-01-01T00:00:00Z")!
        let validFuture = CatalogSample.json(generatedAt: "2027-02-01T00:00:00Z")
        let poisonedFarFuture = CatalogSample.json(generatedAt: "2099-01-01T00:00:00Z")

        let poisonServer = StubServer { _ in .json(200, poisonedFarFuture) }
        let store = PublicCatalogStore(now: { skewedBackClock })
        await #expect(throws: CatalogError.malformed) {
            try await store.refresh(session: poisonServer.session, from: remoteURL)
        }
        #expect(await store.catalog == .bundled)

        let freshServer = StubServer { _ in .json(200, validFuture) }
        let applied = try await store.refresh(session: freshServer.session, from: remoteURL)
        #expect(applied.generatedAt == ISO8601DateFormatter().date(from: "2027-02-01T00:00:00Z"))
    }
}

final class CatalogReplyCounter: Sendable {
    private let value = Mutex(0)

    func next() -> Int {
        value.withLock { count in
            defer { count += 1 }
            return count
        }
    }
}
