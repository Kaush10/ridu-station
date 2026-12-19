import Foundation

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

    private struct CacheMetadata: Codable, Sendable {
        var otaSource: URL?
        var otaETag: String?
        var fileETags: [String: String]
        var fetchedAt: Date
        var generatedAt: Date?
    }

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
        (try? EnkaTables(directory: storeDirectory(in: cacheDirectory))) ?? bundled
    }

    /// Refreshes Enka stat tables using ordered failover:
    /// OTA primary (`enka-v1.json`) -> direct upstream files -> last-known-good disk cache -> bundled snapshot.
    /// Uses conditional `If-None-Match` / `304 Not Modified` caching, atomic directory replacement,
    /// and excludes every cached file from iCloud/iTunes backup (App Store Guideline 2.23).
    public static func refreshed(session: URLSession, cacheDirectory: URL,
                                 otaURL: URL? = defaultOTAURL,
                                 now: @escaping @Sendable () -> Date = { Date() },
                                 maxFutureSkew: TimeInterval = CatalogFreshness.defaultMaxFutureSkew) async -> EnkaTables {
        let cachedState = readCachedState(in: cacheDirectory)

        if let otaURL,
           let tables = await refreshFromOTA(url: otaURL, session: session, cacheDirectory: cacheDirectory,
                                             cached: cachedState, now: now, maxFutureSkew: maxFutureSkew) {
            return tables
        }

        if let (files, fileETags) = await downloadDirect(session: session, cached: cachedState),
           let tables = try? EnkaTables(files: files) {
            let metadata = CacheMetadata(otaSource: nil, otaETag: nil, fileETags: fileETags,
                                         fetchedAt: now(), generatedAt: nil)
            try? store(files, metadata: metadata, in: cacheDirectory)
            return tables
        }

        return cachedState?.tables ?? bundled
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
        let metaURL = directory.appending(path: metadataFileName)
        let metadata = (try? Data(contentsOf: metaURL)).flatMap { try? PropertyListDecoder().decode(CacheMetadata.self, from: $0) }
        return (tables, files, metadata)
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

        if response.statusCode == 304, etag != nil, let cached {
            var metadata = cached.metadata ?? CacheMetadata(otaSource: url, otaETag: etag, fileETags: [:],
                                                            fetchedAt: now(), generatedAt: nil)
            metadata.otaSource = url
            metadata.otaETag = responseTag ?? etag
            metadata.fetchedAt = now()
            writeMetadata(metadata, in: cacheDirectory)
            return cached.tables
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
        try? store(bundle.files, metadata: metadata, in: cacheDirectory)
        return tables
    }

    static func parseOTABundle(_ data: Data) -> (files: [EnkaTableFile: Data], generatedAt: Date?)? {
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
