import Foundation
import Testing
@testable import StationCore

struct StationStatusFeedTests {
    let iso = ISO8601DateFormatter()

    @Test func parsesStatusManifestWithForwardCompatibleDefaultsAndFiltering() throws {
        let json = Data("""
        {
          "schemaVersion": 1,
          "generatedAt": "2026-12-10T12:00:00Z",
          "minSupportedVersion": "1.2.0",
          "futureSection": {"rollout": "canary"},
          "notices": [
            {
              "id": "patch-3-5",
              "title": "Version 3.5 Live",
              "message": "New agents and banners are available.",
              "severity": "info",
              "url": "https://ridu.example.test/notes",
              "startsAt": "2026-12-01T00:00:00Z",
              "endsAt": "2027-01-01T00:00:00Z",
              "minAppVersion": "1.0.0",
              "maxAppVersion": "2.0.0",
              "extraNoticeField": 42
            },
            {
              "id": "future-severity",
              "title": "Maintenance",
              "message": "Scheduled server maintenance.",
              "severity": "maintenanceMode",
              "url": "http://insecure.example.test/ignored"
            },
            {
              "id": "broken-window",
              "title": "Inverted",
              "message": "Dropped cleanly",
              "startsAt": "2027-01-01T00:00:00Z",
              "endsAt": "2026-01-01T00:00:00Z"
            },
            {
              "missingRequiredFields": true
            }
          ],
          "featureFlags": {
            "liveBanners": true,
            "legacyImport": false,
            "futureRolloutConfig": {"percent": 50},
            "futureStringFlag": "beta"
          }
        }
        """.utf8)

        let status = try StationStatus.decode(json)
        #expect(status.schemaVersion == 1)
        #expect(status.generatedAt == iso.date(from: "2026-12-10T12:00:00Z"))
        #expect(status.minSupportedVersion == "1.2.0")
        #expect(status.requiresUpdate(appVersion: "1.1.9"))
        #expect(!status.requiresUpdate(appVersion: "1.2.0"))
        #expect(!status.requiresUpdate(appVersion: "2.0.0"))
        #expect(status.notices.count == 2)
        #expect(status.notices[0].severity == .info)
        #expect(status.notices[0].url?.absoluteString == "https://ridu.example.test/notes")
        #expect(status.notices[1].severity == .unknown)
        #expect(status.notices[1].url == nil)
        #expect(status.activeNotices(at: CatalogSample.fixtureNow, appVersion: "1.5.0").map(\.id) == [
            "patch-3-5", "future-severity",
        ])
        #expect(status.activeNotices(at: CatalogSample.fixtureNow, appVersion: "2.1.0").map(\.id) == [
            "future-severity",
        ])
        #expect(status.isEnabled("liveBanners"))
        #expect(!status.isEnabled("legacyImport", default: true))
        #expect(status.isEnabled("unknownFlag", default: true))
        #expect(status.featureFlags == ["liveBanners": true, "legacyImport": false])
    }

    @Test func rejectsUnsupportedSchemaAndFallsBackWithoutBlocking() async throws {
        let futureSchema = Data(#"{"schemaVersion": 99, "notices": [], "featureFlags": {}}"#.utf8)
        #expect(throws: CatalogError.unsupportedSchema(99)) {
            try StationStatus.decode(futureSchema)
        }

        let server = StubServer { _ in .json(200, futureSchema) }
        let client = StationStatusClient(session: server.session, now: { CatalogSample.fixtureNow })
        let feed = await client.fetch()
        #expect(feed.content == .default)
        #expect(feed.origin == .bundled(fallbackFrom: .unsupportedSchema(99)))
    }

    @Test func supportsFailoverETag304DiskCacheBackupExclusionAndRollbackGuard() async throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let cache = folder.appending(path: "status.json")
        let mirrorURL = URL(string: "https://mirror.example.test/status-v1.json")!

        let body = Data("""
        {
          "schemaVersion": 1,
          "generatedAt": "2026-12-10T00:00:00Z",
          "minSupportedVersion": "1.0.0",
          "notices": [{"id": "n1", "title": "Online", "message": "All systems operational."}],
          "featureFlags": {"otaEvents": true}
        }
        """.utf8)
        let tag = #"W/"status-1""#

        // 1. Primary 500 -> fallback mirror 200
        let failoverServer = StubServer { request in
            if request.url == StationStatusClient.defaultOTAURL {
                return .json("Primary down", status: 500)
            }
            return .json(200, body, headers: ["ETag": tag])
        }
        let first = await StationStatusClient(session: failoverServer.session, now: { CatalogSample.fixtureNow },
                                              fallbackURLs: [mirrorURL]).fetch(caching: cache)
        #expect(failoverServer.requests.map(\.url) == [StationStatusClient.defaultOTAURL, mirrorURL])
        #expect(first.origin == .live(fetchedAt: CatalogSample.fixtureNow))
        #expect(first.content.isEnabled("otaEvents"))
        #expect(try cache.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        #expect(try CatalogCache.metadataURL(for: cache).resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)

        // 2. 304 Not Modified on mirror reuses cache
        let later = CatalogSample.fixtureNow.addingTimeInterval(240)
        let revalidateServer = StubServer { request in
            if request.url == StationStatusClient.defaultOTAURL {
                return .json("Primary down", status: 500)
            }
            return .json("", status: 304)
        }
        let revalidated = await StationStatusClient(session: revalidateServer.session, now: { later },
                                                    fallbackURLs: [mirrorURL]).fetch(caching: cache)
        #expect(revalidateServer.requests.last?.header("If-None-Match") == tag)
        #expect(revalidated.origin == .live(fetchedAt: later))
        #expect(revalidated.content.isEnabled("otaEvents"))
        #expect(StationStatusClient.cached(at: cache)?.origin == .live(fetchedAt: later))

        // 3. Stale rollback rejected -> preserves last-known-good disk cache
        let staleBody = Data("""
        {
          "schemaVersion": 1,
          "generatedAt": "2026-12-01T00:00:00Z",
          "notices": [],
          "featureFlags": {"otaEvents": false}
        }
        """.utf8)
        let rollbackServer = StubServer { _ in .json(200, staleBody) }
        let defended = await StationStatusClient(session: rollbackServer.session, now: { later })
            .fetch(caching: cache)
        #expect(defended.content.isEnabled("otaEvents"))

        // 4. Corrupt cache + offline -> safe default without If-None-Match
        try Data("not json".utf8).write(to: cache)
        let offlineServer = StubServer { _ in .failure(.notConnectedToInternet) }
        let fallback = await StationStatusClient(session: offlineServer.session, now: { later })
            .fetch(caching: cache)
        #expect(fallback.content == .default)
        #expect(fallback.origin == .bundled(fallbackFrom: .offline))
        #expect(offlineServer.requests.allSatisfy { $0.header("If-None-Match") == nil })
    }
}
