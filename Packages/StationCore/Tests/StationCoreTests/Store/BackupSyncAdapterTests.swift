import Foundation
import Testing
@testable import StationCore

struct BackupSyncAdapterTests {
    let now = StoreFixtures.now
    let eastern = StoreFixtures.eastern

    func file(on day: String, at time: String = "09:41:00") throws -> PublicBackupFile {
        try PublicBackupCodec.export(StoreFixtures.archiveWithProfile(),
                                     exportedAt: StoreFixtures.time("\(day)T\(time)-05:00"), timeZone: eastern)
    }

    @Test func theLocalFolderKeepsTheLastNBackupsInBackups() async throws {
        let folder = TemporaryFolder()
        let local = try #require(LocalFolderBackupAdapter(storeFolder: folder.url, keep: 3))
        for day in ["2026-11-30", "2026-12-01", "2026-12-02", "2026-12-03"] {
            _ = try await local.deliver(try file(on: day))
        }
        let delivery = try await local.deliver(try file(on: "2026-12-04"))

        #expect(delivery == .stored(BackupRecord(destination: .localFolder,
                                                 fileName: "StationPublic-2026-12-04-144100.stationpublic.json", at: now,
                                                 place: .storeBackups)))
        #expect(folder.names(in: "Backups") == ["StationPublic-2026-12-02-144100.stationpublic.json",
                                                "StationPublic-2026-12-03-144100.stationpublic.json",
                                                "StationPublic-2026-12-04-144100.stationpublic.json"])
        #expect(try await local.lastBackup()?.at == now)
        let newest = try #require(local.backups().first)
        let restored = try PublicBackupCodec.decode(Data(contentsOf: newest))
        #expect(restored.archive == StoreFixtures.archiveWithProfile())
        #expect(LocalFolderBackupAdapter(storeFolder: folder.url, keep: 0) == nil)
    }

    @Test func sameDayAndSameSecondBackupsKeepDistinctRestorePoints() async throws {
        let folder = TemporaryFolder()
        let local = try #require(LocalFolderBackupAdapter(storeFolder: folder.url, keep: 3))
        let morning = try file(on: "2026-12-04", at: "08:00:00")
        let later = try file(on: "2026-12-04")
        let changed = try PublicBackupCodec.export(PublicArchive(), exportedAt: now, timeZone: eastern)
        _ = try await local.deliver(morning)
        _ = try await local.deliver(later)
        _ = try await local.deliver(changed)

        let backups = try local.backups().map { try PublicBackupCodec.decode(Data(contentsOf: $0)) }
        #expect(backups.map(\.exportedAt) == [now, now, morning.exportedAt])
        #expect(backups.map(\.archive) == [PublicArchive(), StoreFixtures.archiveWithProfile(), StoreFixtures.archiveWithProfile()])
        #expect(try await local.lastBackup()?.at == now)
        #expect(try await LocalFolderBackupAdapter(storeFolder: TemporaryFolder().url, keep: 3)?.lastBackup() == nil)
    }

    @Test func retentionUsesTheExportTimeEvenForLegacyNames() async throws {
        let folder = TemporaryFolder()
        let local = try #require(LocalFolderBackupAdapter(storeFolder: folder.url, keep: 2))
        let newest = try file(on: "2026-12-04", at: "23:00:00")
        let middle = try file(on: "2026-12-04")
        let oldest = try file(on: "2026-12-04", at: "08:00:00")
        try StoreFiles.createFolder(local.folder)
        try StoreFiles.write(newest.data, to: local.folder.appending(path: newest.fileName))
        _ = try await local.deliver(middle)
        _ = try await local.deliver(oldest)

        let kept = try local.backups().map { try PublicBackupCodec.decode(Data(contentsOf: $0)).exportedAt }
        #expect(kept == [newest.exportedAt, middle.exportedAt])
        #expect(try await local.lastBackup()?.fileName == "StationPublic-2026-12-04.stationpublic.json")
    }

    @Test func theDocumentExportHandsOffTheFileAndRemembersWhereItWent() async throws {
        let folder = TemporaryFolder()
        let export = DocumentExportBackupAdapter(storeFolder: folder.url)
        let payload = try file(on: "2026-12-04")
        #expect(try await export.lastBackup() == nil)
        #expect(try await export.deliver(payload) == .handOffToDocumentPicker(payload))

        let picked = URL(filePath: "/private/var/mobile/Library/Mobile Documents/com~apple~CloudDocs/Backups/"
                         + payload.fileName)
        try FileManager.default.createDirectory(at: folder.url, withIntermediateDirectories: true)
        try export.recordExport(of: payload, to: picked, at: now)

        let reopened = DocumentExportBackupAdapter(storeFolder: folder.url)
        #expect(try await reopened.lastBackup() == BackupRecord(destination: .documentExport, fileName: payload.fileName,
                                                                 at: now, place: .iCloudDrive(folder: "Backups")))
        #expect(DocumentExportBackupAdapter.place(of: URL(filePath: "/x/Mobile Documents/com~apple~CloudDocs/a.json"))
            == .iCloudDrive(folder: "iCloud Drive"))
        #expect(DocumentExportBackupAdapter.place(of: URL(filePath: "/x/File Provider Storage/Exports/a.json"))
            == .files(folder: "Exports"))
        #expect(DocumentExportBackupAdapter.place(of: URL(filePath: "/x/File Provider Storage/a.json"))
            == .files(folder: "On My iPhone"))
    }

    @Test func cloudKitStaysUnavailableWithoutTheEntitlement() async throws {
        let unsigned = CloudKitBackupAdapter(capability: .noEntitlement)
        #expect(unsigned.availability == .unavailable(.entitlementMissing))
        await #expect(throws: BackupSyncError.unavailable(.entitlementMissing)) { try await unsigned.deliver(try file(on: "2026-12-04")) }
        await #expect(throws: BackupSyncError.unavailable(.entitlementMissing)) { try await unsigned.lastBackup() }

        let entitled = CloudKitBackupAdapter(capability: .entitledBuild)
        #expect(entitled.availability == .unavailable(.notBuilt))
        await #expect(throws: BackupSyncError.unavailable(.notBuilt)) { try await entitled.lastBackup() }
    }

    @Test func theCapabilityComesFromTheEmbeddedProvisioningProfile() {
        func profile(_ entitlements: String) -> Data {
            Data([0x30, 0x82, 0x2F, 0x00]) + Data("""
            <?xml version="1.0" encoding="UTF-8"?>
            <plist version="1.0"><dict><key>Entitlements</key><dict>\(entitlements)</dict></dict></plist>
            """.utf8) + Data([0xA0, 0x82, 0x0B])
        }
        let freeProvisioning = profile("<key>application-identifier</key><string>T.com.example</string>")
        let cloudKit = profile("""
        <key>com.apple.developer.icloud-services</key><array><string>CloudDocuments</string><string>CloudKit</string></array>
        """)
        let documentsOnly = profile("<key>com.apple.developer.icloud-services</key><array><string>CloudDocuments</string></array>")
        let wildcard = profile("<key>com.apple.developer.icloud-services</key><string>*</string>")

        #expect(CloudKitBackupAdapter.Capability(provisioningProfile: nil) == .noEntitlement)
        #expect(CloudKitBackupAdapter.Capability(provisioningProfile: Data("not a profile".utf8)) == .noEntitlement)
        #expect(CloudKitBackupAdapter.Capability(provisioningProfile: freeProvisioning) == .noEntitlement)
        #expect(CloudKitBackupAdapter.Capability(provisioningProfile: documentsOnly) == .noEntitlement)
        #expect(CloudKitBackupAdapter.Capability(provisioningProfile: cloudKit) == .entitledBuild)
        #expect(CloudKitBackupAdapter.Capability(provisioningProfile: wildcard) == .entitledBuild)
    }

    @Test func aTestHostWithoutAProfileHasNoCloudKitEntitlement() {
        #expect(CloudKitBackupAdapter.Capability.current == .noEntitlement)
    }

    @Test func theAccountBoardStatusLineReadsTheNewestExport() async throws {
        let folder = TemporaryFolder()
        let local = try #require(LocalFolderBackupAdapter(storeFolder: folder.url, keep: 7))
        let document = DocumentExportBackupAdapter(storeFolder: folder.url)
        let adapters: [any BackupSyncAdapter] = [local, document, CloudKitBackupAdapter(capability: .noEntitlement)]

        let never = await BackupStatus.gather(from: adapters)
        #expect(never.destinations == [.localFolder, .documentExport])
        #expect(never.displayText(now: now, timeZone: eastern) == "Local + iCloud Drive JSON · never exported")

        _ = try await local.deliver(try file(on: "2026-12-03", at: "21:05:00"))
        let yesterday = await BackupStatus.gather(from: adapters)
        #expect(yesterday.displayText(now: now, timeZone: eastern) == "Local + iCloud Drive JSON · last export Dec 3")

        _ = try await local.deliver(try file(on: "2026-12-04"))
        let fresh = await BackupStatus.gather(from: adapters)
        #expect(fresh.lastBackup?.destination == .localFolder)
        #expect(fresh.displayText(now: now, timeZone: eastern) == "Local + iCloud Drive JSON · last export 9:41 AM")
        #expect(fresh.displayText(now: StoreFixtures.time("2027-01-02T10:00:00-05:00"), timeZone: eastern)
            == "Local + iCloud Drive JSON · last export Dec 4, 2026")

        try document.recordExport(of: try file(on: "2026-12-04"), to: URL(filePath: "/Exports/a.json"),
                                  at: StoreFixtures.time("2026-12-04T13:05:00-05:00"))
        let afternoon = await BackupStatus.gather(from: adapters)
        #expect(afternoon.lastBackup?.destination == .documentExport)
        #expect(afternoon.displayText(now: StoreFixtures.time("2026-12-04T14:00:00-05:00"), timeZone: eastern)
            == "Local + iCloud Drive JSON · last export 1:05 PM")
    }
}
