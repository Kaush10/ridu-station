import Foundation

public struct LocalFolderBackupAdapter: BackupSyncAdapter {
    public static let folderName = "Backups"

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
        try BackupSyncError.fileStep { () throws(StoreFileError) in
            try StoreFiles.createFolder(folder)
            try StoreFiles.write(file.data, to: folder.appending(path: file.fileName))
            for stale in try backups().dropFirst(keep) {
                try StoreFiles.remove(stale)
            }
        }
        return .stored(BackupRecord(destination: .localFolder, fileName: file.fileName, at: file.exportedAt,
                                    place: .storeBackups))
    }

    public func lastBackup() async throws(BackupSyncError) -> BackupRecord? {
        guard let newest = try BackupSyncError.fileStep({ () throws(StoreFileError) in try backups().first }),
              let data = try BackupSyncError.fileStep({ () throws(StoreFileError) in try StoreFiles.read(newest) })
        else { return nil }
        let exportedAt: Date
        do {
            exportedAt = try PublicBackupCodec.exportedAt(of: data)
        } catch {
            throw .unreadableBackup(error)
        }
        return BackupRecord(destination: .localFolder, fileName: newest.lastPathComponent, at: exportedAt,
                            place: .storeBackups)
    }

    public func backups() throws(StoreFileError) -> [URL] {
        try StoreFiles.contents(of: folder)
            .filter { url in
                let name = url.lastPathComponent
                return name.hasPrefix(PublicBackupCodec.fileNamePrefix)
                    && name.hasSuffix("." + PublicBackupCodec.fileExtension)
            }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
    }
}
