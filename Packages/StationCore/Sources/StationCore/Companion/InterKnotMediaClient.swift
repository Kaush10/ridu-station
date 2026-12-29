import Foundation
import Synchronization

public struct InterKnotTicket: Hashable, Codable, Sendable {
    public let year: Int
    public let month: Int
    public let fileTitle: String
    public let imageURL: URL
}

/// A day's cutout with the ticket it shows, whose geometry frames it.
public struct InterKnotPassCutout: Hashable, Sendable {
    public let ticket: InterKnotTicketCatalog.Ticket
    public let png: Data
}

public struct InterKnotMediaClient: Sendable {
    private enum DownloadOutcome: Sendable {
        case data(Data)
        case negativeFailure
        case transientFailure
    }

    private let wiki: MediaWikiClient
    private let cache: CompanionCache<InterKnotTicket>
    private let discoveries: CompanionCache<[InterKnotTicketCatalog.Ticket]>
    private let cutouts: InterKnotTicketCutoutCache
    private let preprocessedCutoutBaseURL: URL?
    private let retryPolicy: CompanionRetryPolicy
    private let now: @Sendable () -> Date

    public init(cacheDirectory: URL = .cachesDirectory.appending(path: "StationCore", directoryHint: .isDirectory),
                session: URLSession = .shared,
                apiURL: URL = URL(string: "https://zenless-zone-zero.fandom.com/api.php")!,
                now: @escaping @Sendable () -> Date = { Date() }) {
        self.init(cacheDirectory: cacheDirectory, session: session, apiURL: apiURL,
                  preprocessedCutoutBaseURL: nil, now: now)
    }

    public init(cacheDirectory: URL = .cachesDirectory.appending(path: "StationCore", directoryHint: .isDirectory),
                session: URLSession = .shared, apiURL: URL = URL(string: "https://zenless-zone-zero.fandom.com/api.php")!,
                preprocessedCutoutBaseURL: URL?, now: @escaping @Sendable () -> Date = { Date() }) {
        self.init(
            cacheDirectory: cacheDirectory,
            session: session,
            apiURL: apiURL,
            preprocessedCutoutBaseURL: preprocessedCutoutBaseURL,
            retryPolicy: .default,
            maxDiskBytes: InterKnotTicketCutoutCache.maxDiskBytes,
            negativeCacheTTL: CompanionCacheLimits.defaultNegativeCacheTTL,
            maxConcurrentLoads: CompanionCacheLimits.defaultMaxConcurrentLoads,
            now: now
        )
    }

    init(cacheDirectory: URL,
         session: URLSession,
         apiURL: URL,
         preprocessedCutoutBaseURL: URL?,
         retryPolicy: CompanionRetryPolicy,
         maxDiskBytes: Int,
         negativeCacheTTL: TimeInterval,
         maxConcurrentLoads: Int,
         now: @escaping @Sendable () -> Date) {
        self.retryPolicy = retryPolicy
        wiki = MediaWikiClient(session: session, apiURL: apiURL, retryPolicy: retryPolicy)
        cache = CompanionCache(directory: cacheDirectory, namespace: "inter-knot-ticket-v1", freshFor: 86_400,
                               negativeCacheTTL: negativeCacheTTL, maxConcurrentLoads: maxConcurrentLoads, now: now)
        discoveries = CompanionCache(directory: cacheDirectory, namespace: "inter-knot-discovery-v1", freshFor: 86_400,
                                     negativeCacheTTL: negativeCacheTTL, maxConcurrentLoads: maxConcurrentLoads, now: now)
        cutouts = InterKnotTicketCutoutCache(
            directory: cacheDirectory,
            maxDiskBytes: maxDiskBytes,
            negativeCacheTTL: negativeCacheTTL,
            maxConcurrentLoads: maxConcurrentLoads,
            now: now
        )
        self.preprocessedCutoutBaseURL = preprocessedCutoutBaseURL.flatMap(CompanionURL.https)
        self.now = now
    }

    /// The day's transparent cutout, or nil when no usable art is available.
    public func cutout(at date: Date? = nil, clock: GameClock) async -> Data? {
        await cutout(on: clock.day(containing: date ?? now()))?.png
    }

    /// The day's turn among the catalog's tickets and the uploads `prepare(after:)` has found, or nil when no usable
    /// art is available.
    public func cutout(on day: GameDay) async -> InterKnotPassCutout? {
        await cutout(for: InterKnotTicketCatalog.ticket(for: day, discovered: await discovered(in: day.month)))
    }

    /// One ticket's cutout whatever the day, or nil when no usable art is available.
    public func cutout(for ticket: InterKnotTicketCatalog.Ticket) async -> InterKnotPassCutout? {
        await png(for: ticket).map { InterKnotPassCutout(ticket: ticket, png: $0) }
    }

    /// Readies the next day's pass. Call it once the day's own is up: it asks the wiki, once a day, for uploads newer
    /// than the catalog, then saves the next cutout so the reset swaps straight to it.
    public func prepare(after day: GameDay) async {
        let next = day.adding(days: 1)
        await discover(in: next.month)
        _ = await cutout(on: next)
    }

    /// The month's uploads as last found, without asking the wiki. A failed load returns what the cache holds.
    private func discovered(in month: Int) async -> [InterKnotTicketCatalog.Ticket] {
        let found = try? await discoveries.value(for: discoveryKey(month)) { throw CatalogError.offline }
        return (found ?? []).filter { ticket in
            !InterKnotTicketCatalog.tickets.contains { $0.sourceFile == ticket.sourceFile }
        }
    }

    private func discover(in month: Int) async {
        let known = await discovered(in: month)
        do {
            _ = try await discoveries.value(for: discoveryKey(month)) {
                var tickets: [InterKnotTicketCatalog.Ticket] = []
                for upload in try await wiki.ticketUploads(in: Self.monthNames[month - 1]) {
                    if let ticket = known.first(where: { $0.stem == upload.stem }) {
                        tickets.append(ticket)
                    } else if let ticket = try await measure(upload, month: month) {
                        tickets.append(ticket)
                    }
                }
                return tickets
            }
        } catch {
            if !Task.isCancelled { StationLog.record(.media(.ticketLookupFailed)) }
        }
    }

    private func discoveryKey(_ month: Int) -> String { "\(wiki.apiURL.absoluteString)|\(month)" }

    /// Cuts out and saves a new upload. Nil when its art can't be used.
    private func measure(_ upload: InterKnotTicketUpload, month: Int) async throws -> InterKnotTicketCatalog.Ticket? {
        switch await download(Self.original(upload.url)) {
        case .data(let data):
            guard let cutout = InterKnotTicketCutoutProcessor.cutout(from: data) else {
                StationLog.record(.media(.ticketCutoutFailed))
                return nil
            }
            let ticket = InterKnotTicketCatalog.Ticket(stem: upload.stem, month: month, geometry: cutout.geometry,
                                                       sourceFile: upload.file, sourceImage: upload.url)
            _ = await cutouts.data(for: ticket) { .success(cutout.png) }
            return ticket
        case .negativeFailure:
            return nil
        case .transientFailure:
            throw CatalogError.offline
        }
    }

    private func png(for ticket: InterKnotTicketCatalog.Ticket) async -> Data? {
        await cutouts.data(for: ticket) {
            var sawTransientFailure = false
            if let base = preprocessedCutoutBaseURL {
                switch await download(base.appending(path: ticket.stem + ".png")) {
                case .data(let data):
                    if InterKnotTicketCutoutProcessor.matchesCutout(data, for: ticket) {
                        return .success(data)
                    }
                    StationLog.record(.media(.ticketCutoutInvalid))
                case .negativeFailure:
                    break
                case .transientFailure:
                    sawTransientFailure = true
                }
                if Task.isCancelled { return .transientFailure }
            }
            switch await downloadOriginal(ticket.sourceImage, for: ticket) {
            case .data(let processed):
                return .success(processed)
            case .negativeFailure:
                break
            case .transientFailure:
                sawTransientFailure = true
            }
            if Task.isCancelled { return .transientFailure }
            let file = InterKnotTicketCatalog.filePrefix + ticket.sourceFile
            let fallback: URL?
            do {
                fallback = try await wiki.imageURL(file)
            } catch {
                if !Task.isCancelled { StationLog.record(.media(.ticketLookupFailed)) }
                if error is CancellationError || !CompanionCacheLimits.defaultShouldNegativeCache(error) {
                    sawTransientFailure = true
                }
                return sawTransientFailure ? .transientFailure : .negativeFailure
            }
            if Task.isCancelled { return .transientFailure }
            guard let fallback else {
                if !Task.isCancelled { StationLog.record(.media(.ticketLookupFailed)) }
                return sawTransientFailure ? .transientFailure : .negativeFailure
            }
            switch await downloadOriginal(fallback, for: ticket) {
            case .data(let processed):
                return .success(processed)
            case .negativeFailure:
                return sawTransientFailure ? .transientFailure : .negativeFailure
            case .transientFailure:
                return .transientFailure
            }
        }
    }

    /// The requested month uses UTC. A stale ticket for that month can return while a refresh runs.
    public func ticket(at date: Date? = nil) async throws -> InterKnotTicket {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let components = calendar.dateComponents([.year, .month], from: date ?? now())
        guard let year = components.year, let month = components.month, (1...12).contains(month) else {
            throw CatalogError.malformed
        }
        let prefix = "File:Inter-Knot Membership Ticket \(Self.monthNames[month - 1])"
        return try await cache.value(for: "\(wiki.apiURL.absoluteString)|\(year)-\(month)", staleWhileRevalidate: true) {
            for title in ["\(prefix) \(year).png", "\(prefix).png"] {
                if let url = try await wiki.imageURL(title) {
                    return InterKnotTicket(year: year, month: month, fileTitle: title, imageURL: url)
                }
            }
            throw CatalogError.malformed
        }
    }

    private static let monthNames: [String] = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_US_POSIX")
        return calendar.monthSymbols
    }()

    public func purgeMemoryCache() async {
        await cache.purgeMemoryCache()
        await discoveries.purgeMemoryCache()
        await cutouts.purgeMemoryCache()
    }

    public func diskUsageBytes() async -> Int {
        await cache.diskUsageBytes() + discoveries.diskUsageBytes() + cutouts.diskUsageBytes()
    }

    private func downloadOriginal(_ url: URL, for ticket: InterKnotTicketCatalog.Ticket) async -> DownloadOutcome {
        switch await download(Self.original(url)) {
        case .data(let data):
            guard let cutout = InterKnotTicketCutoutProcessor.process(data, for: ticket) else {
                StationLog.record(.media(.ticketCutoutFailed))
                return .negativeFailure
            }
            return .data(cutout)
        case .negativeFailure:
            return .negativeFailure
        case .transientFailure:
            return .transientFailure
        }
    }

    private static func original(_ url: URL) -> URL {
        url.appending(queryItems: [.init(name: "format", value: "original")])
    }

    private func download(_ url: URL) async -> DownloadOutcome {
        guard let https = CompanionURL.https(url) else { return .negativeFailure }
        var request = URLRequest(url: https, timeoutInterval: 15)
        request.httpShouldHandleCookies = false
        request.setValue("image/png", forHTTPHeaderField: "Accept")
        request.setValue("StationCore/1.0 (Zenless Zone Zero public data client)", forHTTPHeaderField: "User-Agent")
        do {
            let (bytes, response) = try await CompanionHTTP.data(
                for: request,
                session: wiki.session,
                retryPolicy: retryPolicy
            )
            guard response.url.flatMap(CompanionURL.https) != nil else {
                StationLog.record(.media(.ticketDownloadFailed))
                return .negativeFailure
            }
            let format = try CompanionMediaValidator.validateImage(
                bytes: bytes,
                response: response,
                maxBytes: CompanionMediaValidator.defaultMaxAssetBytes
            )
            guard format == .png else {
                StationLog.record(.media(.ticketDownloadFailed))
                return .negativeFailure
            }
            return .data(bytes)
        } catch is CancellationError {
            return .transientFailure
        } catch let error as CompanionAssetError {
            if !Task.isCancelled {
                StationLog.record(.media(.ticketDownloadFailed))
            }
            return CompanionCacheLimits.defaultShouldNegativeCache(error) ? .negativeFailure : .transientFailure
        } catch {
            if !Task.isCancelled {
                StationLog.record(.media(.ticketDownloadFailed))
            }
            return .transientFailure
        }
    }
}

enum CutoutLoadResult: Sendable {
    case success(Data)
    case negativeFailure
    case transientFailure
}

private final class InFlightCutoutLoad: Sendable {
    let id: UUID
    private let onCancelLastWaiter: @Sendable () -> Void

    private struct State {
        var task: Task<Data?, Never>?
        var completed: Data??
        var waiters: Set<UUID>
        var continuations: [UUID: CheckedContinuation<Data?, Never>] = [:]
        var cancelled = false
    }

    private let state: Mutex<State>

    init(id: UUID = UUID(), initialWaiter: UUID, onCancelLastWaiter: @escaping @Sendable () -> Void) {
        self.id = id
        self.onCancelLastWaiter = onCancelLastWaiter
        self.state = Mutex(State(waiters: [initialWaiter]))
    }

    var waiterCount: Int {
        state.withLock { $0.waiters.count }
    }

    func attach(task: Task<Data?, Never>) {
        let shouldCancel = state.withLock { current -> Bool in
            guard current.completed == nil else { return false }
            current.task = task
            return current.cancelled
        }
        if shouldCancel {
            task.cancel()
        }
    }

    func addWaiter() -> UUID? {
        state.withLock { current in
            guard !current.cancelled, current.completed == nil else { return nil }
            let waiterID = UUID()
            current.waiters.insert(waiterID)
            return waiterID
        }
    }

    func wait(waiterID: UUID) async -> Data? {
        await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Data?, Never>) in
                enum WaitAction {
                    case resume(Data?)
                    case cancelAndResumeNil(Task<Data?, Never>?)
                    case suspended
                }
                let action = state.withLock { current -> WaitAction in
                    if let completed = current.completed {
                        current.waiters.remove(waiterID)
                        return .resume(completed)
                    }
                    guard current.waiters.contains(waiterID), !current.cancelled else {
                        current.waiters.remove(waiterID)
                        return .resume(nil)
                    }
                    if Task.isCancelled {
                        current.waiters.remove(waiterID)
                        if current.waiters.isEmpty {
                            current.cancelled = true
                            return .cancelAndResumeNil(current.task)
                        }
                        return .resume(nil)
                    }
                    current.continuations[waiterID] = continuation
                    return .suspended
                }
                switch action {
                case .resume(let value):
                    continuation.resume(returning: value)
                case .cancelAndResumeNil(let taskToCancel):
                    continuation.resume(returning: nil)
                    taskToCancel?.cancel()
                    onCancelLastWaiter()
                case .suspended:
                    break
                }
            }
        } onCancel: {
            cancelWaiter(waiterID)
        }
    }

    func finish(with result: Data?) {
        let waiting = state.withLock { current -> [CheckedContinuation<Data?, Never>] in
            current.completed = .some(result)
            current.task = nil
            current.waiters.removeAll()
            let pending = Array(current.continuations.values)
            current.continuations.removeAll()
            return pending
        }
        for continuation in waiting {
            continuation.resume(returning: result)
        }
    }

    private func cancelWaiter(_ waiterID: UUID) {
        let outcome = state.withLock { current -> (
            continuation: CheckedContinuation<Data?, Never>?,
            taskToCancel: Task<Data?, Never>?,
            cancelledLast: Bool
        ) in
            let continuation = current.continuations.removeValue(forKey: waiterID)
            let removed = current.waiters.remove(waiterID) != nil
            guard removed, current.completed == nil, current.waiters.isEmpty, !current.cancelled else {
                return (continuation, nil, false)
            }
            current.cancelled = true
            return (continuation, current.task, true)
        }
        outcome.continuation?.resume(returning: nil)
        if outcome.cancelledLast {
            outcome.taskToCancel?.cancel()
            onCancelLastWaiter()
        }
    }
}

actor InterKnotTicketCutoutCache {
    /// Room for every ticket in the catalog and years of new ones.
    static let maxDiskBytes = 16 * 1024 * 1024

    private static let maxMemoryEntries = 24
    private static let diskPruneWriteInterval = 16
    private static let diskPruneTimeInterval: TimeInterval = 300

    private let directory: URL
    private let maxDiskBytes: Int
    private let negativeCacheTTL: TimeInterval
    private let limiter: CompanionLoadLimiter
    private let now: @Sendable () -> Date
    private var memoryEntries: [String: Data] = [:]
    private var memoryOrder: [String] = []
    private var lastAccessByStem: [String: Date] = [:]
    private var pending: [String: InFlightCutoutLoad] = [:]
    private var negativeFailures: [String: Date] = [:]
    private var diskWritesSincePrune = 0
    private var diskBytesSincePrune = 0
    private var lastDiskPruneAt: Date?

    init(directory: URL,
         maxDiskBytes: Int = InterKnotTicketCutoutCache.maxDiskBytes,
         negativeCacheTTL: TimeInterval = CompanionCacheLimits.defaultNegativeCacheTTL,
         maxConcurrentLoads: Int = CompanionCacheLimits.defaultMaxConcurrentLoads,
         now: @escaping @Sendable () -> Date = { Date() }) {
        self.directory = directory.appending(path: "InterKnotTickets/v1", directoryHint: .isDirectory)
        self.maxDiskBytes = max(0, maxDiskBytes)
        self.negativeCacheTTL = max(0, negativeCacheTTL)
        self.limiter = CompanionLoadLimiter(limit: maxConcurrentLoads)
        self.now = now
    }

    func pendingWaiterCount(for stem: String) -> Int {
        pending[stem]?.waiterCount ?? 0
    }

    func data(for ticket: InterKnotTicketCatalog.Ticket,
              load: @Sendable @escaping () async -> CutoutLoadResult) async -> Data? {
        guard !Task.isCancelled else { return nil }
        let stem = ticket.stem
        if let inMemory = memoryEntries[stem] {
            touchMemory(stem)
            lastAccessByStem[stem] = now()
            return inMemory
        }
        if let existing = pending[stem], let waiterID = existing.addWaiter() {
            return await existing.wait(waiterID: waiterID)
        }
        let url = directory.appending(path: stem + ".png")
        if let cached = try? Data(contentsOf: url),
           CompanionMediaValidator.format(of: cached) == .png,
           InterKnotTicketCutoutProcessor.matchesCutout(cached, for: ticket) {
            let timestamp = now()
            recordMemory(stem, data: cached)
            lastAccessByStem[stem] = timestamp
            try? FileManager.default.setAttributes(
                [.modificationDate: timestamp],
                ofItemAtPath: url.path(percentEncoded: false)
            )
            return cached
        }
        if isNegativelyCached(stem) {
            return nil
        }
        guard !Task.isCancelled else { return nil }
        let id = UUID()
        let waiterID = UUID()
        let inFlight = InFlightCutoutLoad(id: id, initialWaiter: waiterID) { [weak self] in
            Task { await self?.clearPending(stem: stem, id: id) }
        }
        pending[stem] = inFlight
        let task = Task<Data?, Never> {
            let result = await self.runLoad(for: ticket, at: url, id: id, load: load)
            inFlight.finish(with: result)
            return result
        }
        inFlight.attach(task: task)
        return await inFlight.wait(waiterID: waiterID)
    }

    private func runLoad(for ticket: InterKnotTicketCatalog.Ticket,
                         at url: URL,
                         id: UUID,
                         load: @Sendable @escaping () async -> CutoutLoadResult) async -> Data? {
        let stem = ticket.stem
        defer { clearPending(stem: stem, id: id) }
        let outcome: CutoutLoadResult
        do {
            outcome = try await limiter.withPermit {
                await load()
            }
        } catch {
            return nil
        }
        if Task.isCancelled {
            return nil
        }
        switch outcome {
        case .success(let data):
            guard CompanionMediaValidator.format(of: data) == .png,
                  InterKnotTicketCutoutProcessor.matchesCutout(data, for: ticket) else {
                recordNegative(stem)
                return nil
            }
            negativeFailures.removeValue(forKey: stem)
            recordMemory(stem, data: data)
            let timestamp = now()
            lastAccessByStem[stem] = timestamp
            if maxDiskBytes > 0,
               CompanionDiskFiles.writeAtomically(data, to: url, in: directory, modifiedAt: timestamp) {
                diskWritesSincePrune &+= 1
                diskBytesSincePrune &+= data.count
                if shouldPruneDisk(at: timestamp) {
                    pruneDiskIfNeeded(keeping: url, at: timestamp)
                }
            }
            return data
        case .negativeFailure:
            if !Task.isCancelled {
                recordNegative(stem)
            }
            return nil
        case .transientFailure:
            return nil
        }
    }

    private func clearPending(stem: String, id: UUID) {
        if pending[stem]?.id == id {
            pending[stem] = nil
        }
    }

    func purgeMemoryCache() {
        memoryEntries.removeAll()
        memoryOrder.removeAll()
        let current = now()
        guard negativeCacheTTL > 0 else {
            negativeFailures.removeAll()
            return
        }
        negativeFailures = negativeFailures.filter { _, failedAt in
            (0..<negativeCacheTTL).contains(current.timeIntervalSince(failedAt))
        }
    }

    private func recordMemory(_ stem: String, data: Data) {
        memoryEntries[stem] = data
        touchMemory(stem)
        while memoryEntries.count > Self.maxMemoryEntries, !memoryOrder.isEmpty {
            let evicted = memoryOrder.removeFirst()
            memoryEntries.removeValue(forKey: evicted)
        }
    }

    private func touchMemory(_ stem: String) {
        if let index = memoryOrder.firstIndex(of: stem) {
            memoryOrder.remove(at: index)
        }
        memoryOrder.append(stem)
    }

    private func removeMemory(_ stem: String) {
        guard memoryEntries.removeValue(forKey: stem) != nil else { return }
        if let index = memoryOrder.firstIndex(of: stem) {
            memoryOrder.remove(at: index)
        }
    }

    private func shouldPruneDisk(at timestamp: Date) -> Bool {
        lastDiskPruneAt == nil
            || diskBytesSincePrune > maxDiskBytes
            || diskWritesSincePrune >= Self.diskPruneWriteInterval
            || lastDiskPruneAt.map { timestamp.timeIntervalSince($0) >= Self.diskPruneTimeInterval } == true
    }

    func diskUsageBytes() -> Int {
        let keys: [URLResourceKey] = [.fileSizeKey, .isRegularFileKey]
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]
        ) else { return 0 }
        var total = 0
        for url in urls where url.pathExtension == "png" {
            guard let values = try? url.resourceValues(forKeys: Set(keys)), values.isRegularFile == true else { continue }
            total += values.fileSize ?? 0
        }
        return total
    }

    private func isNegativelyCached(_ stem: String) -> Bool {
        guard negativeCacheTTL > 0, let failedAt = negativeFailures[stem] else { return false }
        if (0..<negativeCacheTTL).contains(now().timeIntervalSince(failedAt)) {
            return true
        }
        negativeFailures.removeValue(forKey: stem)
        return false
    }

    private func recordNegative(_ stem: String) {
        guard negativeCacheTTL > 0 else { return }
        negativeFailures[stem] = now()
    }

    private func pruneDiskIfNeeded(keeping protectedURL: URL, at timestamp: Date) {
        diskWritesSincePrune = 0
        lastDiskPruneAt = timestamp
        let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey]
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]
        ) else {
            diskBytesSincePrune = 0
            return
        }

        var items: [(url: URL, stem: String, size: Int, modifiedAt: Date)] = []
        var survivingStems: Set<String> = []
        var totalBytes = 0
        for url in urls where url.pathExtension == "png" {
            guard let values = try? url.resourceValues(forKeys: Set(keys)), values.isRegularFile == true else { continue }
            let size = values.fileSize ?? 0
            let stem = url.deletingPathExtension().lastPathComponent
            let diskMtime = values.contentModificationDate ?? .distantPast
            let memAccess = lastAccessByStem[stem] ?? .distantPast
            items.append((url, stem, size, max(diskMtime, memAccess)))
            survivingStems.insert(stem)
            totalBytes += size
        }

        guard totalBytes > maxDiskBytes else {
            lastAccessByStem = lastAccessByStem.filter { survivingStems.contains($0.key) }
            diskBytesSincePrune = totalBytes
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
                totalBytes -= item.size
                removeMemory(item.stem)
                survivingStems.remove(item.stem)
            }
        }
        if totalBytes > maxDiskBytes,
           let protected = items.first(where: { $0.url.standardizedFileURL.path(percentEncoded: false) == protectedPath }),
           protected.size > maxDiskBytes {
            if (try? FileManager.default.removeItem(at: protected.url)) != nil {
                totalBytes -= protected.size
                removeMemory(protected.stem)
                survivingStems.remove(protected.stem)
            }
        }
        lastAccessByStem = lastAccessByStem.filter { survivingStems.contains($0.key) }
        diskBytesSincePrune = totalBytes
    }
}
