import Foundation
import Synchronization

public struct EnkaTableLoader: Sendable {
    private enum Storage: Sendable {
        case loaded(EnkaTables)
        case loading(Task<EnkaTables, Never>)
    }

    private let storage: Storage

    init(loaded tables: EnkaTables) {
        storage = .loaded(tables)
    }

    public init(cacheDirectory: URL) {
        self.init { EnkaTables.cached(in: cacheDirectory) }
    }

    init(load: @escaping @Sendable () -> EnkaTables) {
        storage = .loading(Task.detached(priority: .userInitiated, operation: load))
    }

    public var tables: EnkaTables {
        get async {
            switch storage {
            case .loaded(let tables): tables
            case .loading(let task): await task.value
            }
        }
    }
}

extension EnkaTables {
    public static let schemaVersion = 1
    public static let defaultOTAURL = CatalogOTA.url("enka-v1.json")

    private struct CacheMetadata: Codable, Equatable, Sendable {
        var otaSource: URL?
        var otaETag: String?
        var fileETags: [String: String]
        var fetchedAt: Date
        var generatedAt: Date?
    }

    // Serialize the multi-file snapshot and publication, never the network requests.
    private static let cacheLock = Mutex(())
    private static let metadataFileName = ".meta.plist"

    public static let bundled: EnkaTables = {
        guard let resourceURL = Bundle.module.resourceURL else {
            preconditionFailure("Missing bundled resource directory for Enka tables")
        }
        do throws(EnkaTablesUnreadable) {
            return try EnkaTables(directory: resourceURL.appending(path: "Bundled/Enka"))
        } catch {
            preconditionFailure("Bundled Enka table \(error.file.fileName) does not parse")
        }
    }()

    public static func cached(in cacheDirectory: URL) -> EnkaTables {
        cacheLock.withLock { _ in
            (try? EnkaTables(directory: storeDirectory(in: cacheDirectory))) ?? bundled
        }
    }

    /// Refreshes Enka stat tables using ordered failover:
    /// OTA primary (`enka-v1.json`) -> direct upstream files -> last-known-good disk cache -> bundled snapshot.
    /// Uses conditional `If-None-Match` / `304 Not Modified` caching, atomic directory replacement,
    /// and excludes every cached file from iCloud/iTunes backup (App Store Guideline 2.23).
    public static func refreshed(session: URLSession, cacheDirectory: URL,
                                 otaURL: URL? = defaultOTAURL,
                                 now: @escaping @Sendable () -> Date = { Date() },
                                 maxFutureSkew: TimeInterval = CatalogFreshness.defaultMaxFutureSkew) async -> EnkaTables {
        let cachedState = cacheLock.withLock { _ in readCachedState(in: cacheDirectory) }

        if let otaURL,
           let tables = await refreshFromOTA(url: otaURL, session: session, cacheDirectory: cacheDirectory,
                                             cached: cachedState, now: now, maxFutureSkew: maxFutureSkew) {
            return tables
        }

        if let (files, fileETags) = await downloadDirect(session: session, cached: cachedState),
           let tables = try? EnkaTables(files: files) {
            let metadata = CacheMetadata(otaSource: nil, otaETag: nil, fileETags: fileETags,
                                         fetchedAt: now(), generatedAt: nil)
            return publish(tables, files: files, metadata: metadata, replacing: cachedState?.metadata, in: cacheDirectory)
        }

        return cacheLock.withLock { _ in
            if readMetadata(in: cacheDirectory) != cachedState?.metadata,
               let latest = readCachedState(in: cacheDirectory) { return latest.tables }
            return cachedState?.tables ?? bundled
        }
    }

    static func storeDirectory(in cacheDirectory: URL) -> URL {
        cacheDirectory.appending(path: "EnkaTables", directoryHint: .isDirectory)
    }

    private static func readCachedState(in cacheDirectory: URL)
        -> (tables: EnkaTables, files: [EnkaTableFile: Data], metadata: CacheMetadata?)? {
        let directory = storeDirectory(in: cacheDirectory)
        var files: [EnkaTableFile: Data] = [:]
        for file in EnkaTableFile.allCases {
            guard let data = try? Data(contentsOf: directory.appending(path: file.fileName)) else { return nil }
            files[file] = data
        }
        guard let tables = try? EnkaTables(files: files) else { return nil }
        return (tables, files, readMetadata(in: cacheDirectory))
    }

    private static func readMetadata(in cacheDirectory: URL) -> CacheMetadata? {
        let url = storeDirectory(in: cacheDirectory).appending(path: metadataFileName)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? PropertyListDecoder().decode(CacheMetadata.self, from: data)
    }

    private static func refreshFromOTA(
        url: URL, session: URLSession, cacheDirectory: URL,
        cached: (tables: EnkaTables, files: [EnkaTableFile: Data], metadata: CacheMetadata?)?,
        now: @Sendable () -> Date, maxFutureSkew: TimeInterval
    ) async -> EnkaTables? {
        let etag = cached?.metadata?.otaSource == url ? cached?.metadata?.otaETag : nil
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.setValue(EnkaZZZClient.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(etag, forHTTPHeaderField: "If-None-Match")
        guard let (data, response) = try? await session.httpData(for: request) else { return nil }
        let responseTag = response.value(forHTTPHeaderField: "ETag")

        if response.statusCode == 304, etag != nil, let cached, var metadata = cached.metadata {
            metadata.otaETag = responseTag ?? etag
            metadata.fetchedAt = now()
            return publish(cached.tables, files: nil, metadata: metadata, replacing: cached.metadata, in: cacheDirectory)
        }

        guard (200..<300).contains(response.statusCode),
              let bundle = parseOTABundle(data)
        else { return nil }

        let fetchedAt = now()
        if let generatedAt = bundle.generatedAt {
            guard (try? CatalogFreshness.validate(remote: generatedAt, current: cached?.metadata?.generatedAt,
                                                  now: fetchedAt, maxFutureSkew: maxFutureSkew)) != nil
            else { return nil }
        }
        guard let tables = try? EnkaTables(files: bundle.files) else { return nil }
        let metadata = CacheMetadata(otaSource: url, otaETag: responseTag, fileETags: [:],
                                     fetchedAt: fetchedAt, generatedAt: bundle.generatedAt)
        return publish(tables, files: bundle.files, metadata: metadata, replacing: cached?.metadata, in: cacheDirectory)
    }

    static func parseOTABundle(_ data: Data) -> (files: [EnkaTableFile: Data], generatedAt: Date?)? {
        if let fast = parseOTABundleFast(data) {
            return fast
        }
        return parseOTABundleFallback(data)
    }

    private static func parseOTABundleFallback(_ data: Data) -> (files: [EnkaTableFile: Data], generatedAt: Date?)? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        if let rawVersion = object["schemaVersion"] {
            guard let number = rawVersion as? NSNumber,
                  CFGetTypeID(number) != CFBooleanGetTypeID(),
                  !CFNumberIsFloatType(number),
                  let version = Int(exactly: number),
                  version == Self.schemaVersion
            else { return nil }
        }
        let generatedAt: Date?
        if let rawGeneratedAt = object["generatedAt"], !(rawGeneratedAt is NSNull) {
            guard let rawDate = rawGeneratedAt as? String,
                  let parsed = parseISO8601(rawDate)
            else { return nil }
            generatedAt = parsed
        } else {
            generatedAt = nil
        }
        guard let rawFiles = (object["tables"] ?? object["files"]) as? [String: Any] else { return nil }
        var files: [EnkaTableFile: Data] = [:]
        for file in EnkaTableFile.allCases {
            let stem = file.fileName.hasSuffix(".json") ? String(file.fileName.dropLast(5)) : file.rawValue
            guard let entry = rawFiles[file.fileName] ?? rawFiles[file.rawValue] ?? rawFiles[stem] else { return nil }
            if let text = entry as? String {
                files[file] = Data(text.utf8)
            } else if JSONSerialization.isValidJSONObject(entry),
                      let encoded = try? JSONSerialization.data(withJSONObject: entry) {
                files[file] = encoded
            } else {
                return nil
            }
        }
        return (files, generatedAt)
    }

    /// Slices raw UTF-8 table payloads directly from `enka-v1.json` without parsing and re-serializing all 8 tables
    /// through `JSONSerialization`. Returns `nil` to fall back if keys use JSON escapes or unexpected syntax.
    private static func parseOTABundleFast(_ data: Data) -> (files: [EnkaTableFile: Data], generatedAt: Date?)? {
        data.withUnsafeBytes { raw -> (files: [EnkaTableFile: Data], generatedAt: Date?)? in
            let base = data.startIndex
            let bytes = raw.bindMemory(to: UInt8.self)
            let count = bytes.count
            var i = 0

            @inline(__always) func skipWS() {
                while i < count {
                    let b = bytes[i]
                    if b == 0x20 || b == 0x09 || b == 0x0A || b == 0x0D { i &+= 1 } else { break }
                }
            }

            // Reads an unescaped JSON string key; returns nil if escaped or malformed (fallback handles escapes).
            func readPlainKey() -> String? {
                guard i < count, bytes[i] == 0x22 else { return nil }
                i &+= 1
                let start = i
                while i < count {
                    let b = bytes[i]
                    if b == 0x22 {
                        let key = String(decoding: UnsafeBufferPointer(start: bytes.baseAddress?.advanced(by: start), count: i - start), as: UTF8.self)
                        i &+= 1
                        return key
                    }
                    if b == 0x5C || b < 0x20 { return nil }
                    i &+= 1
                }
                return nil
            }

            // Advances past any JSON value, returning its byte range.
            func scanValue() -> Range<Int>? {
                skipWS()
                guard i < count else { return nil }
                let start = i
                let first = bytes[i]
                if first == 0x7B || first == 0x5B { // '{' or '['
                    var depth = 0
                    var inString = false
                    var escaped = false
                    while i < count {
                        let b = bytes[i]
                        if inString {
                            if escaped { escaped = false }
                            else if b == 0x5C { escaped = true }
                            else if b == 0x22 { inString = false }
                        } else if b == 0x22 {
                            inString = true
                        } else if b == 0x7B || b == 0x5B {
                            depth &+= 1
                        } else if b == 0x7D || b == 0x5D {
                            depth &-= 1
                            if depth == 0 {
                                i &+= 1
                                return start..<i
                            }
                        }
                        i &+= 1
                    }
                    return nil
                } else if first == 0x22 { // '"'
                    i &+= 1
                    var escaped = false
                    while i < count {
                        let b = bytes[i]
                        if escaped { escaped = false }
                        else if b == 0x5C { escaped = true }
                        else if b == 0x22 {
                            i &+= 1
                            return start..<i
                        }
                        i &+= 1
                    }
                    return nil
                } else {
                    while i < count {
                        let b = bytes[i]
                        if b == 0x2C || b == 0x7D || b == 0x5D || b == 0x20 || b == 0x09 || b == 0x0A || b == 0x0D {
                            break
                        }
                        i &+= 1
                    }
                    return i > start ? start..<i : nil
                }
            }

            func scanObjectEntries(at range: Range<Int>) -> [String: Range<Int>]? {
                var j = range.lowerBound
                let end = range.upperBound
                guard j < end, bytes[j] == 0x7B else { return nil }
                j &+= 1
                var entries: [String: Range<Int>] = [:]
                while true {
                    while j < end && (bytes[j] == 0x20 || bytes[j] == 0x09 || bytes[j] == 0x0A || bytes[j] == 0x0D) { j &+= 1 }
                    guard j < end else { return nil }
                    if bytes[j] == 0x7D { return entries }
                    let saved = i
                    i = j
                    guard let key = readPlainKey() else { return nil }
                    skipWS()
                    guard i < end, bytes[i] == 0x3A else { return nil }
                    i &+= 1
                    guard let valueRange = scanValue(), valueRange.upperBound <= end else { return nil }
                    entries[key] = valueRange
                    skipWS()
                    j = i
                    i = saved
                    guard j < end else { return nil }
                    if bytes[j] == 0x2C {
                        j &+= 1
                        continue
                    } else if bytes[j] == 0x7D {
                        return entries
                    } else {
                        return nil
                    }
                }
            }

            skipWS()
            guard i < count, bytes[i] == 0x7B else { return nil }
            i &+= 1
            var schemaRange: Range<Int>?
            var generatedAtRange: Range<Int>?
            var tablesRange: Range<Int>?
            var filesRange: Range<Int>?

            while true {
                skipWS()
                guard i < count else { return nil }
                if bytes[i] == 0x7D { i &+= 1; break }
                guard let key = readPlainKey() else { return nil }
                skipWS()
                guard i < count, bytes[i] == 0x3A else { return nil }
                i &+= 1
                guard let valueRange = scanValue() else { return nil }
                switch key {
                case "schemaVersion": schemaRange = valueRange
                case "generatedAt": generatedAtRange = valueRange
                case "tables": tablesRange = valueRange
                case "files": filesRange = valueRange
                default: break
                }
                skipWS()
                guard i < count else { return nil }
                if bytes[i] == 0x2C {
                    i &+= 1
                } else if bytes[i] == 0x7D {
                    i &+= 1
                    break
                } else {
                    return nil
                }
            }
            skipWS()
            guard i == count else { return nil }

            if let schemaRange {
                let slice = UnsafeBufferPointer(start: bytes.baseAddress?.advanced(by: schemaRange.lowerBound),
                                                count: schemaRange.count)
                var value = 0
                guard !slice.isEmpty else { return nil }
                for b in slice {
                    guard (b &- 0x30) <= 9 else { return nil }
                    let (scaled, ov1) = value.multipliedReportingOverflow(by: 10)
                    let (next, ov2) = scaled.addingReportingOverflow(Int(b &- 0x30))
                    guard !ov1, !ov2 else { return nil }
                    value = next
                }
                guard value == Self.schemaVersion else { return nil }
            }

            let generatedAt: Date?
            if let generatedAtRange {
                let first = bytes[generatedAtRange.lowerBound]
                if generatedAtRange.count == 4 && first == 0x6E
                    && bytes[generatedAtRange.lowerBound + 1] == 0x75
                    && bytes[generatedAtRange.lowerBound + 2] == 0x6C
                    && bytes[generatedAtRange.lowerBound + 3] == 0x6C {
                    generatedAt = nil
                } else if first == 0x22 {
                    let sub = data[(base + generatedAtRange.lowerBound)..<(base + generatedAtRange.upperBound)]
                    guard let rawDate = try? JSONDecoder().decode(String.self, from: sub),
                          let parsed = parseISO8601(rawDate) else { return nil }
                    generatedAt = parsed
                } else {
                    return nil
                }
            } else {
                generatedAt = nil
            }

            guard let mapRange = tablesRange ?? filesRange,
                  let rawEntries = scanObjectEntries(at: mapRange) else { return nil }

            var files: [EnkaTableFile: Data] = [:]
            files.reserveCapacity(EnkaTableFile.allCases.count)
            for file in EnkaTableFile.allCases {
                let stem = file.fileName.hasSuffix(".json") ? String(file.fileName.dropLast(5)) : file.rawValue
                guard let valueRange = rawEntries[file.fileName] ?? rawEntries[file.rawValue] ?? rawEntries[stem] else {
                    return nil
                }
                let first = bytes[valueRange.lowerBound]
                let slice = data[(base + valueRange.lowerBound)..<(base + valueRange.upperBound)]
                if first == 0x22 {
                    guard let text = try? JSONDecoder().decode(String.self, from: slice) else { return nil }
                    files[file] = Data(text.utf8)
                } else if first == 0x7B || first == 0x5B {
                    files[file] = Data(slice)
                } else {
                    return nil
                }
            }
            return (files, generatedAt)
        }
    }

    private static func parseISO8601(_ value: String) -> Date? {
        if let date = try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(value) {
            return date
        }
        return try? Date.ISO8601FormatStyle().parse(value)
    }

    private static func downloadDirect(
        session: URLSession,
        cached: (tables: EnkaTables, files: [EnkaTableFile: Data], metadata: CacheMetadata?)?
    ) async -> ([EnkaTableFile: Data], [String: String])? {
        await withTaskGroup(of: (EnkaTableFile, Data?, String?).self) { group in
            for file in EnkaTableFile.allCases {
                let cachedBytes = cached?.files[file]
                let cachedETag = cachedBytes != nil ? cached?.metadata?.fileETags[file.fileName] : nil
                group.addTask {
                    let result = await fetch(file, session: session, cachedBytes: cachedBytes, etag: cachedETag)
                    return (file, result?.0, result?.1)
                }
            }
            var files: [EnkaTableFile: Data] = [:]
            var etags: [String: String] = [:]
            for await (file, data, etag) in group {
                guard let data else {
                    group.cancelAll()
                    return nil
                }
                files[file] = data
                if let etag { etags[file.fileName] = etag }
            }
            return (files, etags)
        }
    }

    private static func fetch(_ file: EnkaTableFile, session: URLSession,
                              cachedBytes: Data?, etag: String?) async -> (Data, String?)? {
        var request = URLRequest(url: file.remoteURL, cachePolicy: .reloadIgnoringLocalCacheData)
        request.setValue(EnkaZZZClient.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(etag, forHTTPHeaderField: "If-None-Match")
        guard let (data, response) = try? await session.httpData(for: request) else {
            return nil
        }
        let responseTag = response.value(forHTTPHeaderField: "ETag")
        if response.statusCode == 304, etag != nil, let cachedBytes {
            return (cachedBytes, responseTag ?? etag)
        }
        guard response.statusCode == 200 else { return nil }
        return (data, responseTag)
    }

    private static func publish(_ tables: EnkaTables, files: [EnkaTableFile: Data]?, metadata: CacheMetadata,
                                replacing original: CacheMetadata?, in cacheDirectory: URL) -> EnkaTables {
        cacheLock.withLock { _ in
            // A 304 validates only the snapshot we requested. An overlapping download can
            // supersede a changed cache only when its generation is demonstrably newer.
            if let current = readMetadata(in: cacheDirectory), current != original,
               let latest = readCachedState(in: cacheDirectory) {
                guard files != nil, let incoming = metadata.generatedAt, let saved = current.generatedAt,
                      incoming > saved else { return latest.tables }
            }
            if let files {
                try? store(files, metadata: metadata, in: cacheDirectory)
            } else {
                writeMetadata(metadata, in: cacheDirectory)
            }
            return tables
        }
    }

    private static func writeMetadata(_ metadata: CacheMetadata, in cacheDirectory: URL) {
        let target = storeDirectory(in: cacheDirectory)
        let metaURL = target.appending(path: metadataFileName)
        if let encoded = try? PropertyListEncoder().encode(metadata) {
            try? CatalogCache.writeAtomically(encoded, to: metaURL)
            CatalogCache.excludeFromBackup(target)
        }
    }

    private static func store(_ files: [EnkaTableFile: Data], metadata: CacheMetadata, in cacheDirectory: URL) throws {
        let manager = FileManager.default
        let target = storeDirectory(in: cacheDirectory)
        let staging = cacheDirectory.appending(path: "EnkaTables-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? manager.removeItem(at: staging) }
        try manager.createDirectory(at: staging, withIntermediateDirectories: true)
        CatalogCache.excludeFromBackup(staging)
        for (file, data) in files {
            let fileURL = staging.appending(path: file.fileName)
            try data.write(to: fileURL, options: .atomic)
            CatalogCache.excludeFromBackup(fileURL)
        }
        let metaURL = staging.appending(path: metadataFileName)
        try PropertyListEncoder().encode(metadata).write(to: metaURL, options: .atomic)
        CatalogCache.excludeFromBackup(metaURL)
        if manager.fileExists(atPath: target.path) {
            _ = try manager.replaceItemAt(target, withItemAt: staging)
        } else {
            try manager.moveItem(at: staging, to: target)
        }
        CatalogCache.excludeFromBackup(target)
        for file in EnkaTableFile.allCases {
            CatalogCache.excludeFromBackup(target.appending(path: file.fileName))
        }
        CatalogCache.excludeFromBackup(target.appending(path: metadataFileName))
    }
}
