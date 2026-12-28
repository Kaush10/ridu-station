import Foundation
import Synchronization
import Testing
@testable import StationCore

struct CompanionCacheTests {
    @Test func oversizedRefreshPreservesOtherOfflineEntries() async throws {
        let directory = tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = CompanionCache<String>(directory: directory, namespace: "kits", freshFor: 3600,
                                           maxDiskBytes: 512, now: { StoreFixtures.now })
        _ = try await cache.value(for: "first") { "saved" }
        let large = String(repeating: "x", count: 1024)
        #expect(try await cache.value(for: "second") { large } == large)
        await cache.purgeMemoryCache()
        #expect(try await cache.value(for: "first") { throw URLError(.notConnectedToInternet) } == "saved")
    }

    @Test func revisionUpgradeNeverServesMismatchedRevisionOnOfflineOrNegativeCacheUntilRefreshSucceeds() async throws {
        let directory = tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let clock = Mutex(Date(timeIntervalSince1970: 1_800_000_000))
        func cache(_ revision: Int?) -> CompanionCache<String> {
            CompanionCache(directory: directory, namespace: "agent-kits-v1", freshFor: 604_800,
                           revision: revision, negativeCacheTTL: 90, now: { clock.withLock { $0 } })
        }
        _ = try await cache(nil).value(for: "Claret") { "saved" }
        let updated = cache(2)

        await #expect(throws: URLError.self) {
            _ = try await updated.value(for: "Claret", staleWhileRevalidate: true) {
                throw URLError(.notConnectedToInternet)
            }
        }

        let missingCalls = Mutex(0)
        await #expect(throws: CompanionAssetError.httpStatus(404)) {
            _ = try await updated.value(for: "Claret", staleWhileRevalidate: true) {
                missingCalls.withLock { $0 += 1 }
                throw CompanionAssetError.httpStatus(404)
            }
        }
        // Subsequent call inside negative-cache TTL must also throw rather than serve the mismatched revision.
        await #expect(throws: CompanionAssetError.httpStatus(404)) {
            _ = try await updated.value(for: "Claret", staleWhileRevalidate: true) {
                missingCalls.withLock { $0 += 1 }
                return "unexpected"
            }
        }
        #expect(missingCalls.withLock { $0 } == 1)

        // After negative-cache TTL expires, a live refresh upgrades the cached revision.
        clock.withLock { $0 = $0.addingTimeInterval(100) }
        let online = try await updated.value(for: "Claret", staleWhileRevalidate: true) { "corrected" }
        #expect(online == "corrected")
        let reopened = try await cache(2).value(for: "Claret") { "unnecessary reload" }
        #expect(reopened == "corrected")

        // Same-revision expired entries still serve offline fallback and during negative-cache windows.
        clock.withLock { $0 = $0.addingTimeInterval(700_000) }
        let sameRevisionOffline = try await updated.value(for: "Claret", staleWhileRevalidate: false) {
            throw URLError(.notConnectedToInternet)
        }
        #expect(sameRevisionOffline == "corrected")
        let sameRevisionMissing = try await updated.value(for: "Claret", staleWhileRevalidate: false) {
            throw CompanionAssetError.httpStatus(404)
        }
        #expect(sameRevisionMissing == "corrected")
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

    @Test func cancellingForegroundWaiterKeepsSharedRefreshAliveAfterStaleWhileRevalidateAttaches() async throws {
        let directory = tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let clock = Mutex(Date(timeIntervalSince1970: 1_800_000_000))
        let cache = CompanionCache<String>(directory: directory, namespace: "swr-shared", freshFor: 60,
                                           now: { clock.withLock { $0 } })
        #expect(try await cache.value(for: "entry") { "v1" } == "v1")
        clock.withLock { $0 = $0.addingTimeInterval(120) }

        let gate = RefreshGate()
        let loadCount = TestCounter()
        let refreshObservedCancellation = TestCounter()

        let foreground = Task {
            try await cache.value(for: "entry", staleWhileRevalidate: false) {
                loadCount.increment()
                await gate.wait()
                if Task.isCancelled {
                    refreshObservedCancellation.increment()
                    throw CancellationError()
                }
                return "v2"
            }
        }

        for _ in 0..<200 where !gate.hasWaiter {
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(gate.hasWaiter)

        // Attach a stale-while-revalidate caller to the same in-flight refresh.
        let stale = try await cache.value(for: "entry", staleWhileRevalidate: true) {
            loadCount.increment()
            return "unexpected-second-load"
        }
        #expect(stale == "v1")

        // Cancelling the foreground waiter must cancel its wait without cancelling the shared background refresh.
        foreground.cancel()
        await #expect(throws: CancellationError.self) {
            _ = try await foreground.value
        }

        gate.release()
        for _ in 0..<200 {
            let current = try await cache.value(for: "entry", staleWhileRevalidate: true) { "unexpected-third-load" }
            if current == "v2" { break }
            try await Task.sleep(for: .milliseconds(5))
        }

        let refreshed = try await cache.value(for: "entry", staleWhileRevalidate: false) { "unexpected-fourth-load" }
        #expect(refreshed == "v2")
        #expect(loadCount.value == 1)
        #expect(refreshObservedCancellation.value == 0)
    }

    @Test func cancellingOneOfTwoForegroundWaitersKeepsRefreshAliveForRemainingWaiter() async throws {
        let directory = tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = CompanionCache<String>(directory: directory, namespace: "two-waiters", freshFor: 3_600,
                                           now: { Date(timeIntervalSince1970: 1_800_000_000) })
        let gate = RefreshGate()
        let loads = TestCounter()

        let first = Task {
            try await cache.value(for: "key") {
                loads.increment()
                await gate.wait()
                return "shared-value"
            }
        }
        for _ in 0..<200 where !gate.hasWaiter {
            try await Task.sleep(for: .milliseconds(5))
        }
        let second = Task {
            try await cache.value(for: "key") {
                loads.increment()
                return "duplicate"
            }
        }
        try await Task.sleep(for: .milliseconds(15))

        first.cancel()
        await #expect(throws: CancellationError.self) {
            _ = try await first.value
        }

        gate.release()
        #expect(try await second.value == "shared-value")
        #expect(loads.value == 1)
    }

    private func tempDirectory() -> URL {
        FileManager.default.temporaryDirectory.appending(path: "companion-cache-\(UUID())", directoryHint: .isDirectory)
    }
}

private final class TestCounter: Sendable {
    private let count = Mutex(0)

    func increment() {
        count.withLock { $0 += 1 }
    }

    var value: Int {
        count.withLock { $0 }
    }
}

private final class RefreshGate: Sendable {
    private struct State: Sendable {
        var released = false
        var continuations: [CheckedContinuation<Void, Never>] = []
    }

    private let state = Mutex(State())

    var hasWaiter: Bool {
        state.withLock { !$0.continuations.isEmpty }
    }

    func wait() async {
        await withCheckedContinuation { continuation in
            let shouldResumeNow = state.withLock { current -> Bool in
                if current.released { return true }
                current.continuations.append(continuation)
                return false
            }
            if shouldResumeNow {
                continuation.resume()
            }
        }
    }

    func release() {
        let pending = state.withLock { current -> [CheckedContinuation<Void, Never>] in
            current.released = true
            let copy = current.continuations
            current.continuations.removeAll()
            return copy
        }
        for continuation in pending {
            continuation.resume()
        }
    }
}
