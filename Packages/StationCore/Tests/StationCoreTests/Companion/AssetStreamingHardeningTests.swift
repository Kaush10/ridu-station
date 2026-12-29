import Foundation
import Synchronization
import Testing
@testable import StationCore

private final class ConcurrencyTracker: Sendable {
    private let state = Mutex<(active: Int, peak: Int)>((0, 0))

    func enter() {
        state.withLock { current in
            current.active += 1
            current.peak = max(current.peak, current.active)
        }
    }

    func leave() {
        state.withLock { current in
            current.active -= 1
        }
    }

    func snapshot() -> (active: Int, peak: Int) {
        state.withLock { $0 }
    }
}

private final class LimiterGate: Sendable {
    private struct State: Sendable {
        var active = 0
        var continuations: [CheckedContinuation<Void, Never>] = []
    }

    private let state = Mutex(State())

    var activeCount: Int {
        state.withLock { $0.active }
    }

    func wait() async {
        await withCheckedContinuation { continuation in
            state.withLock { current in
                current.active += 1
                current.continuations.append(continuation)
            }
        }
    }

    func releaseAll() {
        let pending = state.withLock { current in
            let copy = current.continuations
            current.continuations.removeAll()
            return copy
        }
        for continuation in pending {
            continuation.resume()
        }
    }
}

struct AssetStreamingHardeningTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    // MARK: - CompanionCache Hardening

    @Test func lruDiskEvictionPromotesRecentlyReadEntriesAndTracksDiagnostics() async throws {
        let directory = tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let clock = Mutex(start)
        let payload = String(repeating: "a", count: 400)
        let cache = CompanionCache<String>(
            directory: directory,
            namespace: "disk-lru",
            freshFor: 3_600,
            maxMemoryEntries: 8,
            maxDiskBytes: 1_050,
            now: { clock.withLock { $0 } }
        )

        #expect(await cache.diskUsageBytes() == 0)
        _ = try await cache.value(for: "first") { payload + "-1" }
        clock.withLock { $0 = $0.addingTimeInterval(10) }
        let other = CompanionCache<String>(directory: directory, namespace: "disk-lru", freshFor: 3_600,
                                           maxDiskBytes: 1_050, now: { clock.withLock { $0 } })
        _ = try await other.value(for: "second") { payload + "-2" }

        // Promote "first" so "second" becomes the least recently used entry on disk.
        clock.withLock { $0 = $0.addingTimeInterval(10) }
        #expect(try await cache.value(for: "first") { "should-not-reload" } == payload + "-1")

        clock.withLock { $0 = $0.addingTimeInterval(10) }
        _ = try await cache.value(for: "third") { payload + "-3" }

        let usage = await cache.diskUsageBytes()
        #expect(usage > 0 && usage <= 1_050)

        await cache.purgeMemoryCache()
        #expect(await cache.memoryEntryCount == 0)
        #expect(await cache.diskUsageBytes() == usage)

        // Reopen from disk: "first" and "third" survived, "second" was evicted.
        let reopened = CompanionCache<String>(
            directory: directory,
            namespace: "disk-lru",
            freshFor: 3_600,
            maxMemoryEntries: 8,
            maxDiskBytes: 1_050,
            now: { clock.withLock { $0 } }
        )
        #expect(try await reopened.value(for: "first") { "reloaded-1" } == payload + "-1")
        #expect(try await reopened.value(for: "third") { "reloaded-3" } == payload + "-3")
        #expect(try await reopened.value(for: "second") { "reloaded-2" } == "reloaded-2")
    }

    @Test func cacheDirectoryAndFilesAreExcludedFromBackupAndLeaveNoTempFiles() async throws {
        let directory = tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = CompanionCache<String>(
            directory: directory,
            namespace: "backup-excluded",
            freshFor: 3_600,
            now: { start }
        )

        _ = try await cache.value(for: "portrait-1") { "cached-payload" }

        let namespaceDir = directory.appending(path: "backup-excluded", directoryHint: .isDirectory)
        let dirValues = try namespaceDir.resourceValues(forKeys: [.isExcludedFromBackupKey])
        #expect(dirValues.isExcludedFromBackup == true)

        let allItems = try FileManager.default.contentsOfDirectory(
            at: namespaceDir,
            includingPropertiesForKeys: [.isExcludedFromBackupKey, .isRegularFileKey]
        )
        #expect(allItems.count == 1)
        let file = try #require(allItems.first)
        #expect(file.pathExtension == "json")
        #expect(!file.lastPathComponent.hasPrefix(".tmp-"))
        let fileValues = try file.resourceValues(forKeys: [.isExcludedFromBackupKey])
        #expect(fileValues.isExcludedFromBackup == true)
    }

    @Test func negativeCacheSuppressesMissingAndInvalidLoadsUntilTTLExpires() async throws {
        let directory = tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let clock = Mutex(start)
        let cache = CompanionCache<String>(
            directory: directory,
            namespace: "neg-ttl",
            freshFor: 3_600,
            negativeCacheTTL: 90,
            now: { clock.withLock { $0 } }
        )

        let calls = Mutex(0)
        await #expect(throws: CompanionAssetError.httpStatus(404)) {
            _ = try await cache.value(for: "missing-asset") {
                calls.withLock { $0 += 1 }
                throw CompanionAssetError.httpStatus(404)
            }
        }
        #expect(calls.withLock { $0 } == 1)

        // Still inside the 90s negative TTL: must not invoke upstream loader again.
        clock.withLock { $0 = $0.addingTimeInterval(45) }
        await #expect(throws: CompanionAssetError.httpStatus(404)) {
            _ = try await cache.value(for: "missing-asset") {
                calls.withLock { $0 += 1 }
                return "unexpected"
            }
        }
        #expect(calls.withLock { $0 } == 1)

        // 410 and invalidPayload are also negative-cached.
        let invalidCalls = Mutex(0)
        await #expect(throws: CompanionAssetError.invalidPayload) {
            _ = try await cache.value(for: "corrupt-asset") {
                invalidCalls.withLock { $0 += 1 }
                throw CompanionAssetError.invalidPayload
            }
        }
        await #expect(throws: CompanionAssetError.invalidPayload) {
            _ = try await cache.value(for: "corrupt-asset") {
                invalidCalls.withLock { $0 += 1 }
                return "unexpected"
            }
        }
        #expect(invalidCalls.withLock { $0 } == 1)

        // After TTL expires, upstream is queried again and succeeds.
        clock.withLock { $0 = $0.addingTimeInterval(50) }
        let recovered = try await cache.value(for: "missing-asset") {
            calls.withLock { $0 += 1 }
            return "recovered"
        }
        #expect(recovered == "recovered")
        #expect(calls.withLock { $0 } == 2)
    }

    @Test func transientOfflineServerErrorsAndCancellationAreNeverNegativeCached() async throws {
        let directory = tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = CompanionCache<String>(
            directory: directory,
            namespace: "non-negative",
            freshFor: 3_600,
            negativeCacheTTL: 120,
            now: { start }
        )

        let transientErrors: [(String, any Error)] = [
            ("offline", URLError(.notConnectedToInternet)),
            ("server-503", CompanionAssetError.httpStatus(503)),
            ("rate-429", CompanionAssetError.httpStatus(429)),
            ("cancelled", CancellationError()),
        ]
        for (key, error) in transientErrors {
            let attempts = Mutex(0)
            do {
                _ = try await cache.value(for: key) {
                    attempts.withLock { $0 += 1 }
                    throw error
                }
                Issue.record("Expected error for \(key)")
            } catch {
                // Expected.
            }
            let recovered = try await cache.value(for: key) {
                attempts.withLock { $0 += 1 }
                return "ok-\(key)"
            }
            #expect(recovered == "ok-\(key)")
            #expect(attempts.withLock { $0 } == 2)
        }
    }

    @Test func concurrencyLimiterBoundsBurstOfSixtyConcurrentLoads() async throws {
        let directory = tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let maxConcurrent = 6
        let cache = CompanionCache<Int>(
            directory: directory,
            namespace: "bounded-burst",
            freshFor: 3_600,
            maxMemoryEntries: 64,
            maxConcurrentLoads: maxConcurrent,
            now: { start }
        )
        let tracker = ConcurrencyTracker()

        let results = try await withThrowingTaskGroup(of: (Int, Int).self) { group in
            for index in 0..<60 {
                group.addTask {
                    let value = try await cache.value(for: "asset-\(index)") {
                        tracker.enter()
                        defer { tracker.leave() }
                        try await Task.sleep(for: .milliseconds(8))
                        return index * 10
                    }
                    return (index, value)
                }
            }
            var output: [Int: Int] = [:]
            for try await (index, value) in group {
                output[index] = value
            }
            return output
        }

        let snapshot = tracker.snapshot()
        #expect(snapshot.active == 0)
        #expect(snapshot.peak <= maxConcurrent)
        #expect(snapshot.peak > 1)
        #expect(results.count == 60)
        for index in 0..<60 {
            #expect(results[index] == index * 10)
        }
    }

    @Test func cancellingQueuedTasksInLimiterDoesNotLeakPermits() async throws {
        let limiter = CompanionLoadLimiter(limit: 2)
        let gate = LimiterGate()

        let blockers = (0..<2).map { _ in
            Task {
                try await limiter.withPermit {
                    await gate.wait()
                }
            }
        }
        for _ in 0..<200 where gate.activeCount < 2 {
            try await Task.sleep(for: .milliseconds(2))
        }
        #expect(gate.activeCount == 2)

        let queuedToCancel = (0..<4).map { _ in
            Task {
                try await limiter.withPermit {
                    return 1
                }
            }
        }
        try await Task.sleep(for: .milliseconds(10))
        for task in queuedToCancel { task.cancel() }
        for task in queuedToCancel {
            await #expect(throws: CancellationError.self) {
                _ = try await task.value
            }
        }

        // Release both blocking permits and verify new work acquires permits immediately.
        gate.releaseAll()
        for blocker in blockers { try await blocker.value }

        let finalValue = try await limiter.withPermit { 42 }
        #expect(finalValue == 42)
    }

    // MARK: - Zero Cache Poisoning (Magic Bytes, Content-Type, Truncation, 12 MB Cap)

    @Test func codexArtworkRejectsPoisonedTruncatedAndOversizedPayloadsWithoutDiskPersistence() async throws {
        let directory = tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let htmlBytes = Data("<!DOCTYPE html><html><body>Just a moment...</body></html>".utf8)
        let fandom403 = Data("<html><body>403 Forbidden</body></html>".utf8)
        let truncatedPNG = Data([137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 0x49, 0x48, 0x44, 0x52, 0, 0])
        let truncatedJPEG = Data([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10, 0x4A, 0x46, 0x49, 0x46])
        let truncatedGIF = Data("GIF89a\u{01}\u{00}\u{01}\u{00}\u{00}\u{00}".utf8)
        let truncatedWebP = Data("RIFF".utf8) + Data([0xE8, 0x03, 0x00, 0x00]) + Data("WEBPVP8X".utf8) + Data(repeating: 0, count: 16)
        let validPNG = Self.minimalPNG()
        let oversizedPNG = validPNG + Data(repeating: 0, count: CodexArtwork.maxAssetBytes)

        let server = StubServer { request in
            switch request.url.lastPathComponent {
            case "cf-html.png":
                .json(200, htmlBytes, headers: ["Content-Type": "text/html; charset=utf-8"])
            case "fandom-403.png":
                .json(403, fandom403, headers: ["Content-Type": "text/html"])
            case "spoofed-html.png":
                .json(200, htmlBytes, headers: ["Content-Type": "image/png"])
            case "html-header-png-bytes.png":
                .json(200, validPNG, headers: ["Content-Type": "text/html"])
            case "truncated.png":
                .json(200, truncatedPNG, headers: ["Content-Type": "image/png"])
            case "truncated.jpg":
                .json(200, truncatedJPEG, headers: ["Content-Type": "image/jpeg"])
            case "truncated.gif":
                .json(200, truncatedGIF, headers: ["Content-Type": "image/gif"])
            case "truncated.webp":
                .json(200, truncatedWebP, headers: ["Content-Type": "image/webp"])
            case "content-length-mismatch.png":
                .json(200, validPNG, headers: ["Content-Type": "image/png", "Content-Length": "\(validPNG.count + 512)"])
            case "oversized.png":
                .json(200, oversizedPNG, headers: ["Content-Type": "image/png"])
            default:
                .failure(.resourceUnavailable)
            }
        }

        let artwork = CodexArtwork(
            cacheDirectory: directory,
            session: server.session,
            manifest: nil,
            maxMemoryEntries: 8,
            maxDiskBytes: 64 * 1024 * 1024,
            negativeCacheTTL: 90,
            maxConcurrentLoads: 4,
            retryPolicy: .none,
            now: { start }
        )

        let badNames = [
            "cf-html.png", "fandom-403.png", "spoofed-html.png", "html-header-png-bytes.png",
            "truncated.png", "truncated.jpg", "truncated.gif", "truncated.webp",
            "content-length-mismatch.png", "oversized.png",
        ]
        for name in badNames {
            let url = URL(string: "https://act-webstatic.hoyoverse.com/\(name)")!
            do {
                _ = try await artwork.load(url)
                Issue.record("Expected rejection for \(name)")
            } catch {
                // Expected.
            }
        }
        // Zero poisoned bytes persisted to disk.
        #expect(await artwork.diskUsageBytes() == 0)
    }

    @Test func codexArtworkAcceptsValidPNGJPEGGIFAndWebPAndExcludesCacheFromBackup() async throws {
        let directory = tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let png = Self.minimalPNG()
        let jpeg = Self.minimalJPEG()
        let gif = Self.minimalGIF()
        let webp = Self.minimalWebP()

        let server = StubServer { request in
            switch request.url.lastPathComponent {
            case "a.png": .json(200, png, headers: ["Content-Type": "image/png"])
            case "b.jpg": .json(200, jpeg, headers: ["Content-Type": "image/jpeg"])
            case "c.gif": .json(200, gif, headers: ["Content-Type": "image/gif"])
            case "d.webp": .json(200, webp, headers: ["Content-Type": "image/webp"])
            default: .failure(.resourceUnavailable)
            }
        }
        let artwork = CodexArtwork(cacheDirectory: directory, session: server.session)

        #expect(try await artwork.load(URL(string: "https://act-webstatic.hoyoverse.com/a.png")!).format == .png)
        #expect(try await artwork.load(URL(string: "https://enka.network/b.jpg")!).format == .jpeg)
        #expect(try await artwork.load(URL(string: "https://act-upload.hoyoverse.com/c.gif")!).format == .gif)
        #expect(try await artwork.load(URL(string: "https://static.wikia.nocookie.net/d.webp")!).format == .webP)
        #expect(await artwork.diskUsageBytes() > 0)

        let mediaDir = directory.appending(path: "codex-artwork", directoryHint: .isDirectory)
        #expect(try mediaDir.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)

        await artwork.purgeMemoryCache()
        #expect(await artwork.diskUsageBytes() > 0)
    }

    @Test func eventArtworkAndRiduStrollAndHoYoWikiRejectHTMLAndCacheValidImages() async throws {
        let directory = tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let html = Data("<!DOCTYPE html><html>Cloudflare Challenge</html>".utf8)
        let jpeg = Self.minimalJPEG()
        let png = Self.minimalPNG()
        let truncated = Data([137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13])

        let eventPrimary = URL(string: "https://art.example/event-broken.png")!
        let eventFallback = URL(string: "https://art.example/event-good.jpg")!
        let stickerBad = URL(string: "https://upload-os-bbs.hoyolab.com/bad-sticker.png")!
        let stickerGood = URL(string: "https://upload-os-bbs.hoyolab.com/good-sticker.png")!
        let wikiBad = URL(string: "https://act-webstatic.hoyoverse.com/bad-wiki.png")!
        let wikiGood = URL(string: "https://act-webstatic.hoyoverse.com/good-wiki.png")!

        let server = StubServer { request in
            switch request.url {
            case eventPrimary: .json(200, html, headers: ["Content-Type": "text/html"])
            case eventFallback: .json(200, jpeg, headers: ["Content-Type": "image/jpeg"])
            case stickerBad: .json(200, truncated, headers: ["Content-Type": "image/png"])
            case stickerGood: .json(200, png, headers: ["Content-Type": "image/png"])
            case wikiBad: .json(200, html, headers: ["Content-Type": "text/html"])
            case wikiGood: .json(200, png, headers: ["Content-Type": "image/png"])
            default: .json(200, html, headers: ["Content-Type": "text/html"])
            }
        }

        // EventArtworkClient skips poisoned HTML cover and caches valid JPEG fallback.
        let events = EventArtworkClient(
            cacheDirectory: directory,
            session: server.session,
            apiURL: MediaWikiClient.apiURL,
            retryPolicy: .none,
            negativeCacheTTL: 90,
            now: { start }
        )
        let window = try #require(EventWindow(start: .instant(start), end: .instant(start.addingTimeInterval(3_600))))
        let event = GameEvent(id: "ev-1", name: "Test Event", kind: .other, window: window,
                              rewards: [], summary: "", cover: eventPrimary)
        let cover = try await events.loadCover(for: event, fallback: eventFallback)
        #expect(cover.url == eventFallback)
        #expect(cover.format == .jpeg)
        #expect(await events.diskUsageBytes() > 0)

        // RiduStrollClient rejects HTML catalog & truncated sticker, caches valid PNG sticker.
        let stroll = RiduStrollClient(
            cacheDirectory: directory,
            session: server.session,
            url: RiduStrollClient.catalogURL,
            retryPolicy: .none,
            negativeCacheTTL: 90,
            now: { start }
        )
        await #expect(throws: CatalogError.malformed) {
            _ = try await stroll.catalog()
        }
        await #expect(throws: CompanionAssetError.invalidPayload) {
            _ = try await stroll.loadSticker(RiduStrollSticker(id: "bad", imageURL: stickerBad, sort: 0))
        }
        #expect(await stroll.diskUsageBytes() == 0)
        let loadedSticker = try await stroll.loadSticker(RiduStrollSticker(id: "good", imageURL: stickerGood, sort: 1))
        #expect(loadedSticker.format == .png)
        #expect(await stroll.diskUsageBytes() > 0)

        // HoYoWikiArtwork rejects HTML media without caching, caches valid PNG.
        let wiki = HoYoWikiArtwork(session: server.session, directory: directory, retryPolicy: .none, now: { start })
        await #expect(throws: CompanionAssetError.invalidContentType("text/html")) {
            _ = try await wiki.loadAsset(wikiBad)
        }
        #expect(await wiki.diskUsageBytes() == 0)
        let wikiAsset = try await wiki.loadAsset(wikiGood)
        #expect(wikiAsset.format == .png)
        #expect(await wiki.diskUsageBytes() > 0)
    }

    @Test func interKnotMediaClientRejectsHTMLAndNegativelyCachesPersistentFailures() async throws {
        let directory = tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let clock = Mutex(start)
        let html = Data("<html><body>403 Forbidden</body></html>".utf8)
        let server = StubServer { request in
            if request.url.host() == "zenless-zone-zero.fandom.com" {
                return .json(#"{"query":{"pages":{"-1":{"title":"File:Missing","missing":""}}}}"#)
            }
            return .json(200, html, headers: ["Content-Type": "text/html"])
        }
        let client = InterKnotMediaClient(
            cacheDirectory: directory,
            session: server.session,
            apiURL: MediaWikiClient.apiURL,
            preprocessedCutoutBaseURL: nil,
            retryPolicy: .none,
            maxDiskBytes: 64 * 1024 * 1024,
            negativeCacheTTL: 90,
            maxConcurrentLoads: 4,
            now: { clock.withLock { $0 } }
        )

        #expect(await client.cutout(at: start, clock: ServerRegion.america.clock) == nil)
        let firstCount = server.requests.count
        #expect(firstCount == 2) // direct source HTML + wiki lookup missing
        #expect(await client.diskUsageBytes() == 0)

        // Second call within negative TTL must not hit upstream again.
        clock.withLock { $0 = $0.addingTimeInterval(30) }
        #expect(await client.cutout(at: start, clock: ServerRegion.america.clock) == nil)
        #expect(server.requests.count == firstCount)

        // After TTL expires, upstream is retried.
        clock.withLock { $0 = $0.addingTimeInterval(70) }
        #expect(await client.cutout(at: start, clock: ServerRegion.america.clock) == nil)
        #expect(server.requests.count > firstCount)
    }

    // MARK: - OTA ArtManifest Overlay + Fallback URL Chains

    @Test func artManifestDecodesAllCategoriesAndFlexibleEntryShapes() throws {
        let json = Data("""
        {
          "schemaVersion": 1,
          "updatedAt": "2026-12-17T12:00:00Z",
          "attributes": {
            "Fire": "https://act-webstatic.hoyoverse.com/ota/fire.png"
          },
          "specialties": {
            "Attack": ["https://act-webstatic.hoyoverse.com/ota/attack.png", "https://enka.network/ota/attack-fb.png"]
          },
          "factions": {
            "Patch 3.0 Faction": {
              "url": "https://act-webstatic.hoyoverse.com/ota/faction.png",
              "fallbacks": ["https://static.wikia.nocookie.net/ota/faction-fb.png", "http://insecure.example/nope.png"]
            }
          },
          "bangboos": {
            "Newboo": "https://act-webstatic.hoyoverse.com/ota/newboo.png"
          },
          "bangbooIcons": {
            "Newboo": "https://static.wikia.nocookie.net/ota/newboo-icon.png"
          },
          "materials": {
            "Patch 3.0 Core": "https://act-webstatic.hoyoverse.com/ota/core.png"
          },
          "agents": {
            "1371": {
              "url": "https://act-webstatic.hoyoverse.com/ota/yixuan.png",
              "fallback": "https://enka.network/ota/yixuan-fb.png"
            }
          },
          "wEngines": {
            "14137": {
              "primary": "https://act-webstatic.hoyoverse.com/ota/birdcage.png",
              "fallbacks": ["https://enka.network/ota/birdcage-fb.png"]
            }
          },
          "discs": {
            "31000": "https://act-webstatic.hoyoverse.com/ota/woodpecker.png"
          },
          "bosses": {
            "Patch 3.0 Boss": "https://act-webstatic.hoyoverse.com/ota/boss.png"
          },
          "fallbacks": {
            "Patch 3.0 Boss": ["https://static.wikia.nocookie.net/ota/boss-fb.png"]
          }
        }
        """.utf8)

        let manifest = try ArtManifest.decode(json)
        #expect(manifest.schemaVersion == 1)
        #expect(manifest.updatedAt != nil)
        #expect(manifest.attributes["Fire"]?.urls.map(\.absoluteString) == ["https://act-webstatic.hoyoverse.com/ota/fire.png"])
        #expect(manifest.specialties["Attack"]?.urls.map(\.absoluteString) == [
            "https://act-webstatic.hoyoverse.com/ota/attack.png",
            "https://enka.network/ota/attack-fb.png",
        ])
        // Insecure http:// URL is filtered out.
        #expect(manifest.factions["Patch 3.0 Faction"]?.urls.map(\.absoluteString) == [
            "https://act-webstatic.hoyoverse.com/ota/faction.png",
            "https://static.wikia.nocookie.net/ota/faction-fb.png",
        ])
        #expect(manifest.agents["1371"]?.urls.count == 2)
        #expect(manifest.wEngines["14137"]?.urls.count == 2)
        #expect(manifest.discs["31000"]?.urls.count == 1)
        #expect(manifest.bosses["Patch 3.0 Boss"]?.urls.count == 1)
        #expect(manifest.fallbacks["Patch 3.0 Boss"]?.count == 1)

        // Partial OTA hotfix manifest decodes cleanly with empty defaults.
        let partial = try ArtManifest.decode(Data(#"{"materials":{"Hotfix Seal":"https://act-webstatic.hoyoverse.com/s.png"}}"#.utf8))
        #expect(partial.schemaVersion == 1)
        #expect(partial.materials["Hotfix Seal"]?.primary.absoluteString == "https://act-webstatic.hoyoverse.com/s.png")
        #expect(partial.agents.isEmpty && partial.bosses.isEmpty)
    }

    @Test func artManifestDecodesPublishedOTAArtifactSchemaWithGeneratedAtDiscSetsAndBangbooMetadata() throws {
        let json = Data("""
        {
          "schemaVersion": 1,
          "generatedAt": "2026-12-17T18:00:00Z",
          "agents": {
            "1011": {
              "url": "https://enka.network/ui/zzz/Avatar_1011.png",
              "circleIcon": "https://enka.network/ui/zzz/Circle_1011.png",
              "fallbacks": ["https://act-webstatic.hoyoverse.com/ota/anby-fb.png"]
            }
          },
          "wEngines": {
            "12001": {
              "url": "https://enka.network/ui/zzz/Weapon_12001.png",
              "fallbacks": []
            }
          },
          "bangboos": {
            "53001": {
              "name": "Penguinboo",
              "url": "https://act-upload.hoyoverse.com/ota/penguinboo.png",
              "icon": "https://static.wikia.nocookie.net/ota/penguinboo-icon.png",
              "fallbacks": ["https://static.wikia.nocookie.net/ota/penguinboo-fb.png"]
            }
          },
          "discSets": {
            "31000": {
              "url": "https://enka.network/ui/zzz/SuitWoodpeckerElectro_OTA.png",
              "fallbacks": ["https://act-webstatic.hoyoverse.com/ota/woodpecker-fb.png"]
            }
          },
          "bosses": {
            "Kusarikku": {
              "url": "https://act-webstatic.hoyoverse.com/ota/kusarikku.png",
              "fallbacks": []
            }
          },
          "attributes": {
            "Electric": {
              "url": "https://act-webstatic.hoyoverse.com/ota/electric.png",
              "fallbacks": []
            }
          },
          "specialties": {
            "Attack": {
              "url": "https://act-webstatic.hoyoverse.com/ota/attack.png",
              "fallbacks": []
            }
          },
          "factions": {
            "Cunning Hares": {
              "url": "https://act-webstatic.hoyoverse.com/ota/cunning-hares.png",
              "fallbacks": []
            }
          },
          "materials": {
            "Denny": {
              "url": "https://act-webstatic.hoyoverse.com/ota/denny.png",
              "fallbacks": []
            }
          }
        }
        """.utf8)

        let manifest = try ArtManifest.decode(json)
        #expect(manifest.schemaVersion == 1)
        let expectedDate = try Date.ISO8601FormatStyle().parse("2026-12-17T18:00:00Z")
        #expect(manifest.updatedAt == expectedDate)

        // Agents (including optional circleIcon)
        #expect(manifest.agents["1011"]?.urls.map(\.absoluteString) == [
            "https://enka.network/ui/zzz/Avatar_1011.png",
            "https://act-webstatic.hoyoverse.com/ota/anby-fb.png",
        ])
        #expect(manifest.agents["1011"]?.circleIcon?.absoluteString == "https://enka.network/ui/zzz/Circle_1011.png")

        // W-Engines
        #expect(manifest.wEngines["12001"]?.urls.map(\.absoluteString) == [
            "https://enka.network/ui/zzz/Weapon_12001.png",
        ])

        // Bangboos & Bangboo icons indexed by both ID and name
        let expectedBangbooURLs = [
            "https://act-upload.hoyoverse.com/ota/penguinboo.png",
            "https://static.wikia.nocookie.net/ota/penguinboo-fb.png",
        ]
        #expect(manifest.bangboos["53001"]?.urls.map(\.absoluteString) == expectedBangbooURLs)
        #expect(manifest.bangboos["Penguinboo"]?.urls.map(\.absoluteString) == expectedBangbooURLs)
        #expect(manifest.bangbooIcons["53001"]?.urls.map(\.absoluteString) == [
            "https://static.wikia.nocookie.net/ota/penguinboo-icon.png",
        ])
        #expect(manifest.bangbooIcons["Penguinboo"]?.urls.map(\.absoluteString) == [
            "https://static.wikia.nocookie.net/ota/penguinboo-icon.png",
        ])

        // Disc sets mapped into `discs`
        #expect(manifest.discs["31000"]?.urls.map(\.absoluteString) == [
            "https://enka.network/ui/zzz/SuitWoodpeckerElectro_OTA.png",
            "https://act-webstatic.hoyoverse.com/ota/woodpecker-fb.png",
        ])

        // Bosses, attributes, specialties, factions, materials
        #expect(manifest.bosses["Kusarikku"]?.primary.absoluteString == "https://act-webstatic.hoyoverse.com/ota/kusarikku.png")
        #expect(manifest.attributes["Electric"]?.primary.absoluteString == "https://act-webstatic.hoyoverse.com/ota/electric.png")
        #expect(manifest.specialties["Attack"]?.primary.absoluteString == "https://act-webstatic.hoyoverse.com/ota/attack.png")
        #expect(manifest.factions["Cunning Hares"]?.primary.absoluteString == "https://act-webstatic.hoyoverse.com/ota/cunning-hares.png")
        #expect(manifest.materials["Denny"]?.primary.absoluteString == "https://act-webstatic.hoyoverse.com/ota/denny.png")

        // Verify CodexArtwork resolves all categories through the overlay (by ID and by name)
        let artwork = CodexArtwork(cacheDirectory: tempDirectory(), manifest: manifest)
        let anby = try #require(PublicCatalog.bundled.agent(AgentID(1011)))
        #expect(artwork.agentPortraitURLs(for: anby).first?.absoluteString == "https://enka.network/ui/zzz/Avatar_1011.png")
        #expect(artwork.agentCircleIconURLs(for: anby).first?.absoluteString == "https://enka.network/ui/zzz/Circle_1011.png")
        let penguinByID = CatalogBangboo(id: 53001, name: "Penguinboo", rarity: .a, attribute: .ice, faction: nil, portrait: nil)
        let penguinByNameOnly = CatalogBangboo(id: nil, name: "Penguinboo", rarity: .a, attribute: .ice, faction: nil, portrait: nil)
        #expect(artwork.bangbooPortraitURLs(penguinByID).prefix(2).map(\.absoluteString) == expectedBangbooURLs)
        #expect(artwork.bangbooPortraitURLs(penguinByNameOnly).prefix(2).map(\.absoluteString) == expectedBangbooURLs)
        #expect(artwork.bangbooIconURLs(penguinByID).first?.absoluteString == "https://static.wikia.nocookie.net/ota/penguinboo-icon.png")
        #expect(artwork.bangbooIconURLs(penguinByNameOnly).first?.absoluteString == "https://static.wikia.nocookie.net/ota/penguinboo-icon.png")
        let woodpecker = try #require(PublicCatalog.bundled.discSet(31000))
        #expect(artwork.discFaceURLs(for: woodpecker).first?.absoluteString == "https://enka.network/ui/zzz/SuitWoodpeckerElectro_OTA.png")
        #expect(artwork.bossPortraitURLs(named: "Kusarikku").first?.absoluteString == "https://act-webstatic.hoyoverse.com/ota/kusarikku.png")
        #expect(artwork.iconURLs(for: .electric).first?.absoluteString == "https://act-webstatic.hoyoverse.com/ota/electric.png")
        #expect(artwork.iconURLs(for: .attack).first?.absoluteString == "https://act-webstatic.hoyoverse.com/ota/attack.png")
        #expect(artwork.iconURLs(forFaction: "Cunning Hares").first?.absoluteString == "https://act-webstatic.hoyoverse.com/ota/cunning-hares.png")
        #expect(artwork.materialIconURLs(named: "Denny").first?.absoluteString == "https://act-webstatic.hoyoverse.com/ota/denny.png")

        // Verify explicit `discs` and top-level `bangbooIcons` win on conflict when merging
        let mergedJSON = Data("""
        {
          "updatedAt": "2026-12-18T00:00:00Z",
          "generatedAt": "2026-12-17T18:00:00Z",
          "bangboos": {
            "53001": {
              "name": "Penguinboo",
              "url": "https://act-upload.hoyoverse.com/ota/penguinboo.png",
              "icon": "https://static.wikia.nocookie.net/ota/embedded-icon.png"
            }
          },
          "bangbooIcons": {
            "Penguinboo": "https://act-webstatic.hoyoverse.com/ota/explicit-icon.png"
          },
          "discSets": {
            "31000": "https://enka.network/ui/zzz/from-discSets.png",
            "31100": "https://enka.network/ui/zzz/only-discSets.png"
          },
          "discs": {
            "31000": "https://enka.network/ui/zzz/from-discs.png"
          }
        }
        """.utf8)
        let merged = try ArtManifest.decode(mergedJSON)
        #expect(merged.updatedAt == (try Date.ISO8601FormatStyle().parse("2026-12-18T00:00:00Z")))
        #expect(merged.bangbooIcons["Penguinboo"]?.primary.absoluteString == "https://act-webstatic.hoyoverse.com/ota/explicit-icon.png")
        #expect(merged.bangbooIcons["53001"]?.primary.absoluteString == "https://static.wikia.nocookie.net/ota/embedded-icon.png")
        #expect(merged.discs["31000"]?.primary.absoluteString == "https://enka.network/ui/zzz/from-discs.png")
        #expect(merged.discs["31100"]?.primary.absoluteString == "https://enka.network/ui/zzz/only-discSets.png")

        // Verify disk-cache JSON round-trip preserves decoded fields cleanly.
        let encoded = try JSONEncoder().encode(manifest)
        let roundTripped = try ArtManifest.decode(encoded)
        #expect(roundTripped == manifest)
    }

    @Test func otaManifestOverridesBundledArtAndFallsThroughBrokenPrimaryToFallbackAndBundled() async throws {
        let directory = tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let primaryBroken = URL(string: "https://act-webstatic.hoyoverse.com/ota/broken-primary.png")!
        let fallbackHTML = URL(string: "https://enka.network/ota/html-fallback.png")!
        let fallbackGood = URL(string: "https://static.wikia.nocookie.net/ota/working-fallback.png")!
        let enginePrimary404 = URL(string: "https://act-webstatic.hoyoverse.com/ota/engine-missing.png")!
        let png = Self.minimalPNG()
        let html = Data("<html>challenge</html>".utf8)

        let engine = try #require(PublicCatalog.bundled.wEngine(14137))
        let manifest = ArtManifest(
            materials: [
                "Tuning Calibrator": ArtManifest.Entry(primary: primaryBroken, fallbacks: [fallbackHTML, fallbackGood]),
            ],
            wEngines: [
                String(engine.id): ArtManifest.Entry(primary: enginePrimary404),
            ],
            bosses: [
                "Notorious - Patch Boss": ArtManifest.Entry(primary: primaryBroken, fallbacks: [fallbackGood]),
            ]
        )

        let server = StubServer { request in
            switch request.url {
            case primaryBroken: .json("not found", status: 404)
            case fallbackHTML: .json(200, html, headers: ["Content-Type": "text/html"])
            case fallbackGood: .json(200, png, headers: ["Content-Type": "image/png"])
            case enginePrimary404: .json("missing", status: 404)
            case engine.icon: .json(200, png, headers: ["Content-Type": "image/png"])
            default: .failure(.notConnectedToInternet)
            }
        }

        let artwork = CodexArtwork(
            cacheDirectory: directory,
            session: server.session,
            manifest: manifest,
            maxMemoryEntries: 4,
            maxDiskBytes: 64 * 1024 * 1024,
            negativeCacheTTL: 90,
            maxConcurrentLoads: 4,
            retryPolicy: .none,
            now: { start }
        )

        // Material candidate chain starts with OTA primary -> OTA fallbacks -> bundled codex-art-sources URL.
        let materialChain = artwork.materialIconURLs(named: "Tuning Calibrator")
        #expect(materialChain.prefix(3) == [primaryBroken, fallbackHTML, fallbackGood])
        #expect(materialChain.count == 4)

        let loadedMaterial = try await artwork.load(candidates: materialChain)
        #expect(loadedMaterial.url == fallbackGood)
        #expect(loadedMaterial.format == .png)

        // W-Engine art falls back from offline HoYoWiki -> OTA 404 -> bundled Enka engine.icon.
        let loadedEngine = try await artwork.wEngineArt(for: engine, animated: true)
        #expect(loadedEngine.url == engine.icon)
        #expect(loadedEngine.format == .png)

        // Boss candidate chain resolves OTA primary -> fallback.
        let bossAsset = try await artwork.load(candidates: artwork.bossPortraitURLs(named: "Notorious - Patch Boss"))
        #expect(bossAsset.url == fallbackGood)
    }

    @Test func loadManifestFetchesCachesOfflineAndRejectsHTMLManifestResponses() async throws {
        let directory = tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let manifestURL = URL(string: "https://act-webstatic.hoyoverse.com/art-manifest-v1.json")!
        let badURL = URL(string: "https://act-webstatic.hoyoverse.com/bad-manifest.json")!
        let payload = Data("""
        {"schemaVersion":1,"bosses":{"Patch Boss":"https://act-webstatic.hoyoverse.com/boss.png"}}
        """.utf8)
        let html = Data("<html><body>503 Service Unavailable</body></html>".utf8)

        let online = StubServer { request in
            switch request.url {
            case manifestURL: .json(200, payload, headers: ["Content-Type": "application/json"])
            case badURL: .json(200, html, headers: ["Content-Type": "text/html"])
            default: .json("not found", status: 404)
            }
        }
        let artwork = CodexArtwork(
            cacheDirectory: directory,
            session: online.session,
            manifest: nil,
            maxMemoryEntries: 4,
            maxDiskBytes: 64 * 1024 * 1024,
            negativeCacheTTL: 90,
            maxConcurrentLoads: 4,
            retryPolicy: .none,
            now: { start }
        )

        await #expect(throws: CompanionAssetError.invalidContentType("text/html")) {
            _ = try await artwork.loadManifest(from: badURL)
        }
        let loaded = try await artwork.loadManifest(from: manifestURL)
        #expect(loaded.bosses["Patch Boss"]?.primary.absoluteString == "https://act-webstatic.hoyoverse.com/boss.png")

        let offline = StubServer { _ in .failure(.notConnectedToInternet) }
        let reopened = CodexArtwork(cacheDirectory: directory, session: offline.session)
        let cached = try await reopened.loadManifest(from: manifestURL)
        #expect(cached == loaded)
    }

    // MARK: - Resilient Retries & Cancellation Safety

    @Test func mediaWikiClientRetriesTransient5xx429AndTimeoutsButFailsFastOn404AndOffline() async throws {
        let retryAttempts = Mutex(0)
        let retryServer = StubServer { _ in
            let count = retryAttempts.withLock { value -> Int in
                value += 1
                return value
            }
            switch count {
            case 1: return .json("upstream error", status: 503)
            case 2: return .json(429, Data("rate limited".utf8), headers: ["Retry-After": "0"])
            default:
                return .json(#"{"query":{"pages":[{"title":"Test Boss","revisions":[{"*":"{{Enemy Infobox|name=Test Boss}}"}]}]}}"#)
            }
        }
        let fastRetry = CompanionRetryPolicy(maxAttempts: 3, baseDelay: .milliseconds(1), maxDelay: .milliseconds(5))
        let wiki = MediaWikiClient(session: retryServer.session, apiURL: MediaWikiClient.apiURL, retryPolicy: fastRetry)
        let article = try await wiki.article("Test Boss")
        #expect(article?.title == "Test Boss")
        #expect(retryAttempts.withLock { $0 } == 3)

        // Timeout retries once and recovers.
        let timeoutAttempts = Mutex(0)
        let timeoutServer = StubServer { _ in
            let count = timeoutAttempts.withLock { value -> Int in
                value += 1
                return value
            }
            if count == 1 { return .failure(.timedOut) }
            return .json(#"{"query":{"pages":[{"title":"Timeout Boss","revisions":[{"*":"markup"}]}]}}"#)
        }
        let timeoutWiki = MediaWikiClient(session: timeoutServer.session, apiURL: MediaWikiClient.apiURL, retryPolicy: fastRetry)
        #expect(try await timeoutWiki.article("Timeout Boss")?.title == "Timeout Boss")
        #expect(timeoutAttempts.withLock { $0 } == 2)

        // 404 and offline fail immediately without retrying.
        let notFoundServer = StubServer { _ in .json("missing", status: 404) }
        let notFoundWiki = MediaWikiClient(session: notFoundServer.session, apiURL: MediaWikiClient.apiURL, retryPolicy: fastRetry)
        await #expect(throws: CatalogError.httpStatus(404)) {
            _ = try await notFoundWiki.article("Missing")
        }
        #expect(notFoundServer.requests.count == 1)

        let offlineServer = StubServer { _ in .failure(.notConnectedToInternet) }
        let offlineWiki = MediaWikiClient(session: offlineServer.session, apiURL: MediaWikiClient.apiURL, retryPolicy: fastRetry)
        await #expect(throws: CatalogError.offline) {
            _ = try await offlineWiki.article("Offline")
        }
        #expect(offlineServer.requests.count == 1)
    }

    @Test func hoyoWikiArtworkRetriesTransient5xxAnd429ThenSucceeds() async throws {
        let directory = tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let listAttempts = Mutex(0)
        let gallery = try JSONEncoder().encode([
            "list": [["key": "Interface Animation", "img": "https://act-upload.hoyoverse.com/retry-disc.gif"]],
        ])
        let page = try JSONSerialization.data(withJSONObject: [
            "retcode": 0, "data": ["page": ["modules": [["components": [
                ["component_id": "gallery_character", "data": String(decoding: gallery, as: UTF8.self)],
            ]]]]],
        ])
        let server = StubServer { request in
            switch request.url.lastPathComponent {
            case "get_entry_page_list":
                let count = listAttempts.withLock { value -> Int in
                    value += 1
                    return value
                }
                if count == 1 { return .json("bad gateway", status: 502) }
                if count == 2 { return .json(429, Data("slow down".utf8), headers: ["Retry-After": "0"]) }
                return .json(#"{"retcode":0,"data":{"total":1,"list":[{"entry_page_id":"782","name":"Qingming Birdcage"}]}}"#)
            case "entry_page":
                return .json(200, page)
            default:
                return .failure(.resourceUnavailable)
            }
        }
        let wiki = HoYoWikiArtwork(
            session: server.session,
            directory: directory,
            retryPolicy: CompanionRetryPolicy(maxAttempts: 3, baseDelay: .milliseconds(1), maxDelay: .milliseconds(5)),
            now: { start }
        )
        let url = try await wiki.interfaceAnimation(named: "Qingming Birdcage")
        #expect(url?.absoluteString == "https://act-upload.hoyoverse.com/retry-disc.gif")
        #expect(listAttempts.withLock { $0 } == 3)
    }

    @Test func mediaWikiAndHoYoWikiRespectCancellationDuringRetryBackoff() async throws {
        let directory = tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let slowRetry = CompanionRetryPolicy(maxAttempts: 3, baseDelay: .seconds(30), maxDelay: .seconds(60))

        // MediaWiki cancellation during 30s retry sleep.
        let wikiHit = Mutex(false)
        let wikiServer = StubServer { _ in
            wikiHit.withLock { $0 = true }
            return .json("unavailable", status: 503)
        }
        let wiki = MediaWikiClient(session: wikiServer.session, apiURL: MediaWikiClient.apiURL, retryPolicy: slowRetry)
        let wikiTask = Task { try await wiki.article("Cancel Me") }
        for _ in 0..<200 where !wikiHit.withLock({ $0 }) {
            try await Task.sleep(for: .milliseconds(5))
        }
        wikiTask.cancel()
        await #expect(throws: CancellationError.self) {
            _ = try await wikiTask.value
        }
        #expect(wikiServer.requests.count == 1)

        // HoYoWiki cancellation during 30s retry sleep.
        let hoyoHit = Mutex(false)
        let hoyoServer = StubServer { _ in
            hoyoHit.withLock { $0 = true }
            return .json("unavailable", status: 503)
        }
        let hoyo = HoYoWikiArtwork(session: hoyoServer.session, directory: directory, retryPolicy: slowRetry, now: { start })
        let hoyoTask = Task { try await hoyo.interfaceAnimation(named: "Qingming Birdcage") }
        for _ in 0..<200 where !hoyoHit.withLock({ $0 }) {
            try await Task.sleep(for: .milliseconds(5))
        }
        hoyoTask.cancel()
        await #expect(throws: CancellationError.self) {
            _ = try await hoyoTask.value
        }
        #expect(hoyoServer.requests.count == 1)
    }

    @Test func companionRetryPolicyParsesTrimmedSecondsAndRFC9110HTTPDates() throws {
        let fixedNow = try Date.ISO8601FormatStyle().parse("2026-12-04T14:41:00Z")
        let policy = CompanionRetryPolicy(maxAttempts: 3, baseDelay: .milliseconds(250), maxDelay: .seconds(4))

        #expect(policy.delay(forAttempt: 1, retryAfterHeader: "  1.5  ", now: fixedNow) == .seconds(1.5))
        #expect(policy.delay(forAttempt: 1, retryAfterHeader: "0", now: fixedNow) == .zero)
        #expect(policy.delay(forAttempt: 1, retryAfterHeader: "999", now: fixedNow) == .seconds(4))
        // IMF-fixdate 3s ahead, far-future date capped at maxDelay, past date clamped to zero.
        #expect(policy.delay(forAttempt: 1, retryAfterHeader: "Fri, 04 Dec 2026 14:41:03 GMT", now: fixedNow) == .seconds(3))
        #expect(policy.delay(forAttempt: 1, retryAfterHeader: "Fri, 04 Dec 2026 15:41:00 GMT", now: fixedNow) == .seconds(4))
        #expect(policy.delay(forAttempt: 1, retryAfterHeader: "Fri, 04 Dec 2026 14:40:00 GMT", now: fixedNow) == .zero)
        // RFC 850 and asctime formats.
        #expect(policy.delay(forAttempt: 1, retryAfterHeader: "Friday, 04-Dec-26 14:41:02 GMT", now: fixedNow) == .seconds(2))
        #expect(policy.delay(forAttempt: 1, retryAfterHeader: "Fri Dec  4 14:41:01 2026", now: fixedNow) == .seconds(1))
        // Invalid or negative Retry-After falls back to exponential backoff.
        #expect(policy.delay(forAttempt: 1, retryAfterHeader: "-5", now: fixedNow) == .milliseconds(250))
        #expect(policy.delay(forAttempt: 2, retryAfterHeader: "not-a-date", now: fixedNow) == .milliseconds(500))
    }

    @Test func mediaValidatorEnforcesIHDRFirstChunkAndZeroLengthIENDForMultiChunkPNGs() {
        let signature = Data([137, 80, 78, 71, 13, 10, 26, 10])
        let validIHDR = Data([0, 0, 0, 13, 0x49, 0x48, 0x44, 0x52])
            + Data(repeating: 0, count: 13)
            + Data([0, 0, 0, 0])
        let validIDAT = Data([0, 0, 0, 4, 0x49, 0x44, 0x41, 0x54, 1, 2, 3, 4, 0, 0, 0, 0])
        let zeroLengthIEND = Data([0, 0, 0, 0, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82])
        let nonZeroIEND = Data([0, 0, 0, 2, 0x49, 0x45, 0x4E, 0x44, 0xAA, 0xBB, 0, 0, 0, 0])
        let shortIHDR = Data([0, 0, 0, 4, 0x49, 0x48, 0x44, 0x52, 0, 0, 0, 1, 0, 0, 0, 0])

        // Valid multi-chunk PNG, existing synthetic single-chunk fixture, and 8-byte signature fixture remain accepted.
        #expect(CompanionMediaValidator.format(of: signature + validIHDR + validIDAT + zeroLengthIEND) == .png)
        #expect(CompanionMediaValidator.format(of: signature + validIHDR + zeroLengthIEND) == .png)
        #expect(CompanionMediaValidator.format(of: Self.minimalPNG()) == .png)
        #expect(CompanionMediaValidator.format(of: signature) == .png)

        // Malformed PNG structures must be rejected.
        #expect(CompanionMediaValidator.format(of: signature + validIDAT + zeroLengthIEND) == nil)
        #expect(CompanionMediaValidator.format(of: signature + shortIHDR + zeroLengthIEND) == nil)
        #expect(CompanionMediaValidator.format(of: signature + validIHDR + nonZeroIEND) == nil)
        #expect(CompanionMediaValidator.format(of: signature + nonZeroIEND) == nil)
        #expect(CompanionMediaValidator.format(of: Self.minimalPNG() + Data([1, 2, 3, 4])) == nil)
    }

    // MARK: - Fixtures

    private func tempDirectory() -> URL {
        FileManager.default.temporaryDirectory.appending(path: "asset-hardening-\(UUID())", directoryHint: .isDirectory)
    }

    private static func minimalPNG() -> Data {
        // 8-byte signature + minimal 0-byte IEND chunk (length 0, type "IEND", standard CRC).
        Data([
            137, 80, 78, 71, 13, 10, 26, 10,
            0, 0, 0, 0, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
        ])
    }

    private static func minimalJPEG() -> Data {
        Data([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10, 0x4A, 0x46, 0x49, 0x46, 0x00, 0x01, 0xFF, 0xD9])
    }

    private static func minimalGIF() -> Data {
        Data("GIF89a".utf8) + Data([0x01, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00, 0x3B])
    }

    private static func minimalWebP() -> Data {
        // RIFF + payload size (12) + WEBP + VP8X + 4 bytes = 20 bytes total.
        Data("RIFF".utf8) + Data([12, 0, 0, 0]) + Data("WEBPVP8X".utf8) + Data([0, 0, 0, 0])
    }
}

@Suite(.serialized)
struct ArtManifestStaticOverlayTests {
    @Test func staticOverlayExposesNewPatchArtURLsWithoutBundledUpdate() {
        let newMaterialURL = URL(string: "https://act-webstatic.hoyoverse.com/ota/new-patch-material.png")!
        let newBossURL = URL(string: "https://act-webstatic.hoyoverse.com/ota/new-patch-boss.png")!
        let newFactionURL = URL(string: "https://act-webstatic.hoyoverse.com/ota/new-patch-faction.png")!

        defer { CodexArtwork.setManifestOverlay(nil) }
        CodexArtwork.setManifestOverlay(ArtManifest(
            factions: ["Patch 3.1 Faction": ArtManifest.Entry(primary: newFactionURL)],
            materials: ["Patch 3.1 Seal": ArtManifest.Entry(primary: newMaterialURL)],
            bosses: ["Patch 3.1 Boss": ArtManifest.Entry(primary: newBossURL)]
        ))

        #expect(CodexArtwork.materialIcon(named: "Patch 3.1 Seal") == newMaterialURL)
        #expect(CodexArtwork.icon(forFaction: "Patch 3.1 Faction") == newFactionURL)
        #expect(CodexArtwork.bossPortrait(named: "Patch 3.1 Boss") == newBossURL)
        // Bundled fallback still resolves untouched entries.
        #expect(CodexArtwork.materialIcon(named: "Tuning Calibrator")?.host() == "act-webstatic.hoyoverse.com")
    }
}
