import Foundation
import Synchronization

public enum StationPublicStoreError: Error, Hashable, Sendable {
    case newerSchema(found: Int, supported: Int)
    case fileSystem(StoreFileError)
    case unreadableMigrationFile(URL)
    case unreadableArchive(URL)
    case unencodable
    case keychain(HoYoLABVaultError)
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

    private struct FileStamp: Equatable {
        let dev: dev_t
        let ino: ino_t
        let mtimeSec: Int
        let mtimeNsec: Int
        let ctimeSec: Int
        let ctimeNsec: Int
        let size: off_t

        static func of(_ url: URL) -> FileStamp? {
            var info = stat()
            guard stat(url.path, &info) == 0 else { return nil }
            return FileStamp(dev: info.st_dev, ino: info.st_ino,
                             mtimeSec: info.st_mtimespec.tv_sec, mtimeNsec: info.st_mtimespec.tv_nsec,
                             ctimeSec: info.st_ctimespec.tv_sec, ctimeNsec: info.st_ctimespec.tv_nsec,
                             size: info.st_size)
        }
    }

    public nonisolated let folder: URL
    public nonisolated let opening: Opening
    public private(set) var archive: PublicArchive
    private var archiveData: Data?
    private var archiveStamp: FileStamp?
    private var cachedHistories: StoreFiles.CachedHistoriesBytes?
    /// The widget snapshot as last written to the folder.
    public private(set) var widget: PublicWidgetSnapshot?
    private var widgetStamp: FileStamp?
    private var changeSubscribers: [UUID: AsyncStream<Void>.Continuation] = [:]

    public init(folder: URL, migratingFrom legacyFolders: [URL] = [],
                now: @Sendable () -> Date = { Date() }) throws(StationPublicStoreError) {
        try Self.fileStep { () throws(StoreFileError) in try StoreFiles.createFolder(folder) }
        let (archive, data, archiveStamp, opening, widget, widgetStamp) = try Self.withArchiveLock(in: folder) { () throws(StationPublicStoreError) in
            try PublicStoreMigration.run(from: legacyFolders, into: folder)
            let nowInstant = now()
            let archiveStamp = FileStamp.of(folder.appending(path: Self.archiveFileName))
            let (archive, data, opening) = try Self.load(from: folder, now: nowInstant)
            let widgetURL = folder.appending(path: PublicWidgetSnapshot.fileName)
            var widgetStamp = FileStamp.of(widgetURL)
            let existing = Self.readOrQuarantineWidget(at: widgetURL, now: nowInstant)
            let facts = existing?.facts(for: archive.profiles.selectedUID) ?? .none
            let widget = PublicWidgetSnapshot(archive: archive, facts: facts)
            if widget != existing {
                do {
                    try Self.write(widget, in: folder)
                    widgetStamp = FileStamp.of(widgetURL)
                } catch {
                    StationLog.record(.store(.widgetSnapshotWriteFailed))
                    return (archive, data, archiveStamp, opening, existing, widgetStamp)
                }
            } else {
                StoreFiles.setExcludedFromBackup(true, at: widgetURL)
            }
            return (archive, data, archiveStamp, opening, widget, widgetStamp)
        }
        self.folder = folder
        self.opening = opening
        self.archive = archive
        self.archiveData = data
        self.archiveStamp = archiveStamp
        self.widget = widget
        self.widgetStamp = widgetStamp
    }

    deinit {
        for subscriber in changeSubscribers.values { subscriber.finish() }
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

    /// Yields when a commit or reload changes the archive. Each call is its own subscription.
    public func changes() -> AsyncStream<Void> {
        let (stream, continuation) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        let id = UUID()
        changeSubscribers[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { await self?.unsubscribe(id) }
        }
        return stream
    }

    private func unsubscribe(_ id: UUID) {
        changeSubscribers[id] = nil
    }

    private func notifyChangeSubscribers() {
        for subscriber in changeSubscribers.values { subscriber.yield() }
    }

    @discardableResult
    public func update<Result: Sendable>(_ change: @Sendable (inout PublicArchive) throws(PublicArchiveError) -> Result)
        throws(StationPublicStoreError) -> Result {
        try Self.withArchiveLock(in: folder) { () throws(StationPublicStoreError) in
            var next = try loadForUpdate()
            let result: Result
            do throws(PublicArchiveError) {
                result = try change(&next)
            } catch {
                throw .rejected(error)
            }
            try commit(next)
            return result
        }
    }

    public func linkHoYoLAB(_ jar: HoYoLABCookieJar, roles: [GameRole], selecting uid: GameUID,
                           in vault: PublicKeychainVault) throws(StationPublicStoreError) {
        try Self.withArchiveLock(in: folder) { () throws(StationPublicStoreError) in
            var next = try loadForUpdate()
            do throws(PublicArchiveError) {
                try next.profiles.link(roles, to: jar.accountID, selecting: uid)
            } catch {
                throw .rejected(error)
            }
            try commitSession(jar, for: jar.accountID, in: vault, with: next)
        }
    }

    public func unlinkHoYoLAB(_ account: HoYoLABAccountID, in vault: PublicKeychainVault)
        throws(StationPublicStoreError) {
        try Self.withArchiveLock(in: folder) { () throws(StationPublicStoreError) in
            var next = try loadForUpdate()
            next.profiles.unlink(account)
            try commitSession(nil, for: account, in: vault, with: next)
        }
    }

    /// Deletes the sessions no saved profile links. The Keychain outlives an uninstall, and a Replace import can drop the
    /// profile a session belonged to; either way no screen is left to sign that account out. An archive set aside as
    /// corrupt can still be restored, so it keeps its sessions.
    public func removeUnlinkedSessions(from vault: PublicKeychainVault) throws(StationPublicStoreError) {
        if case .setAsideCorruptFile = opening { return }
        try Self.withArchiveLock(in: folder) { () throws(StationPublicStoreError) in
            let linked = Set(try loadForUpdate().profiles.all.compactMap(\.linkedAccount))
            if archiveData == nil {
                let files = try Self.fileStep { () throws(StoreFileError) in try StoreFiles.contents(of: folder) }
                if files.contains(where: { $0.lastPathComponent.hasPrefix("archive.corrupt-") && $0.pathExtension == "json" }) {
                    return
                }
            }
            do throws(HoYoLABVaultError) {
                for account in try vault.accounts() where !linked.contains(account) { try vault.remove(account) }
            } catch {
                throw .keychain(error)
            }
        }
    }

    private func commitSession(_ jar: HoYoLABCookieJar?, for account: HoYoLABAccountID,
                               in vault: PublicKeychainVault, with next: PublicArchive)
        throws(StationPublicStoreError) {
        let previous: Data?
        do throws(HoYoLABVaultError) {
            previous = try vault.storedData(for: account)
            try vault.setStoredData(jar?.storedForm, for: account)
        } catch {
            throw .keychain(error)
        }
        do throws(StationPublicStoreError) {
            try commit(next)
        } catch {
            do throws(HoYoLABVaultError) {
                try vault.setStoredData(previous, for: account)
            } catch {
                StationLog.record(.auth(.sessionRestoreFailed))
            }
            throw error
        }
    }

    private func loadForUpdate() throws(StationPublicStoreError) -> PublicArchive {
        try reloadArchive(from: folder.appending(path: Self.archiveFileName))
        _ = readWidgetIfChanged()
        return archive
    }

    private func readWidgetIfChanged() -> PublicWidgetSnapshot? {
        let widgetURL = folder.appending(path: PublicWidgetSnapshot.fileName)
        let currentStamp = FileStamp.of(widgetURL)
        if let widget, let widgetStamp, currentStamp == widgetStamp {
            return widget
        }
        guard let read = PublicWidgetSnapshot.read(from: folder) else {
            widgetStamp = nil
            return nil
        }
        widget = read
        widgetStamp = currentStamp
        return read
    }

    private func commit(_ updated: PublicArchive) throws(StationPublicStoreError) {
        var next = updated
        next.absorbGuestScratchpad()
        guard next != archive else { return }
        let encoded: (data: Data, historiesCache: StoreFiles.CachedHistoriesBytes?)
        do {
            encoded = try StoreFiles.encodeArchive(next, cachedHistories: cachedHistories)
        } catch {
            throw .unencodable
        }
        let data = encoded.data
        let archiveURL = folder.appending(path: Self.archiveFileName)
        try Self.fileStep { () throws(StoreFileError) in try StoreFiles.write(data, to: archiveURL) }

        let linkChanged = archive.profiles.selected?.linkedAccount != next.profiles.selected?.linkedAccount
        let facts = widget?.facts(for: next.profiles.selectedUID, linkChanged: linkChanged) ?? .none
        archive = next
        archiveData = data
        archiveStamp = FileStamp.of(archiveURL)
        cachedHistories = encoded.historiesCache
        notifyChangeSubscribers()
        do {
            try refreshWidget(facts: facts, replacing: widget)
        } catch {
            StationLog.record(.store(.widgetSnapshotWriteFailed))
        }
    }

    /// Facts without a feed keep the last feed's events.
    public func setWidgetFacts(_ facts: PublicWidgetFacts, for profiles: PublicProfiles? = nil)
        throws(StationPublicStoreError) {
        try Self.withArchiveLock(in: folder) { () throws(StationPublicStoreError) in
            try reloadArchive(from: folder.appending(path: Self.archiveFileName))
            guard profiles.map({ $0 == archive.profiles }) ?? true else { return }
            let saved = readWidgetIfChanged()
            let previous = (saved ?? widget)?.facts(for: archive.profiles.selectedUID) ?? .none
            try refreshWidget(facts: facts.keepingFeed(of: previous), replacing: saved)
        }
    }

    /// A reset saves an empty archive and nothing removes the file, so a saved file that vanished was lost. Treating it
    /// as empty would erase the player's data here and, on the next sync, in iCloud.
    private func reloadArchive(from url: URL) throws(StationPublicStoreError) {
        let saved = archiveData
        let beforeStamp = FileStamp.of(url)
        if saved != nil, let archiveStamp, let beforeStamp, beforeStamp == archiveStamp {
            return
        }
        let data = try Self.fileStep { () throws(StoreFileError) -> Data? in
            if let data = try StoreFiles.read(url) { return data }
            guard let saved else { return nil }
            StationLog.record(.store(.fileReadFailed))
            return try StoreFiles.restoreIfMissing(saved, to: url)
        }
        guard let data, data != saved else {
            archiveStamp = beforeStamp
            return
        }
        guard var current = try StoreFiles.decodeArchive(data) else { throw .unreadableArchive(url) }
        current.absorbGuestScratchpad()
        archiveData = data
        archiveStamp = beforeStamp
        cachedHistories = nil
        guard current != archive else { return }
        archive = current
        notifyChangeSubscribers()
    }

    private func refreshWidget(facts: PublicWidgetFacts, replacing saved: PublicWidgetSnapshot?)
        throws(StationPublicStoreError) {
        let next = PublicWidgetSnapshot(archive: archive, facts: facts)
        if next != saved {
            try Self.write(next, in: folder)
            widgetStamp = FileStamp.of(folder.appending(path: PublicWidgetSnapshot.fileName))
        }
        widget = next
    }

    private static func load(from folder: URL, now: Date) throws(StationPublicStoreError)
        -> (PublicArchive, Data?, Opening) {
        let archiveURL = folder.appending(path: archiveFileName)
        guard let data = try fileStep({ () throws(StoreFileError) in try StoreFiles.read(archiveURL) }) else {
            return (PublicArchive(), nil, .fresh)
        }
        if var archive = try StoreFiles.decodeArchive(data) {
            // Migration can pair guest work with a saved profile. Settle it before a later switch changes the owner.
            archive.absorbGuestScratchpad()
            return (archive, data, .loaded)
        }
        let aside = try fileStep { () throws(StoreFileError) in
            try StoreFiles.quarantineCorruptFile(archiveURL, at: now)
        }
        StationLog.record(.store(.archiveSetAside))
        return (PublicArchive(), nil, .setAsideCorruptFile(aside))
    }

    private static func readOrQuarantineWidget(at url: URL, now: Date) -> PublicWidgetSnapshot? {
        guard let data = try? StoreFiles.read(url) else { return nil }
        if let snapshot = try? PublicWidgetSnapshot.decode(data) { return snapshot }
        _ = try? StoreFiles.quarantineCorruptFile(url, at: now)
        return nil
    }

    private static func write(_ widget: PublicWidgetSnapshot, in folder: URL) throws(StationPublicStoreError) {
        let data: Data
        do {
            data = try widget.encoded()
        } catch {
            throw .unencodable
        }
        try fileStep { () throws(StoreFileError) in
            try StoreFiles.write(data, to: folder.appending(path: PublicWidgetSnapshot.fileName),
                                 excludeFromBackup: true)
        }
    }

    private struct FolderID: Hashable {
        let device: dev_t
        let inode: ino_t
    }

    private struct FolderLock {
        let lock = NSLock()
        var users = 0
    }

    /// One lock per folder, shared by every handle in this process. Only the app opens the store. A file lock in the
    /// App Group container would get the app killed if iOS suspended it while holding one (0xdead10cc).
    private static let folderLocks = Mutex<[FolderID: FolderLock]>([:])

    private static func withArchiveLock<T>(in folder: URL, _ work: () throws(StationPublicStoreError) -> T)
        throws(StationPublicStoreError) -> T {
        var info = stat()
        guard stat(folder.path, &info) == 0 else { throw .fileSystem(StoreFileError(posix: errno, at: folder)) }
        let id = FolderID(device: info.st_dev, inode: info.st_ino)
        let lock = folderLocks.withLock { locks in
            // Count waiters before they block so nobody can replace a lock they still need.
            var entry = locks[id] ?? FolderLock()
            entry.users += 1
            locks[id] = entry
            return entry.lock
        }
        lock.lock()
        defer {
            lock.unlock()
            folderLocks.withLock { locks in
                locks[id]?.users -= 1
                if locks[id]?.users == 0 { locks[id] = nil }
            }
        }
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
