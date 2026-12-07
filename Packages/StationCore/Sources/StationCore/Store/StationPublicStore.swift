import Foundation
import Synchronization

public enum StationPublicStoreError: Error, Hashable, Sendable {
    case newerSchema(found: Int, supported: Int)
    case fileSystem(StoreFileError)
    case unreadableMigrationFile(URL)
    case unreadableArchive(URL)
    case unencodable
    case rejected(PublicArchiveError)
}

public actor StationPublicStore {
    public static let folderName = "StationPublic"
    public static let archiveFileName = "archive.json"

    public enum Location: Hashable, Sendable {
        case appGroup(URL)
        case applicationSupport(URL)

        public var folder: URL {
            switch self {
            case .appGroup(let folder), .applicationSupport(let folder): folder
            }
        }

        public var widgetsCanRead: Bool {
            if case .appGroup = self { true } else { false }
        }
    }

    public enum Opening: Hashable, Sendable {
        case fresh
        case loaded
        case setAsideCorruptFile(URL)
    }

    public nonisolated let folder: URL
    public nonisolated let opening: Opening
    public private(set) var archive: PublicArchive
    private var archiveData: Data?
    /// The widget snapshot as last written to the folder.
    public private(set) var widget: PublicWidgetSnapshot?

    public init(folder: URL, migratingFrom legacyFolders: [URL] = [],
                now: @Sendable () -> Date = { Date() }) throws(StationPublicStoreError) {
        try Self.fileStep { () throws(StoreFileError) in try StoreFiles.createFolder(folder) }
        let (archive, data, opening, widget) = try Self.withArchiveLock(in: folder) { () throws(StationPublicStoreError) in
            try PublicStoreMigration.run(from: legacyFolders, into: folder)
            let (archive, data, opening) = try Self.load(from: folder, now: now())
            let existing = PublicWidgetSnapshot.read(from: folder)
            let widget = PublicWidgetSnapshot(archive: archive, facts: existing?.facts ?? .none)
            if widget != existing {
                do {
                    try Self.write(widget, in: folder)
                } catch {
                    StationDiagnostics.store.error("Could not publish the initial widget snapshot")
                    return (archive, data, opening, existing)
                }
            }
            return (archive, data, opening, widget)
        }
        self.folder = folder
        self.opening = opening
        self.archive = archive
        self.archiveData = data
        self.widget = widget
    }

    public static let appGroupInfoKey = "StationPublicAppGroup"

    public static func appGroupIdentifier(in bundle: Bundle) -> String? {
        bundle.object(forInfoDictionaryKey: appGroupInfoKey) as? String
    }

    public static func location(in bundle: Bundle) -> Location {
        location(appGroupIdentifier: appGroupIdentifier(in: bundle))
    }

    public static var legacyFolders: [URL] {
        [URL.applicationSupportDirectory.appending(path: folderName, directoryHint: .isDirectory),
         URL.documentsDirectory.appending(path: folderName, directoryHint: .isDirectory),
         URL.documentsDirectory]
    }

    public static func location(appGroupIdentifier: String?,
                                containerForAppGroup: (String) -> URL? = {
                                    FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0)
                                }) -> Location {
        if let appGroupIdentifier, !appGroupIdentifier.isEmpty, let container = containerForAppGroup(appGroupIdentifier) {
            return .appGroup(container.appending(path: folderName, directoryHint: .isDirectory))
        }
        return .applicationSupport(URL.applicationSupportDirectory.appending(path: folderName,
                                                                              directoryHint: .isDirectory))
    }

    public static func migratePreferences(_ keys: [String], from previous: UserDefaults, to shared: UserDefaults) {
        for key in keys where shared.object(forKey: key) == nil {
            if let data = previous.data(forKey: key) {
                shared.set(data, forKey: key)
            }
        }
    }

    public func update(_ change: @Sendable (inout PublicArchive) throws(PublicArchiveError) -> Void)
        throws(StationPublicStoreError) {
        try Self.withArchiveLock(in: folder) { () throws(StationPublicStoreError) in
            let archiveURL = folder.appending(path: Self.archiveFileName)
            try reloadArchive(from: archiveURL)
            widget = PublicWidgetSnapshot.read(from: folder) ?? widget
            var next = archive
            do throws(PublicArchiveError) {
                try change(&next)
            } catch {
                throw .rejected(error)
            }
            if archive.profiles.selectedUID == nil, let firstUID = next.profiles.selectedUID {
                next.absorbGuestScratchpad(into: firstUID)
            }
            guard next != archive else { return }
            let data: Data
            do {
                data = try StoreFiles.encoder().encode(next)
            } catch {
                throw .unencodable
            }
            try Self.fileStep { () throws(StoreFileError) in try StoreFiles.write(data, to: archiveURL) }
            archive = next
            archiveData = data
            do {
                try refreshWidget(facts: widget?.facts ?? .none)
            } catch {
                StationDiagnostics.store.error("Could not publish the widget snapshot after saving the archive")
            }
        }
    }

    /// Facts without a feed keep the last feed's events.
    public func setWidgetFacts(_ facts: PublicWidgetFacts) throws(StationPublicStoreError) {
        try Self.withArchiveLock(in: folder) { () throws(StationPublicStoreError) in
            try reloadArchive(from: folder.appending(path: Self.archiveFileName))
            widget = PublicWidgetSnapshot.read(from: folder) ?? widget
            try refreshWidget(facts: facts.keepingFeed(of: widget?.facts ?? .none))
        }
    }

    private func reloadArchive(from url: URL) throws(StationPublicStoreError) {
        let data = try Self.fileStep { () throws(StoreFileError) in try StoreFiles.read(url) }
        guard data != archiveData else { return }
        if let data {
            guard let current = try StoreFiles.decodeArchive(data) else { throw .unreadableArchive(url) }
            archive = current
        } else {
            archive = PublicArchive()
        }
        archiveData = data
    }

    private func refreshWidget(facts: PublicWidgetFacts) throws(StationPublicStoreError) {
        let next = PublicWidgetSnapshot(archive: archive, facts: facts)
        guard next != widget else { return }
        try Self.write(next, in: folder)
        widget = next
    }

    private static func load(from folder: URL, now: Date) throws(StationPublicStoreError)
        -> (PublicArchive, Data?, Opening) {
        let archiveURL = folder.appending(path: archiveFileName)
        guard let data = try fileStep({ () throws(StoreFileError) in try StoreFiles.read(archiveURL) }) else {
            return (PublicArchive(), nil, .fresh)
        }
        if let archive = try StoreFiles.decodeArchive(data) {
            return (archive, data, .loaded)
        }
        let aside = try fileStep { () throws(StoreFileError) in try setAside(archiveURL, at: now) }
        StationDiagnostics.store.notice("Unreadable archive set aside")
        return (PublicArchive(), nil, .setAsideCorruptFile(aside))
    }

    private static func setAside(_ url: URL, at now: Date) throws(StoreFileError) -> URL {
        let stamp = Int(now.timeIntervalSince1970)
        let taken = Set(try StoreFiles.contents(of: url.deletingLastPathComponent()).map(\.lastPathComponent))
        var name = "archive.corrupt-\(stamp).json"
        var suffix = 0
        while taken.contains(name) {
            suffix += 1
            name = "archive.corrupt-\(stamp)-\(suffix).json"
        }
        let aside = url.deletingLastPathComponent().appending(path: name)
        try StoreFiles.move(url, to: aside)
        return aside
    }

    private static func write(_ widget: PublicWidgetSnapshot, in folder: URL) throws(StationPublicStoreError) {
        let data: Data
        do {
            data = try widget.encoded()
        } catch {
            throw .unencodable
        }
        try fileStep { () throws(StoreFileError) in
            try StoreFiles.write(data, to: folder.appending(path: PublicWidgetSnapshot.fileName))
        }
    }

    private struct FolderID: Hashable {
        let device: dev_t
        let inode: ino_t
    }

    /// One lock per folder, shared by every handle in this process. Only the app opens the store. A file lock in the
    /// App Group container would get the app killed if iOS suspended it while holding one (0xdead10cc).
    private static let folderLocks = Mutex<[FolderID: NSLock]>([:])

    private static func withArchiveLock<T>(in folder: URL, _ work: () throws(StationPublicStoreError) -> T)
        throws(StationPublicStoreError) -> T {
        var info = stat()
        guard stat(folder.path, &info) == 0 else { throw .fileSystem(StoreFileError(posix: errno, at: folder)) }
        let id = FolderID(device: info.st_dev, inode: info.st_ino)
        let lock = folderLocks.withLock { locks in
            if let lock = locks[id] { return lock }
            let lock = NSLock()
            locks[id] = lock
            return lock
        }
        lock.lock()
        defer { lock.unlock() }
        return try work()
    }

    private static func fileStep<T>(_ step: () throws(StoreFileError) -> T) throws(StationPublicStoreError) -> T {
        do {
            return try step()
        } catch {
            throw .fileSystem(error)
        }
    }
}
