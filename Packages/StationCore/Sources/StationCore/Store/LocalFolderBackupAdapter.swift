import Foundation

public struct LocalFolderBackupAdapter: BackupSyncAdapter {
    public static let folderName = "Backups"
    static let maxCollisionAttempts = 10_000

    private struct StoredBackup {
        let url: URL
        let date: Result<Date, PublicBackupError>
    }

    public let folder: URL
    public let keep: Int

    public init?(storeFolder: URL, keep: Int) {
        guard keep >= 1 else { return nil }
        folder = storeFolder.appending(path: Self.folderName, directoryHint: .isDirectory)
        self.keep = keep
    }

    public var destination: BackupDestination { .localFolder }

    public var availability: BackupAvailability { .available }

    public func deliver(_ file: PublicBackupFile) async throws(BackupSyncError) -> BackupDelivery {
        do {
            _ = try PublicBackupCodec.decode(file.data)
        } catch {
            throw .unreadableBackup(error)
        }
        let stored = try BackupSyncError.fileStep { () throws(StoreFileError) in
            try StoreFiles.createFolder(folder)
            let stored = try store(file)
            let dated = try rankedBackups().filter { (try? $0.date.get()) != nil }
            for stale in dated.dropFirst(keep) {
                try StoreFiles.remove(stale.url)
            }
            return stored
        }
        return .stored(BackupRecord(destination: .localFolder, fileName: stored.lastPathComponent, at: file.exportedAt,
                                    place: .storeBackups))
    }

    public func lastBackup() async throws(BackupSyncError) -> BackupRecord? {
        let newest = try BackupSyncError.fileStep { () throws(StoreFileError) in try rankedBackups().first }
        guard let newest else { return nil }
        let exportedAt: Date
        do {
            exportedAt = try newest.date.get()
        } catch {
            throw .unreadableBackup(error)
        }
        return BackupRecord(destination: .localFolder, fileName: newest.url.lastPathComponent, at: exportedAt,
                            place: .storeBackups)
    }

    public func backups() throws(StoreFileError) -> [URL] {
        try rankedBackups().map(\.url)
    }

    private func store(_ file: PublicBackupFile) throws(StoreFileError) -> URL {
        try store(file, maxAttempts: Self.maxCollisionAttempts) { source, destination throws(StoreFileError) in
            try StoreFiles.renameIfAbsent(source, to: destination)
        }
    }

    func store(_ file: PublicBackupFile, maxAttempts: Int,
               rename: (URL, URL) throws(StoreFileError) -> Bool) throws(StoreFileError) -> URL {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: file.exportedAt)
        let stem = PublicBackupCodec.fileNamePrefix
            + String(format: "%04d-%02d-%02d-%02d%02d%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0,
                     parts.hour ?? 0, parts.minute ?? 0, parts.second ?? 0)
        let staging = folder.appending(path: ".backup-\(UUID().uuidString).tmp")
        try StoreFiles.write(file.data, to: staging)
        defer { try? StoreFiles.remove(staging) }

        // Retention can leave gaps. Reusing one would sort this save behind an older save at the same instant.
        let ending = "." + PublicBackupCodec.fileExtension
        var collision: Int64 = 0
        for url in try StoreFiles.contents(of: folder) {
            let name = url.lastPathComponent
            guard name.hasPrefix(stem + "_"), name.hasSuffix(ending),
                  let sequence = UInt32(name.dropFirst(stem.count + 1).dropLast(ending.count)) else { continue }
            collision = max(collision, Int64(sequence) + 1)
        }
        let limit = max(1, maxAttempts)
        for _ in 0..<limit {
            let suffix = collision == 0 ? "" : String(format: "_%06lld", collision)
            let url = folder.appending(path: stem + suffix + ending)
            if try rename(staging, url) { return url }
            collision += 1
        }
        throw StoreFileError(posix: EEXIST, at: folder)
    }

    private func rankedBackups() throws(StoreFileError) -> [StoredBackup] {
        var backups: [StoredBackup] = []
        for url in try StoreFiles.contents(of: folder) {
            let name = url.lastPathComponent
            guard name.hasPrefix(PublicBackupCodec.fileNamePrefix),
                  name.hasSuffix("." + PublicBackupCodec.fileExtension),
                  let data = try StoreFiles.read(url) else { continue }
            // Only restorable archives may displace a good copy, even when the header is intact.
            let date = Result { () throws(PublicBackupError) in try PublicBackupCodec.decode(data).exportedAt }
            backups.append(StoredBackup(url: url, date: date))
        }
        return backups.sorted { lhs, rhs in
            switch (lhs.date, rhs.date) {
            case (.success(let left), .success(let right)) where left != right: left > right
            case (.success, .failure): true
            case (.failure, .success): false
            default: lhs.url.lastPathComponent.compare(rhs.url.lastPathComponent, options: .numeric) == .orderedDescending
            }
        }
    }
}
