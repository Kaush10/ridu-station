import CryptoKit
import Foundation
import Synchronization

private struct CompanionCacheDiskItem {
    let url: URL
    let size: Int
    let modifiedAt: Date
}

enum CompanionCacheLimits {
    static let defaultMaxMemoryEntries = 64
    static let defaultMaxDiskBytes = 8 * 1024 * 1024
}

private final class CompanionCacheInFlight<Entry: Sendable>: Sendable {
    let id: UUID
    let task: Task<Entry, Error>
    private let state: Mutex<(waiters: Int, cancelled: Bool)>

    init(id: UUID = UUID(), background: Bool, task: Task<Entry, Error>) {
        self.id = id
        self.task = task
        state = Mutex((waiters: background ? 1 : 0, cancelled: false))
    }

    func addWaiter() -> Bool {
        state.withLock { current in
            guard !current.cancelled else { return false }
            current.waiters += 1
            return true
        }
    }

    func removeWaiterAndCancelIfLast() {
        let shouldCancel = state.withLock { current -> Bool in
            current.waiters = max(0, current.waiters - 1)
            guard current.waiters == 0, !current.cancelled else { return false }
            current.cancelled = true
            return true
        }
        if shouldCancel {
            task.cancel()
        }
    }

    var isCancelled: Bool {
        state.withLock { $0.cancelled }
    }
}

actor CompanionCache<Value: Codable & Sendable> {
    struct Entry: Codable, Sendable {
        let value: Value
        let fetchedAt: Date
        let revision: Int?
    }

    private let directory: URL
    private let revision: Int?
    private let freshFor: TimeInterval
    private let maxMemoryEntries: Int
    private let maxDiskBytes: Int
    private let now: @Sendable () -> Date
    private var entries: [String: Entry] = [:]
    private var accessOrder: [String] = []
    private var refreshes: [String: CompanionCacheInFlight<Entry>] = [:]

    init(directory: URL, namespace: String, freshFor: TimeInterval, revision: Int? = nil,
         maxMemoryEntries: Int = CompanionCacheLimits.defaultMaxMemoryEntries,
         maxDiskBytes: Int = CompanionCacheLimits.defaultMaxDiskBytes,
         now: @escaping @Sendable () -> Date) {
        self.directory = directory.appending(path: namespace, directoryHint: .isDirectory)
        self.revision = revision
        self.freshFor = freshFor
        self.maxMemoryEntries = max(1, maxMemoryEntries)
        self.maxDiskBytes = max(0, maxDiskBytes)
        self.now = now
    }

    func value(for key: String, staleWhileRevalidate: Bool = false,
               load: @escaping @Sendable () async throws -> Value) async throws -> Value {
        try await entry(for: key, staleWhileRevalidate: staleWhileRevalidate, load: load).value
    }

    func entry(for key: String, staleWhileRevalidate: Bool = false,
               load: @escaping @Sendable () async throws -> Value) async throws -> Entry {
        let url = file(for: key)
        let kept: Entry?
        if let resident = entries[key] {
            kept = resident
            recordInMemory(key, entry: resident)
        } else if let disk = read(from: url) {
            kept = disk
            recordInMemory(key, entry: disk)
        } else {
            kept = nil
        }
        let current = kept?.revision == revision
        if let kept, current, (0..<freshFor).contains(now().timeIntervalSince(kept.fetchedAt)) {
            return kept
        }

        let returnsStale = current && kept != nil && staleWhileRevalidate
        let inFlight: CompanionCacheInFlight<Entry>
        if let running = refreshes[key], !running.isCancelled, (returnsStale || running.addWaiter()) {
            inFlight = running
        } else {
            let id = UUID()
            let task = Task { try await self.refresh(key, id: id, at: url, load: load) }
            let created = CompanionCacheInFlight(id: id, background: returnsStale, task: task)
            if !returnsStale { _ = created.addWaiter() }
            refreshes[key] = created
            inFlight = created
        }

        if let kept, returnsStale { return kept }
        do {
            let value = try await withTaskCancellationHandler {
                try await inFlight.task.value
            } onCancel: {
                inFlight.removeWaiterAndCancelIfLast()
            }
            return value
        } catch {
            if let kept, !(error is CancellationError) { return kept }
            throw error
        }
    }

    private func refresh(_ key: String, id: UUID, at url: URL, load: @Sendable () async throws -> Value) async throws -> Entry {
        defer {
            if refreshes[key]?.id == id {
                refreshes[key] = nil
            }
        }
        let value = try await load()
        try Task.checkCancellation()
        let entry = Entry(value: value, fetchedAt: now(), revision: revision)
        recordInMemory(key, entry: entry)
        if let data = try? JSONEncoder().encode(entry) {
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            if (try? data.write(to: url, options: .atomic)) != nil {
                try? FileManager.default.setAttributes([.modificationDate: entry.fetchedAt], ofItemAtPath: url.path())
                pruneDiskIfNeeded(keeping: url)
            }
        }
        return entry
    }

    private func recordInMemory(_ key: String, entry: Entry) {
        entries[key] = entry
        if let index = accessOrder.firstIndex(of: key) {
            accessOrder.remove(at: index)
        }
        accessOrder.append(key)
        while entries.count > maxMemoryEntries, !accessOrder.isEmpty {
            let evicted = accessOrder.removeFirst()
            entries.removeValue(forKey: evicted)
        }
    }

    private func pruneDiskIfNeeded(keeping protectedURL: URL) {
        let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey]
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]
        ) else { return }

        var items: [CompanionCacheDiskItem] = []
        var totalBytes = 0
        for url in urls where url.pathExtension == "json" {
            guard let values = try? url.resourceValues(forKeys: Set(keys)), values.isRegularFile == true else { continue }
            let size = values.fileSize ?? 0
            let modifiedAt = values.contentModificationDate ?? .distantPast
            items.append(CompanionCacheDiskItem(url: url, size: size, modifiedAt: modifiedAt))
            totalBytes += size
        }

        guard totalBytes > maxDiskBytes else { return }
        let protectedPath = protectedURL.standardizedFileURL.path()
        let candidates = items.sorted { lhs, rhs in
            if lhs.modifiedAt != rhs.modifiedAt { return lhs.modifiedAt < rhs.modifiedAt }
            return lhs.url.lastPathComponent < rhs.url.lastPathComponent
        }
        for item in candidates where totalBytes > maxDiskBytes {
            if item.url.standardizedFileURL.path() == protectedPath { continue }
            if (try? FileManager.default.removeItem(at: item.url)) != nil {
                totalBytes -= item.size
            }
        }
        if totalBytes > maxDiskBytes, let protected = items.first(where: { $0.url.standardizedFileURL.path() == protectedPath }),
           protected.size > maxDiskBytes {
            _ = try? FileManager.default.removeItem(at: protected.url)
        }
    }

    private func read(from url: URL) -> Entry? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoded = try? JSONDecoder().decode(Entry.self, from: data)
        if decoded != nil {
            try? FileManager.default.setAttributes([.modificationDate: now()], ofItemAtPath: url.path())
        }
        return decoded
    }

    private func file(for key: String) -> URL {
        let digest = SHA256.hash(data: Data(key.utf8))
        var hex = [UInt8]()
        hex.reserveCapacity(64)
        let digits: StaticString = "0123456789abcdef"
        let table = digits.utf8Start
        for byte in digest {
            hex.append(table[Int(byte >> 4)])
            hex.append(table[Int(byte & 0x0F)])
        }
        return directory.appending(path: String(decoding: hex, as: UTF8.self) + ".json")
    }
}
