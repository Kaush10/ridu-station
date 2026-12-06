import Foundation

enum PublicStoreMigration {
    static func run(from legacyFolders: [URL], into folder: URL) throws(StationPublicStoreError) {
        guard !legacyFolders.isEmpty else { return }
        do {
            try migrate(from: legacyFolders, into: folder)
        } catch let error as StationPublicStoreError {
            throw error
        } catch let error as StoreFileError {
            throw .fileSystem(error)
        } catch {
            throw .unencodable
        }
    }

    private static func migrate(from legacyFolders: [URL], into folder: URL) throws {
        let marker = folder.appending(path: ".archive-migration-v1")
        guard try StoreFiles.read(marker) == nil else { return }

        let name = StationPublicStore.archiveFileName
        let target = folder.appending(path: name)
        let sources = try legacyFolders.map { $0.appending(path: name) }.compactMap { url in
            try readArchive(url).map { (url, $0) }
        }
        if let first = sources.first {
            let existing = try readArchive(target)
            let merged = sources.dropFirst().reduce(existing?.merging(first.1) ?? first.1) {
                $0.merging($1.1)
            }
            if existing != merged {
                try publish(StoreFiles.encoder().encode(merged), to: target)
            }
            guard let persisted = try readArchive(target), persisted == merged else {
                throw StationPublicStoreError.unreadableMigrationFile(target)
            }
            for (_, legacyArchive) in sources {
                guard persisted.plans.containsSavedPlans(from: legacyArchive.plans),
                      persisted.merging(legacyArchive) == persisted else {
                    throw StationPublicStoreError.unreadableMigrationFile(target)
                }
            }
        }
        try StoreFiles.remove(stagingFile(for: target))

        for legacy in legacyFolders {
            try copyFile(PublicWidgetSnapshot.fileName, from: legacy, into: folder) {
                (try? PublicWidgetSnapshot.decode($0)) != nil
            }
            try copyFile(DocumentExportBackupAdapter.ledgerFileName, from: legacy, into: folder) {
                (try? StoreFiles.decoder().decode(BackupRecord.self, from: $0)) != nil
            }
            guard let backups = LocalFolderBackupAdapter(storeFolder: legacy, keep: 1) else { continue }
            let sharedBackups = folder.appending(path: LocalFolderBackupAdapter.folderName, directoryHint: .isDirectory)
            for backup in try backups.backups() {
                try copyFile(backup.lastPathComponent, from: backups.folder, into: sharedBackups) {
                    (try? PublicBackupCodec.decode($0)) != nil
                }
            }
        }
        for (source, _) in sources {
            try StoreFiles.remove(source)
        }
        try StoreFiles.write(Data(), to: marker)
    }

    private static func readArchive(_ url: URL) throws -> PublicArchive? {
        guard let data = try StoreFiles.read(url) else { return nil }
        if let version = StoreFiles.schemaVersion(of: data), version > PublicArchive.schemaVersion {
            throw StationPublicStoreError.newerSchema(found: version, supported: PublicArchive.schemaVersion)
        }
        guard let archive = try? StoreFiles.decoder().decode(PublicArchive.self, from: data) else {
            throw StationPublicStoreError.unreadableMigrationFile(url)
        }
        return archive
    }

    private static func copyFile(_ name: String, from legacy: URL, into folder: URL,
                                 validates: (Data) -> Bool) throws {
        let source = legacy.appending(path: name)
        guard let data = try StoreFiles.read(source), validates(data) else { return }

        let target = folder.appending(path: name)
        try StoreFiles.createFolder(folder)
        if try StoreFiles.read(target) == nil {
            try publish(data, to: target)
        }
        try StoreFiles.remove(stagingFile(for: target))
        if try StoreFiles.read(target) == data {
            try StoreFiles.remove(source)
        }
    }

    private static func stagingFile(for target: URL) -> URL {
        target.appendingPathExtension("migration.tmp")
    }

    private static func publish(_ data: Data, to target: URL) throws(StoreFileError) {
        let staging = stagingFile(for: target)
        try StoreFiles.write(data, to: staging)
        try StoreFiles.rename(staging, to: target)
    }
}
