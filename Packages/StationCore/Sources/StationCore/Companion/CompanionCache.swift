import CryptoKit
import Foundation
import Synchronization

private struct CompanionCacheDiskItem {
    let url: URL
    let size: Int
    let modifiedAt: Date
}

/// An atomic replacement changes the directory mtime. A change between our writes means another
/// cache handle has written here, so our running byte estimate no longer bounds the disk usage.
struct CompanionDiskBudget {
    private static let writers = Mutex(())
    private var directoryChange: DispatchWallTime?
    private var lastPrune: Date?
    private var writes = 0
    private var bytes = 0

    mutating func write(_ data: Data, to url: URL, in directory: URL, at date: Date) -> Bool {
        // No other handle may publish between sampling the directory and recording our own rename.
        let written = Self.writers.withLock { _ in
            let before = Self.change(in: directory)
            guard CompanionDiskFiles.writeAtomically(data, to: url, in: directory, modifiedAt: date) else { return false }
            if before == nil || before != directoryChange { lastPrune = nil }
            directoryChange = Self.change(in: directory)
            return true
        }
        guard written else { return false }
        writes += 1
        bytes += data.count
        return true
    }

    func needsPrune(at date: Date, limit: Int) -> Bool {
        guard let lastPrune else { return true }
        return bytes > limit || writes >= CompanionCacheLimits.diskPruneWriteInterval
            || date.timeIntervalSince(lastPrune) >= CompanionCacheLimits.diskPruneTimeInterval
    }

    mutating func reconciled(bytes: Int, at date: Date) {
        self.bytes = bytes
        writes = 0
        lastPrune = date
    }

    private static func change(in directory: URL) -> DispatchWallTime? {
        var info = stat()
        guard stat(directory.path(percentEncoded: false), &info) == 0 else { return nil }
        return DispatchWallTime(timespec: info.st_mtimespec)
    }
}

enum CompanionCacheLimits {
    static let defaultMaxMemoryEntries = 64
    static let defaultMaxDiskBytes = 8 * 1024 * 1024
    static let mediaMaxDiskBytes = 64 * 1024 * 1024
    static let defaultNegativeCacheTTL: TimeInterval = 90
    static let defaultMaxConcurrentLoads = 6
    static let diskPruneWriteInterval = 16
    static let diskPruneTimeInterval: TimeInterval = 300

    static func defaultShouldNegativeCache(_ error: any Error) -> Bool {
        if error is CancellationError { return false }
        if let assetError = error as? CompanionAssetError {
            switch assetError {
            case .httpStatus(let code):
                return code == 404 || code == 410
            case .truncatedPayload:
                return false
            case .invalidPayload, .payloadTooLarge, .invalidContentType, .unsupportedURL:
                return true
            }
        }
        if let catalogError = error as? CatalogError {
            switch catalogError {
            case .httpStatus(let code):
                return code == 404 || code == 410
            case .malformed:
                return true
            case .transport(let code):
                return defaultShouldNegativeCache(URLError(code))
            default:
                return false
            }
        }
        if let wikiError = error as? EncounterWikiError {
            switch wikiError {
            case .missingArticle, .malformedArticle:
                return true
            case .invalidCycleID:
                return false
            }
        }
        if let urlError = error as? URLError {
            switch urlError.code {
            case .cannotDecodeContentData, .cannotDecodeRawData, .fileDoesNotExist,
                 .resourceUnavailable, .zeroByteResource, .unsupportedURL, .httpTooManyRedirects,
                 .redirectToNonExistentLocation:
                return true
            default:
                return false
            }
        }
        return false
    }
}

final class CompanionLoadLimiter: Sendable {
    private struct Waiter {
        let id: UUID
        let continuation: CheckedContinuation<Void, any Error>
    }

    private struct State {
        let limit: Int
        var active: Int = 0
        var waiters: [Waiter] = []
    }

    private let state: Mutex<State>

    init(limit: Int) {
        state = Mutex(State(limit: max(1, limit)))
    }

    func withPermit<T: Sendable>(_ operation: @Sendable () async throws -> T) async throws -> T {
        try await acquire()
        defer { release() }
        try Task.checkCancellation()
        return try await operation()
    }

    private func acquire() async throws {
        try Task.checkCancellation()
        let acquiredImmediately = state.withLock { current -> Bool in
            if current.active < current.limit {
                current.active += 1
                return true
            }
            return false
        }
        if acquiredImmediately { return }

        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                enum Action { case resumeOK, resumeCancelled, queued }
                let action = state.withLock { current -> Action in
                    if Task.isCancelled {
                        return .resumeCancelled
                    }
                    if current.active < current.limit {
                        current.active += 1
                        return .resumeOK
                    }
                    current.waiters.append(Waiter(id: id, continuation: continuation))
                    return .queued
                }
                switch action {
                case .resumeOK:
                    continuation.resume()
                case .resumeCancelled:
                    continuation.resume(throwing: CancellationError())
                case .queued:
                    break
                }
            }
        } onCancel: {
            let cancelled = state.withLock { current -> CheckedContinuation<Void, any Error>? in
                guard let index = current.waiters.firstIndex(where: { $0.id == id }) else { return nil }
                return current.waiters.remove(at: index).continuation
            }
            cancelled?.resume(throwing: CancellationError())
        }
    }

    private func release() {
        let next = state.withLock { current -> CheckedContinuation<Void, any Error>? in
            if !current.waiters.isEmpty {
                return current.waiters.removeFirst().continuation
            }
            current.active = max(0, current.active - 1)
            return nil
        }
        next?.resume()
    }
}

private final class CompanionCacheInFlight<Entry: Sendable>: Sendable {
    private struct Waiter {
        let id: UUID
        let continuation: CheckedContinuation<Entry, any Error>
    }

    private struct State {
        var attachedWaiters: Int
        var retainedInBackground: Bool
        var cancelled = false
        var result: Result<Entry, any Error>?
        var waiters: [Waiter] = []
        var task: Task<Void, Never>?
    }

    private enum AwaitAction {
        case resume(Result<Entry, any Error>)
        case cancel(Task<Void, Never>?)
        case queued
    }

    let id: UUID
    private let state: Mutex<State>

    init(id: UUID = UUID(), background: Bool, operation: @escaping @Sendable () async throws -> Entry) {
        self.id = id
        self.state = Mutex(State(attachedWaiters: background ? 0 : 1, retainedInBackground: background))
        let task = Task { [self] in
            let outcome: Result<Entry, any Error>
            do {
                outcome = .success(try await operation())
            } catch {
                outcome = .failure(error)
            }
            self.finish(outcome)
        }
        let shouldCancel = state.withLock { current -> Bool in
            if current.result == nil {
                current.task = task
            }
            return current.cancelled
        }
        if shouldCancel {
            task.cancel()
        }
    }

    func attach(background: Bool) -> Bool {
        state.withLock { current in
            guard !current.cancelled, current.result == nil else { return false }
            if background {
                current.retainedInBackground = true
            } else {
                current.attachedWaiters += 1
            }
            return true
        }
    }

    func awaitValue() async throws -> Entry {
        let waiterID = UUID()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Entry, any Error>) in
                let action = state.withLock { current -> AwaitAction in
                    if Task.isCancelled {
                        return .cancel(Self.detachLocked(&current))
                    }
                    if let result = current.result {
                        current.attachedWaiters = max(0, current.attachedWaiters - 1)
                        return .resume(result)
                    }
                    current.waiters.append(Waiter(id: waiterID, continuation: continuation))
                    return .queued
                }
                switch action {
                case .resume(let result):
                    continuation.resume(with: result)
                case .cancel(let taskToCancel):
                    taskToCancel?.cancel()
                    continuation.resume(throwing: CancellationError())
                case .queued:
                    break
                }
            }
        } onCancel: {
            let (continuation, taskToCancel) = state.withLock { current -> (CheckedContinuation<Entry, any Error>?, Task<Void, Never>?) in
                guard let index = current.waiters.firstIndex(where: { $0.id == waiterID }) else {
                    return (nil, nil)
                }
                let removed = current.waiters.remove(at: index).continuation
                return (removed, Self.detachLocked(&current))
            }
            taskToCancel?.cancel()
            continuation?.resume(throwing: CancellationError())
        }
    }

    private static func detachLocked(_ current: inout State) -> Task<Void, Never>? {
        current.attachedWaiters = max(0, current.attachedWaiters - 1)
        guard current.attachedWaiters == 0, !current.retainedInBackground, !current.cancelled, current.result == nil else {
            return nil
        }
        current.cancelled = true
        return current.task
    }

    private func finish(_ outcome: Result<Entry, any Error>) {
        let pending = state.withLock { current -> [Waiter] in
            current.result = outcome
            current.task = nil
            let copy = current.waiters
            current.waiters.removeAll()
            return copy
        }
        for waiter in pending {
            waiter.continuation.resume(with: outcome)
        }
    }
}

actor CompanionCache<Value: Codable & Sendable> {
    struct Entry: Codable, Sendable {
        let value: Value
        let fetchedAt: Date
        let revision: Int?
    }

    private struct NegativeEntry {
        let error: any Error
        let failedAt: Date
    }

    private let directory: URL
    private let revision: Int?
    private let freshFor: TimeInterval
    private let maxMemoryEntries: Int
    private let maxDiskBytes: Int
    private let negativeCacheTTL: TimeInterval
    private let maxNegativeEntries: Int
    private let shouldNegativeCache: @Sendable (any Error) -> Bool
    private let limiter: CompanionLoadLimiter
    private let now: @Sendable () -> Date
    private var entries: [String: Entry] = [:]
    private var accessOrder: [String] = []
    private var fileNameByKey: [String: String] = [:]
    private var lastAccessByFileName: [String: Date] = [:]
    private var negativeEntries: [String: NegativeEntry] = [:]
    private var refreshes: [String: CompanionCacheInFlight<Entry>] = [:]
    private var diskBudget = CompanionDiskBudget()

    init(directory: URL, namespace: String, freshFor: TimeInterval, revision: Int? = nil,
         maxMemoryEntries: Int = CompanionCacheLimits.defaultMaxMemoryEntries,
         maxDiskBytes: Int = CompanionCacheLimits.defaultMaxDiskBytes,
         negativeCacheTTL: TimeInterval = CompanionCacheLimits.defaultNegativeCacheTTL,
         maxConcurrentLoads: Int = CompanionCacheLimits.defaultMaxConcurrentLoads,
         shouldNegativeCache: @escaping @Sendable (any Error) -> Bool = CompanionCacheLimits.defaultShouldNegativeCache,
         now: @escaping @Sendable () -> Date) {
        self.directory = directory.appending(path: namespace, directoryHint: .isDirectory)
        self.revision = revision
        self.freshFor = freshFor
        self.maxMemoryEntries = max(1, maxMemoryEntries)
        self.maxDiskBytes = max(0, maxDiskBytes)
        self.negativeCacheTTL = max(0, negativeCacheTTL)
        self.maxNegativeEntries = max(256, max(1, maxMemoryEntries) * 4)
        self.shouldNegativeCache = shouldNegativeCache
        self.limiter = CompanionLoadLimiter(limit: maxConcurrentLoads)
        self.now = now
    }

    func value(for key: String, staleWhileRevalidate: Bool = false,
               load: @escaping @Sendable () async throws -> Value) async throws -> Value {
        try await entry(for: key, staleWhileRevalidate: staleWhileRevalidate, load: load).value
    }

    func entry(for key: String, staleWhileRevalidate: Bool = false,
               load: @escaping @Sendable () async throws -> Value) async throws -> Entry {
        let currentNow = now()
        let kept: Entry?
        if let resident = entries[key] {
            kept = resident
            recordInMemory(key, entry: resident)
            if let fileName = fileNameByKey[key] {
                lastAccessByFileName[fileName] = currentNow
            }
        } else {
            let url = file(for: key)
            if let disk = read(from: url) {
                kept = disk
                recordInMemory(key, entry: disk)
                lastAccessByFileName[url.lastPathComponent] = currentNow
            } else {
                kept = nil
            }
        }
        let current = kept?.revision == revision
        if let kept, current, (0..<freshFor).contains(currentNow.timeIntervalSince(kept.fetchedAt)) {
            return kept
        }

        if let negative = activeNegativeEntry(for: key) {
            if let kept, current { return kept }
            throw negative.error
        }

        let returnsStale = current && kept != nil && staleWhileRevalidate
        let inFlight: CompanionCacheInFlight<Entry>
        if let running = refreshes[key], running.attach(background: returnsStale) {
            inFlight = running
        } else {
            let url = file(for: key)
            let id = UUID()
            let created = CompanionCacheInFlight<Entry>(id: id, background: returnsStale) {
                try await self.refresh(key, id: id, at: url, load: load)
            }
            refreshes[key] = created
            inFlight = created
        }

        if let kept, returnsStale { return kept }
        do {
            return try await inFlight.awaitValue()
        } catch {
            if let kept, current, !(error is CancellationError) { return kept }
            throw error
        }
    }

    func purgeMemoryCache() {
        entries.removeAll()
        accessOrder.removeAll()
        fileNameByKey.removeAll()
        pruneExpiredNegativeEntries(asOf: now())
    }

    func diskUsageBytes() -> Int {
        let keys: [URLResourceKey] = [.fileSizeKey, .isRegularFileKey]
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]
        ) else { return 0 }
        var total = 0
        for url in urls where url.pathExtension == "json" {
            guard let values = try? url.resourceValues(forKeys: Set(keys)), values.isRegularFile == true else { continue }
            total += values.fileSize ?? 0
        }
        return total
    }

    var memoryEntryCount: Int { entries.count }

    private func refresh(_ key: String, id: UUID, at url: URL,
                         load: @escaping @Sendable () async throws -> Value) async throws -> Entry {
        defer {
            if refreshes[key]?.id == id {
                refreshes[key] = nil
            }
        }
        let value: Value
        do {
            value = try await limiter.withPermit {
                try await load()
            }
        } catch {
            if negativeCacheTTL > 0, !(error is CancellationError), !Task.isCancelled, shouldNegativeCache(error) {
                recordNegative(key, error: error)
            }
            throw error
        }
        try Task.checkCancellation()
        negativeEntries.removeValue(forKey: key)
        let entry = Entry(value: value, fetchedAt: now(), revision: revision)
        recordInMemory(key, entry: entry)
        if maxDiskBytes > 0, let data = try? JSONEncoder().encode(entry), data.count <= maxDiskBytes,
           diskBudget.write(data, to: url, in: directory, at: entry.fetchedAt) {
            lastAccessByFileName[url.lastPathComponent] = entry.fetchedAt
            if diskBudget.needsPrune(at: entry.fetchedAt, limit: maxDiskBytes) {
                pruneDiskIfNeeded(keeping: url, at: entry.fetchedAt)
            }
        }
        return entry
    }

    private func activeNegativeEntry(for key: String) -> NegativeEntry? {
        guard negativeCacheTTL > 0, let entry = negativeEntries[key] else { return nil }
        let elapsed = now().timeIntervalSince(entry.failedAt)
        if (0..<negativeCacheTTL).contains(elapsed) {
            return entry
        }
        negativeEntries.removeValue(forKey: key)
        return nil
    }

    private func recordNegative(_ key: String, error: any Error) {
        let current = now()
        negativeEntries[key] = NegativeEntry(error: error, failedAt: current)
        if negativeEntries.count > maxNegativeEntries {
            pruneExpiredNegativeEntries(asOf: current)
            while negativeEntries.count > maxNegativeEntries,
                  let oldest = negativeEntries.min(by: { $0.value.failedAt < $1.value.failedAt })?.key {
                negativeEntries.removeValue(forKey: oldest)
            }
        }
    }

    private func pruneExpiredNegativeEntries(asOf date: Date) {
        guard negativeCacheTTL > 0 else {
            negativeEntries.removeAll()
            return
        }
        negativeEntries = negativeEntries.filter { _, entry in
            (0..<negativeCacheTTL).contains(date.timeIntervalSince(entry.failedAt))
        }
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

    private func pruneDiskIfNeeded(keeping protectedURL: URL, at timestamp: Date) {
        let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey]
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]
        ) else {
            return
        }

        var items: [CompanionCacheDiskItem] = []
        var survivingNames: Set<String> = []
        var totalBytes = 0
        for url in urls where url.pathExtension == "json" {
            guard let values = try? url.resourceValues(forKeys: Set(keys)), values.isRegularFile == true else { continue }
            let size = values.fileSize ?? 0
            let name = url.lastPathComponent
            let diskMtime = values.contentModificationDate ?? .distantPast
            let memAccess = lastAccessByFileName[name] ?? .distantPast
            let modifiedAt = max(diskMtime, memAccess)
            items.append(CompanionCacheDiskItem(url: url, size: size, modifiedAt: modifiedAt))
            survivingNames.insert(name)
            totalBytes += size
        }

        guard totalBytes > maxDiskBytes else {
            lastAccessByFileName = lastAccessByFileName.filter { survivingNames.contains($0.key) }
            diskBudget.reconciled(bytes: totalBytes, at: timestamp)
            return
        }
        let protectedPath = protectedURL.standardizedFileURL.path(percentEncoded: false)
        let candidates = items.sorted { lhs, rhs in
            if lhs.modifiedAt != rhs.modifiedAt { return lhs.modifiedAt < rhs.modifiedAt }
            return lhs.url.lastPathComponent < rhs.url.lastPathComponent
        }
        for item in candidates where totalBytes > maxDiskBytes {
            if item.url.standardizedFileURL.path(percentEncoded: false) == protectedPath { continue }
            if (try? FileManager.default.removeItem(at: item.url)) != nil {
                survivingNames.remove(item.url.lastPathComponent)
                totalBytes -= item.size
            }
        }
        lastAccessByFileName = lastAccessByFileName.filter { survivingNames.contains($0.key) }
        diskBudget.reconciled(bytes: totalBytes, at: timestamp)
    }

    private func read(from url: URL) -> Entry? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoded = try? JSONDecoder().decode(Entry.self, from: data)
        if decoded != nil {
            try? FileManager.default.setAttributes([.modificationDate: now()], ofItemAtPath: url.path(percentEncoded: false))
        }
        return decoded
    }

    private func file(for key: String) -> URL {
        if let cached = fileNameByKey[key] {
            return directory.appending(path: cached)
        }
        let digest = SHA256.hash(data: Data(key.utf8))
        var hex = [UInt8]()
        hex.reserveCapacity(64)
        let digits: StaticString = "0123456789abcdef"
        let table = digits.utf8Start
        for byte in digest {
            hex.append(table[Int(byte >> 4)])
            hex.append(table[Int(byte & 0x0F)])
        }
        let fileName = String(decoding: hex, as: UTF8.self) + ".json"
        fileNameByKey[key] = fileName
        return directory.appending(path: fileName)
    }
}
