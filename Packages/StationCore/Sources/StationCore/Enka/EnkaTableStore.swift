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
    public static let bundled: EnkaTables = {
        do throws(EnkaTablesUnreadable) {
            return try EnkaTables(directory: Bundle.module.resourceURL!.appending(path: "Bundled/Enka"))
        } catch {
            preconditionFailure("Bundled Enka table \(error.file.fileName) does not parse")
        }
    }()

    public static func cached(in cacheDirectory: URL) -> EnkaTables {
        (try? EnkaTables(directory: storeDirectory(in: cacheDirectory))) ?? bundled
    }

    public static func refreshed(session: URLSession, cacheDirectory: URL) async -> EnkaTables {
        guard let files = await download(session: session), let tables = try? EnkaTables(files: files) else {
            return cached(in: cacheDirectory)
        }
        try? store(files, in: cacheDirectory)
        return tables
    }

    private static func storeDirectory(in cacheDirectory: URL) -> URL {
        cacheDirectory.appending(path: "EnkaTables", directoryHint: .isDirectory)
    }

    private static func download(session: URLSession) async -> [EnkaTableFile: Data]? {
        await withTaskGroup(of: (EnkaTableFile, Data?).self) { group in
            for file in EnkaTableFile.allCases {
                group.addTask { (file, await fetch(file, session: session)) }
            }
            var files: [EnkaTableFile: Data] = [:]
            for await (file, data) in group {
                guard let data else {
                    group.cancelAll()
                    return nil
                }
                files[file] = data
            }
            return files
        }
    }

    private static func fetch(_ file: EnkaTableFile, session: URLSession) async -> Data? {
        var request = URLRequest(url: file.remoteURL)
        request.setValue(EnkaZZZClient.userAgent, forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await session.httpData(for: request), response.statusCode == 200 else {
            return nil
        }
        return data
    }

    private static func store(_ files: [EnkaTableFile: Data], in cacheDirectory: URL) throws {
        let manager = FileManager.default
        let target = storeDirectory(in: cacheDirectory)
        let staging = cacheDirectory.appending(path: "EnkaTables-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? manager.removeItem(at: staging) }
        try manager.createDirectory(at: staging, withIntermediateDirectories: true)
        for (file, data) in files {
            try data.write(to: staging.appending(path: file.fileName), options: .atomic)
        }
        if manager.fileExists(atPath: target.path) {
            _ = try manager.replaceItemAt(target, withItemAt: staging)
        } else {
            try manager.moveItem(at: staging, to: target)
        }
    }
}
