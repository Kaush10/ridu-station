import Foundation
import Synchronization
@testable import StationCore

final class EnkaTestClock: Sendable {
    static let start = ISO8601DateFormatter().date(from: "2026-12-04T09:41:00-05:00")!

    private let current = Mutex(EnkaTestClock.start)

    var now: Date { current.withLock { $0 } }

    func advance(seconds: TimeInterval) {
        current.withLock { $0 += seconds }
    }
}

enum EnkaFixtures {
    static let uid = GameUID(rawValue: "1000000042")!

    static func server(serving fixture: String) throws -> StubServer {
        let data = try Fixture.data("Enka/\(fixture)")
        return StubServer { _ in .json(200, data) }
    }

    static func showcase(_ fixture: String) async throws -> EnkaShowcase {
        let client = EnkaZZZClient(session: try server(serving: fixture).session, tables: .bundled,
                                   now: { EnkaTestClock.start })
        return try await client.showcase(uid: uid)
    }

    static func temporaryDirectory() -> URL {
        FileManager.default.temporaryDirectory.appending(path: "enka-tests-\(UUID().uuidString)",
                                                         directoryHint: .isDirectory)
    }
}
