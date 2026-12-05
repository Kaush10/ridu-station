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
