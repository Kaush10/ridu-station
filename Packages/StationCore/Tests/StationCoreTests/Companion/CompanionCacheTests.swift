import Foundation
import Synchronization
import Testing
@testable import StationCore

struct CompanionCacheTests {
    @Test func parserUpgradeKeepsOfflineDataUntilARefreshSucceeds() async throws {
        let directory = tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        func cache(_ revision: Int?) -> CompanionCache<String> {
            CompanionCache(directory: directory, namespace: "agent-kits-v1", freshFor: 604_800,
                           revision: revision, now: { Date(timeIntervalSince1970: 1_800_000_000) })
        }
        _ = try await cache(nil).value(for: "Claret") { "saved" }
        let updated = cache(2)
        let offline = try await updated.value(for: "Claret", staleWhileRevalidate: true) {
            throw URLError(.notConnectedToInternet)
        }
        #expect(offline == "saved")
        let online = try await updated.value(for: "Claret", staleWhileRevalidate: true) { "corrected" }
        #expect(online == "corrected")
        let reopened = try await cache(2).value(for: "Claret") { "unnecessary reload" }
        #expect(reopened == "corrected")
    }

    @Test func evictsLeastRecentlyUsedMemoryEntriesBeyondCap() async throws {
        let directory = tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let clock = Mutex(Date(timeIntervalSince1970: 1_800_000_000))
        let cache = CompanionCache<String>(directory: directory, namespace: "mem-lru", freshFor: 3_600,
                                           maxMemoryEntries: 2, maxDiskBytes: 64 * 1024,
                                           now: { clock.withLock { $0 } })
        let loads = Mutex<[String]>([])

        func read(_ key: String, value: String) async throws -> String {
            try await cache.value(for: key) {
                loads.withLock { $0.append(key) }
                return value
            }
        }

        #expect(try await read("a", value: "alpha") == "alpha")
        #expect(try await read("b", value: "bravo") == "bravo")
        #expect(try await read("a", value: "alpha-new") == "alpha")
        #expect(try await read("c", value: "charlie") == "charlie")

        let namespaceDir = directory.appending(path: "mem-lru", directoryHint: .isDirectory)
        for url in try FileManager.default.contentsOfDirectory(at: namespaceDir, includingPropertiesForKeys: nil) {
            try FileManager.default.removeItem(at: url)
        }

        #expect(try await read("a", value: "reloaded-a") == "alpha")
        #expect(try await read("c", value: "reloaded-c") == "charlie")
        #expect(try await read("b", value: "reloaded-b") == "reloaded-b")
        #expect(loads.withLock { $0 } == ["a", "b", "c", "b"])
    }

    @Test func evictsOldestDiskFilesWhenDiskBudgetIsExceeded() async throws {
        let directory = tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let clock = Mutex(Date(timeIntervalSince1970: 1_800_000_000))
        let payload = String(repeating: "x", count: 400)
        let cache = CompanionCache<String>(directory: directory, namespace: "disk-cap", freshFor: 3_600,
                                           maxMemoryEntries: 8, maxDiskBytes: 1_000,
                                           now: { clock.withLock { $0 } })

        _ = try await cache.value(for: "first") { payload + "-1" }
        clock.withLock { $0 = $0.addingTimeInterval(10) }
        _ = try await cache.value(for: "second") { payload + "-2" }
        clock.withLock { $0 = $0.addingTimeInterval(10) }
        _ = try await cache.value(for: "third") { payload + "-3" }

        let namespaceDir = directory.appending(path: "disk-cap", directoryHint: .isDirectory)
        let files = try FileManager.default.contentsOfDirectory(at: namespaceDir, includingPropertiesForKeys: [.fileSizeKey])
        let totalBytes = try files.reduce(0) { sum, url in
            sum + (try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0)
        }
        #expect(totalBytes <= 1_000)
        #expect(files.count == 2)

        let fresh = CompanionCache<String>(directory: directory, namespace: "disk-cap", freshFor: 3_600,
                                           maxMemoryEntries: 8, maxDiskBytes: 1_000,
                                           now: { clock.withLock { $0 } })
        #expect(try await fresh.value(for: "second") { "reloaded-2" } == payload + "-2")
        #expect(try await fresh.value(for: "third") { "reloaded-3" } == payload + "-3")
        #expect(try await fresh.value(for: "first") { "reloaded-1" } == "reloaded-1")
    }

    @Test func cancellingSoleWaiterCancelsStuckInFlightLoadSoNextCallerSucceeds() async throws {
        let directory = tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = CompanionCache<String>(directory: directory, namespace: "cancel-inflight", freshFor: 3_600,
                                           now: { Date(timeIntervalSince1970: 1_800_000_000) })
        let started = Mutex(false)

        let first = Task {
            try await cache.value(for: "shared-key", staleWhileRevalidate: true) {
                started.withLock { $0 = true }
                try await Task.sleep(for: .seconds(60))
                return "never"
            }
        }
        for _ in 0..<200 where !started.withLock({ $0 }) {
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(started.withLock { $0 })

        first.cancel()
        let second = try await cache.value(for: "shared-key", staleWhileRevalidate: true) { "fresh" }
        #expect(second == "fresh")
    }

    private func tempDirectory() -> URL {
        FileManager.default.temporaryDirectory.appending(path: "companion-cache-\(UUID())", directoryHint: .isDirectory)
    }
}
