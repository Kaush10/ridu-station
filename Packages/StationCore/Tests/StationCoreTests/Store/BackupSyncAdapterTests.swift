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
        await #expect(throws: BackupSyncError.unavailable(.entitlementMissing)) { try await unsigned.fetchLatestBackup() }
    }

    /// Xcode installs carry `embedded.mobileprovision`. TestFlight and the App Store strip it.
    private func installedApp(info: [String: Any], profile: String? = nil, in folder: TemporaryFolder) throws -> Bundle {
        let app = folder.url.appending(path: "\(UUID().uuidString).app", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
        let plist = info.merging(["CFBundleIdentifier": "com.example.\(UUID().uuidString)"]) { $1 }
        try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            .write(to: app.appending(path: "Info.plist"))
        if let profile { try Data(profile.utf8).write(to: app.appending(path: "embedded.mobileprovision")) }
        return try #require(Bundle(url: app))
    }

    @Test func anEntitledBuildIsRecognizedWithAndWithoutAnEmbeddedProfile() throws {
        let folder = TemporaryFolder()
        let info = ["StationCloudKitContainer": "iCloud.com.example.station"]
        let testFlightOrAppStore = try installedApp(info: info, in: folder)
        let debug = try installedApp(info: info, profile: "<plist/>", in: folder)

        #expect(testFlightOrAppStore.url(forResource: "embedded", withExtension: "mobileprovision") == nil)
        #expect(debug.url(forResource: "embedded", withExtension: "mobileprovision") != nil)
        for app in [testFlightOrAppStore, debug] {
            let capability = CloudKitBackupAdapter.Capability(bundle: app)
            #expect(capability == .entitledBuild(container: "iCloud.com.example.station"))
            #expect(CloudKitBackupAdapter(capability: capability).availability == .available)
        }
    }

    @Test(arguments: [nil, "", "com.example.station", "$(CLOUDKIT_CONTAINER)"])
    func aBuildThatDeclaresNoContainerStaysUnavailable(container: String?) throws {
        let folder = TemporaryFolder()
        let info = container.map { ["StationCloudKitContainer": $0] } ?? [:]
        let grantsCloudKit = """
        <?xml version="1.0"?><plist version="1.0"><dict><key>Entitlements</key><dict>
        <key>com.apple.developer.icloud-services</key><array><string>CloudKit</string></array></dict></dict></plist>
        """
        for profile in [nil, grantsCloudKit] {
            let capability = CloudKitBackupAdapter.Capability(bundle: try installedApp(info: info, profile: profile, in: folder))
            #expect(capability == .noEntitlement)
            #expect(CloudKitBackupAdapter(capability: capability).availability == .unavailable(.entitlementMissing))
        }
    }

    @Test func aTestHostHasNoCloudKitEntitlement() {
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
