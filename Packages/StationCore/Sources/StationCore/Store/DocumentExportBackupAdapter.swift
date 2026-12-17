import Foundation

public struct DocumentExportBackupAdapter: BackupSyncAdapter {
    public static let ledgerFileName = "document-export.json"

    private let ledger: URL
    private let now: @Sendable () -> Date

    public init(storeFolder: URL, now: @escaping @Sendable () -> Date = { Date() }) {
        ledger = storeFolder.appending(path: Self.ledgerFileName)
        self.now = now
    }

    public var destination: BackupDestination { .documentExport }

    public var availability: BackupAvailability { .available }

    public func deliver(_ file: PublicBackupFile) async throws(BackupSyncError) -> BackupDelivery {
        .handOffToDocumentPicker(file)
    }

    @discardableResult
    public func recordExport(of file: PublicBackupFile, to exported: URL,
                             at time: Date) throws(BackupSyncError) -> BackupRecord {
        let record = BackupRecord(destination: .documentExport, fileName: file.fileName, at: time,
                                  place: Self.place(of: exported))
        guard let data = try? StoreFiles.encoder().encode(record) else { throw .unencodable }
        if let existing = try? StoreFiles.read(ledger),
           (try? StoreFiles.decoder().decode(BackupRecord.self, from: existing)) == nil {
            _ = try? StoreFiles.quarantineCorruptFile(ledger, at: time)
        }
        try BackupSyncError.fileStep { () throws(StoreFileError) in try StoreFiles.write(data, to: ledger) }
        return record
    }

    public func lastBackup() async throws(BackupSyncError) -> BackupRecord? {
        guard let data = try BackupSyncError.fileStep({ () throws(StoreFileError) in try StoreFiles.read(ledger) })
        else { return nil }
        guard let record = try? StoreFiles.decoder().decode(BackupRecord.self, from: data) else {
            _ = try? StoreFiles.quarantineCorruptFile(ledger, at: now())
            throw .unreadableExportLedger
        }
        return record
    }

    /// The folder as Files names it: the on-device provider's root folder is "On My iPhone".
    static func place(of exported: URL) -> BackupRecord.Place {
        let parent = exported.deletingLastPathComponent()
        let components = parent.pathComponents
        guard let drive = components.firstIndex(of: "com~apple~CloudDocs"),
              components.indices.contains(drive - 1), components[drive - 1] == "Mobile Documents"
        else {
            let folder = parent.lastPathComponent
            return .files(folder: folder == "File Provider Storage" ? BackupRecord.Place.onMyPhone : folder)
        }
        return .iCloudDrive(folder: drive == components.count - 1 ? "iCloud Drive" : parent.lastPathComponent)
    }
}
