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
        let changedV2Schema = Data(#"{"schemaVersion": 2, "generatedAt": 1765324800, "notices": "changed"}"#.utf8)
        #expect(throws: CatalogError.unsupportedSchema(2)) {
            try StationStatus.decode(changedV2Schema)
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

    @Test(arguments: [200, 304])
    func delayedResponseCannotRollBackAStatusPublishedDuringTheRequest(code: Int) async throws {
        let folder = TemporaryFolder()
        let cache = folder.file("status.json")
        let source = StationStatusClient.defaultOTAURL
        let now = CatalogSample.fixtureNow
        let old = Data(#"{"schemaVersion":1,"generatedAt":"2026-12-01T00:00:00Z","featureFlags":{"otaEvents":false}}"#.utf8)
        let new = Data(#"{"schemaVersion":1,"generatedAt":"2026-12-02T00:00:00Z","featureFlags":{"otaEvents":true}}"#.utf8)
        let first = StubServer { _ in .json(200, old, headers: ["ETag": "old"]) }
        _ = await StationStatusClient(session: first.session, now: { now }).fetch(caching: cache)
        let generated = try #require(StationStatus.decode(new).generatedAt)
        let delayed = StubServer { _ in
            CatalogCache.keep(new, at: cache, source: source, etag: "current", fetchedAt: now, generatedAt: generated)
            return .json(code, code == 304 ? Data() : old, headers: ["ETag": "old"])
        }
        let result = await StationStatusClient(session: delayed.session, now: { now }).fetch(caching: cache)
        #expect(result.content.isEnabled("otaEvents"))
        #expect(StationStatusClient.cached(at: cache, now: now)?.content.isEnabled("otaEvents") == true)
        #expect(CatalogCache.readMetadata(for: cache)?.etag == "current")
    }

    @Test func rejectsFutureSkewedCachedStatusAndMetadata() async throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let cache = folder.appending(path: "status.json")
        let poisonedDate = try #require(iso.date(from: "2099-01-01T00:00:00Z"))
        let validDate = try #require(iso.date(from: "2026-12-10T00:00:00Z"))

        let poisonedBody = Data("""
        {
          "schemaVersion": 1,
          "generatedAt": "2099-01-01T00:00:00Z",
          "notices": [],
          "featureFlags": {"poisonedFlag": true}
        }
        """.utf8)
        let validBody = Data("""
        {
          "schemaVersion": 1,
          "generatedAt": "2026-12-10T00:00:00Z",
          "notices": [],
          "featureFlags": {"otaEvents": true}
        }
        """.utf8)

        CatalogCache.keep(poisonedBody, at: cache, source: StationStatusClient.defaultOTAURL,
                          etag: #"W/"poison""#, fetchedAt: CatalogSample.fixtureNow, generatedAt: poisonedDate)
        #expect(StationStatusClient.cached(at: cache, now: CatalogSample.fixtureNow) == nil)

        let offlineServer = StubServer { _ in .failure(.notConnectedToInternet) }
        let fallback = await StationStatusClient(session: offlineServer.session, now: { CatalogSample.fixtureNow })
            .fetch(caching: cache)
        #expect(fallback.content == .default)
        #expect(fallback.origin == .bundled(fallbackFrom: .offline))
        #expect(offlineServer.requests.allSatisfy { $0.header("If-None-Match") == nil })

        let recoveryServer = StubServer { _ in .json(200, validBody) }
        let recovered = await StationStatusClient(session: recoveryServer.session, now: { CatalogSample.fixtureNow })
            .fetch(caching: cache)
        #expect(recovered.origin == .live(fetchedAt: CatalogSample.fixtureNow))
        #expect(recovered.content.isEnabled("otaEvents"))

        // Poisoned sidecar metadata timestamp with a valid body is also rejected
        CatalogCache.keep(validBody, at: cache, source: StationStatusClient.defaultOTAURL,
                          etag: #"W/"bad-meta""#, fetchedAt: CatalogSample.fixtureNow, generatedAt: poisonedDate)
        #expect(StationStatusClient.cached(at: cache, now: CatalogSample.fixtureNow) == nil)

        // Valid timestamp passes default skew and fails when exceeding a tighter configured skew
        CatalogCache.keep(validBody, at: cache, source: StationStatusClient.defaultOTAURL,
                          etag: #"W/"good""#, fetchedAt: CatalogSample.fixtureNow, generatedAt: validDate)
        #expect(StationStatusClient.cached(at: cache, now: CatalogSample.fixtureNow)?.content.isEnabled("otaEvents") == true)
        #expect(StationStatusClient.cached(at: cache, now: CatalogSample.fixtureNow, maxFutureSkew: 60) == nil)
    }

    @Test(arguments: [
        ("1.2.0", "1.2", ComparisonResult.orderedSame),
        ("01.002.000", "1.2", .orderedSame),
        ("1.9", "1.10", .orderedAscending),
        ("1.10", "1.9", .orderedDescending),
        ("1..2", "1.0.2", .orderedSame),
        ("1.2.3-beta1", "1.2.3", .orderedSame),
        ("1.2.3-beta1", "1.2.4", .orderedAscending),
        ("1.0.0", "99999999999999999999999999.0.0", .orderedAscending),
        ("99999999999999999999999999.0.0", "1.0.0", .orderedDescending),
        ("99999999999999999999999998", "99999999999999999999999999", .orderedAscending),
        ("100000000000000000000000000", "99999999999999999999999999", .orderedDescending),
        ("000000000000000000000000001.2", "1.00000000000000000000000002", .orderedSame),
        ("١.0.0", "1.0.0", .orderedAscending),
        ("٢.0.0", "1.0.0", .orderedAscending),
        ("1٢.0.0", "1.0.0", .orderedSame),
        ("１.2.3", "0.2.3", .orderedSame),
        ("1.2²", "1.2", .orderedSame),
    ])
    func comparesVersionsUsingASCIIDigitsWithoutOverflow(lhs: String, rhs: String, expected: ComparisonResult) {
        #expect(StationStatus.compareVersions(lhs, rhs) == expected)
    }

    @Test func requiresUpdateAndNoticeActiveHandleHugeVersionsWithoutOverflow() {
        let hugeMin = StationStatus(minSupportedVersion: "99999999999999999999999999.0.0")
        #expect(hugeMin.requiresUpdate(appVersion: "1.0.0"))
        #expect(!hugeMin.requiresUpdate(appVersion: "99999999999999999999999999.0.0"))

        let normalMin = StationStatus(minSupportedVersion: "1.0.0")
        #expect(!normalMin.requiresUpdate(appVersion: "99999999999999999999999999.0.0"))

        let boundedNotice = StationStatus.Notice(
            id: "range", title: "Range", message: "Bounded",
            minAppVersion: "1.0.0", maxAppVersion: "99999999999999999999999999.0.0"
        )
        #expect(boundedNotice.isActive(at: CatalogSample.fixtureNow, appVersion: "2.0.0"))

        let futureOnlyNotice = StationStatus.Notice(
            id: "future", title: "Future", message: "High floor",
            minAppVersion: "99999999999999999999999999.0.0"
        )
        #expect(!futureOnlyNotice.isActive(at: CatalogSample.fixtureNow, appVersion: "1.0.0"))
    }
}
