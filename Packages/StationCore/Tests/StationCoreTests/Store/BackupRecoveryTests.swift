import Foundation
import Testing
@testable import StationCore

struct BackupRecoveryTests {
    private let now = StoreFixtures.now

    @Test func aReadableHeaderCannotDisplaceARestorableBackup() async throws {
        let folder = TemporaryFolder()
        let local = try #require(LocalFolderBackupAdapter(storeFolder: folder.url, keep: 2))
        let good = try PublicBackupCodec.export(StoreFixtures.archiveWithProfile(), exportedAt: now, timeZone: .gmt)
        _ = try await local.deliver(good)
        let original = try #require(local.backups().first)
        let damaged = try damagedFile()
        let broken = local.folder.appending(path: damaged.fileName)
        try StoreFiles.write(damaged.data, to: broken)
        let staging = local.folder.appending(path: ".backup-interrupted.tmp")
        try StoreFiles.write(Data(good.data.prefix(20)), to: staging)

        #expect(try await local.lastBackup()?.at == now)
        let next = try PublicBackupCodec.export(PublicArchive(), exportedAt: now.addingTimeInterval(1), timeZone: .gmt)
        _ = try await local.deliver(next)

        #expect(try await local.lastBackup()?.at == next.exportedAt)
        #expect(try local.backups().dropFirst().map(\.lastPathComponent) == [original.lastPathComponent, damaged.fileName])
        #expect(try Data(contentsOf: original) == good.data)
        #expect(try Data(contentsOf: broken) == damaged.data)
    }

    @Test func anUnreadableLocalDeliveryDoesNotPublishOrPrune() async throws {
        let folder = TemporaryFolder()
        let local = try #require(LocalFolderBackupAdapter(storeFolder: folder.url, keep: 1))
        let good = try PublicBackupCodec.export(StoreFixtures.archiveWithProfile(), exportedAt: now, timeZone: .gmt)
        _ = try await local.deliver(good)
        let original = try local.backups()
        let damaged = try damagedFile()
        await #expect(throws: BackupSyncError.unreadableBackup(.unreadable)) { try await local.deliver(damaged) }
        #expect(try local.backups() == original)
    }

    @Test func equalTimestampsKeepTheLatestSaveAfterEarlierNamesArePruned() async throws {
        let folder = TemporaryFolder()
        let local = try #require(LocalFolderBackupAdapter(storeFolder: folder.url, keep: 1))
        let good = try PublicBackupCodec.export(StoreFixtures.archiveWithProfile(), exportedAt: now, timeZone: .gmt)
        let empty = try PublicBackupCodec.export(PublicArchive(), exportedAt: now, timeZone: .gmt)
        for file in [good, empty, good] {
            let delivery = try await local.deliver(file)
            let retained = try local.backups()
            #expect(retained.count == 1)
            let current = try #require(retained.first)
            #expect(try Data(contentsOf: current) == file.data)
            let last = try #require(try await local.lastBackup())
            #expect(delivery == .stored(last))
        }
    }

    @Test func anInvalidEnvelopeVersionCannotBorrowAValidArchiveVersion() throws {
        let good = try PublicBackupCodec.export(StoreFixtures.archiveWithProfile(), exportedAt: now, timeZone: .gmt)
        var object = try #require(JSONSerialization.jsonObject(with: good.data) as? [String: Any])
        object["schemaVersion"] = 0
        let data = try JSONSerialization.data(withJSONObject: object)
        #expect(throws: PublicBackupError.unreadable) { try PublicBackupCodec.decode(data) }
    }

    @Test(arguments: [false, true])
    func quarantineNeverUploadsAnEmptyArchiveEvenAfterRelaunch(relaunch: Bool) async throws {
        let folder = TemporaryFolder()
        let records = MemoryCloudRecords()
        let cloud = CloudKitBackupAdapter(records: records)
        let original = try StationPublicStore(folder: folder.url)
        let archive = StoreFixtures.archiveWithProfile()
        try await original.update { $0 = archive }
        let first = CloudKitAutoSyncCoordinator(store: original, cloud: cloud)
        #expect(try await first.sync() == .uploaded)
        let saved = await records.stored
        let interrupted = Data(#"{"schemaVersion":1,"profiles":"#.utf8)
        try StoreFiles.write(interrupted, to: folder.file(StationPublicStore.archiveFileName))
        let recovered = try StationPublicStore(folder: folder.url)
        guard case .setAsideCorruptFile(let aside) = recovered.opening else {
            Issue.record("Expected the interrupted archive to be set aside")
            return
        }
        let store = relaunch ? try StationPublicStore(folder: folder.url) : recovered
        let sync = CloudKitAutoSyncCoordinator(store: store, cloud: cloud)
        await records.failNext(.cloud(.networkUnavailable))
        await #expect(throws: BackupSyncError.cloud(.networkUnavailable)) { try await sync.sync() }
        #expect(try await sync.sync() == .downloaded)
        #expect(await store.archive == archive)
        #expect(await records.stored == saved)
        #expect(try Data(contentsOf: aside) == interrupted)
        #expect(try await sync.sync() == .unchanged)

        // An intentional reset after recovery must still sync.
        try await store.update { $0 = PublicArchive() }
        #expect(try await sync.sync() == .uploaded)
        #expect(try await cloud.fetchLatestBackup()?.archive == PublicArchive())
    }

    @Test func editsMadeOfflineAfterQuarantineMergeOnNextLaunch() async throws {
        let folder = TemporaryFolder()
        let records = MemoryCloudRecords()
        let cloud = CloudKitBackupAdapter(records: records)
        let original = try StationPublicStore(folder: folder.url)
        try await original.update { $0 = StoreFixtures.archiveWithProfile() }
        let first = CloudKitAutoSyncCoordinator(store: original, cloud: cloud)
        #expect(try await first.sync() == .uploaded)
        let baseline = try #require(folder.bytes(CloudKitAutoSyncCoordinator.baselineFileName))
        try StoreFiles.write(Data("{".utf8), to: folder.file(StationPublicStore.archiveFileName))

        let recovered = try StationPublicStore(folder: folder.url)
        let offline = CloudKitAutoSyncCoordinator(store: recovered, cloud: cloud)
        await records.failNext(.cloud(.networkUnavailable))
        await #expect(throws: BackupSyncError.cloud(.networkUnavailable)) { try await offline.sync() }
        try await recovered.update { $0.profiles.upsert(StoreFixtures.otherRole, linkedAccount: nil) }
        let aside = try #require(folder.names().first { $0.hasPrefix("cloudkit-sync.orphaned-") })
        #expect(folder.bytes(aside) == baseline)

        let reopened = try StationPublicStore(folder: folder.url)
        let online = CloudKitAutoSyncCoordinator(store: reopened, cloud: cloud)
        #expect(try await online.sync() == .merged)
        let merged = try #require(try await cloud.fetchLatestBackup()?.archive)
        #expect(Set(merged.profiles.all.map(\.uid)) == [StoreFixtures.uid, StoreFixtures.otherUID])
        #expect(await reopened.archive == merged)
    }

    private func damagedFile() throws -> PublicBackupFile {
        let good = try PublicBackupCodec.export(PublicArchive(), exportedAt: now.addingTimeInterval(2), timeZone: .gmt)
        var object = try #require(JSONSerialization.jsonObject(with: good.data) as? [String: Any])
        object["archive"] = ["schemaVersion": PublicArchive.schemaVersion]
        return PublicBackupFile(data: try JSONSerialization.data(withJSONObject: object), fileName: good.fileName,
                                contentTypeIdentifier: good.contentTypeIdentifier, exportedAt: good.exportedAt)
    }
}
