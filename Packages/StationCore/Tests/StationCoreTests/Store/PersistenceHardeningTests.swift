import Foundation
import Synchronization
import Testing
@testable import StationCore

struct PersistenceHardeningTests {
    private let uid = StoreFixtures.uid
    private let now = StoreFixtures.now

    // MARK: - Backup Exclusion (Guideline 2.23) & Atomic Writes

    @Test func derivedSnapshotsAreExcludedFromBackupWhileArchiveStaysBackedUp() async throws {
        let folder = TemporaryFolder()
        let store = try StationPublicStore(folder: folder.url, now: { StoreFixtures.now })
        let widgetURL = folder.file(PublicWidgetSnapshot.fileName)
        #expect(try widgetURL.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)

        let full = try StoreFixtures.fullArchive()
        try await store.update { $0 = full }
        let archiveURL = folder.file(StationPublicStore.archiveFileName)
        #expect(try archiveURL.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup != true)
        #expect(try widgetURL.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)

        try await store.setWidgetFacts(PublicWidgetFacts(feed: [], checkIn: nil, gate: .open))
        #expect(try widgetURL.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)

        // Simulate an older install whose widget-snapshot.json predates backup exclusion.
        var resetURL = widgetURL
        var values = URLResourceValues()
        values.isExcludedFromBackup = false
        try resetURL.setResourceValues(values)
        #expect(try widgetURL.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == false)

        _ = try StationPublicStore(folder: folder.url, now: { StoreFixtures.now })
        var refreshedWidgetURL = widgetURL
        refreshedWidgetURL.removeAllCachedResourceValues()
        #expect(try refreshedWidgetURL.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    }

    @Test func atomicBackupExcludedWriteFailureLeavesNoStagingGarbage() throws {
        let folder = TemporaryFolder()
        try StoreFiles.createFolder(folder.url)
        let directoryTarget = folder.file("widget-snapshot.json")
        try FileManager.default.createDirectory(at: directoryTarget, withIntermediateDirectories: false)

        #expect(throws: StoreFileError.self) {
            try StoreFiles.write(Data("{}".utf8), to: directoryTarget, excludeFromBackup: true)
        }
        #expect(folder.names() == ["widget-snapshot.json"])
    }

    @Test func cloudSyncBaselineAndMigrationMarkerAreExcludedFromBackup() async throws {
        let legacy = TemporaryFolder()
        let shared = TemporaryFolder()
        let legacyStore = try StationPublicStore(folder: legacy.url, now: { StoreFixtures.now })
        let full = try StoreFixtures.fullArchive()
        try await legacyStore.update { $0 = full }

        let migrated = try StationPublicStore(folder: shared.url, migratingFrom: [legacy.url], now: { StoreFixtures.now })
        let marker = shared.file(".archive-migration-v1")
        let widget = shared.file(PublicWidgetSnapshot.fileName)
        #expect(try marker.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        #expect(try widget.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)

        let cloud = MemoryCloudRecords()
        let sync = CloudKitAutoSyncCoordinator(store: migrated, cloud: CloudKitBackupAdapter(records: cloud),
                                               now: { StoreFixtures.now })
        #expect(try await sync.sync() == .uploaded)
        let baseline = shared.file(CloudKitAutoSyncCoordinator.baselineFileName)
        #expect(try baseline.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    }

    // MARK: - Bounded Corrupt-File Quarantine (Max 2 Backups)

    @Test func backupRetentionLeavesMatchingDirectoriesAlone() throws {
        let folder = TemporaryFolder()
        let corrupt = folder.file("archive.corrupt-1.json")
        let orphan = folder.file("cloudkit-sync.orphaned-1.json")
        try StoreFiles.createFolder(corrupt)
        try StoreFiles.createFolder(orphan)
        let archive = folder.file(StationPublicStore.archiveFileName)
        try Data("{".utf8).write(to: archive)
        try StoreFiles.quarantineCorruptFile(archive, at: now, maxBackups: 1)
        StoreFiles.pruneFiles(in: folder.url, matchingPrefix: "cloudkit-sync.orphaned-", suffix: ".json", keep: 0)
        #expect(folder.names().contains(corrupt.lastPathComponent))
        #expect(folder.names().contains(orphan.lastPathComponent))
    }

    @Test func archiveQuarantineBoundsToTwoNewestBackupsAcrossTimestamps() throws {
        let folder = TemporaryFolder()
        try StoreFiles.createFolder(folder.url)
        var quarantinedURLs: [URL] = []

        for step in 0..<5 {
            let payload = Data("{\"corrupt\":\(step)".utf8)
            try payload.write(to: folder.file(StationPublicStore.archiveFileName))
            let stamp = StoreFixtures.now.addingTimeInterval(Double(step * 10))
            let store = try StationPublicStore(folder: folder.url, now: { stamp })
            guard case .setAsideCorruptFile(let aside) = store.opening else {
                Issue.record("Expected corrupt archive to be quarantined at step \(step)")
                return
            }
            quarantinedURLs.append(aside)
        }

        let corruptFiles = folder.names().filter { $0.hasPrefix("archive.corrupt-") }
        #expect(corruptFiles.count == 2)
        #expect(Set(corruptFiles) == Set(quarantinedURLs.suffix(2).map(\.lastPathComponent)))
        #expect(folder.bytes(quarantinedURLs[3].lastPathComponent) == Data("{\"corrupt\":3".utf8))
        #expect(folder.bytes(quarantinedURLs[4].lastPathComponent) == Data("{\"corrupt\":4".utf8))
        for url in quarantinedURLs.suffix(2) {
            #expect(try url.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        }
    }

    @Test func archiveQuarantineBoundsToTwoAtSameTimestamp() throws {
        let folder = TemporaryFolder()
        try StoreFiles.createFolder(folder.url)

        for step in 0..<4 {
            try Data("truncated-\(step)".utf8).write(to: folder.file(StationPublicStore.archiveFileName))
            _ = try StationPublicStore(folder: folder.url, now: { StoreFixtures.now })
        }

        let corruptFiles = folder.names().filter { $0.hasPrefix("archive.corrupt-") }
        #expect(corruptFiles.count == 2)
        let stamp = Int(StoreFixtures.now.timeIntervalSince1970)
        #expect(corruptFiles == ["archive.corrupt-\(stamp)-2.json", "archive.corrupt-\(stamp)-3.json"])
        #expect(folder.bytes("archive.corrupt-\(stamp)-3.json") == Data("truncated-3".utf8))
    }

    @Test func archiveQuarantineKeepsTheNewBackupWhenTheClockRanAheadForTheOthers() throws {
        let folder = TemporaryFolder()
        try StoreFiles.createFolder(folder.url)

        for daysAhead in [2, 1, 0] {
            let payload = Data("{\"corrupt\":\(daysAhead)".utf8)
            try payload.write(to: folder.file(StationPublicStore.archiveFileName))
            let stamp = StoreFixtures.now.addingTimeInterval(Double(daysAhead * 86_400))
            let store = try StationPublicStore(folder: folder.url, now: { stamp })
            guard case .setAsideCorruptFile(let aside) = store.opening else {
                Issue.record("Expected corrupt archive to be quarantined \(daysAhead) days ahead")
                return
            }
            #expect(folder.bytes(aside.lastPathComponent) == payload)
        }

        let corruptFiles = folder.names().filter { $0.hasPrefix("archive.corrupt-") }
        #expect(corruptFiles.count == 2)
    }

    @Test func corruptWidgetSnapshotIsQuarantinedAndRegeneratedBoundedToTwo() async throws {
        let folder = TemporaryFolder()
        let store = try StationPublicStore(folder: folder.url, now: { StoreFixtures.now })
        try await store.update { $0.profiles.upsert(StoreFixtures.role, linkedAccount: nil) }

        for step in 0..<4 {
            try Data("{\"schemaVersion\":2,\"profiles\":[brok\(step)".utf8)
                .write(to: folder.file(PublicWidgetSnapshot.fileName))
            let stamp = StoreFixtures.now.addingTimeInterval(Double(step * 60))
            _ = try StationPublicStore(folder: folder.url, now: { stamp })
            #expect(PublicWidgetSnapshot.read(from: folder.url)?.selected?.account.nickname == "Proxy")
        }

        let quarantined = folder.names().filter { $0.hasPrefix("widget-snapshot.corrupt-") }
        #expect(quarantined.count == 2)
        for name in quarantined {
            #expect(try folder.file(name).resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        }
    }

    @Test func corruptDocumentExportLedgerIsQuarantinedBoundedToTwoAndRecovers() async throws {
        let folder = TemporaryFolder()
        try StoreFiles.createFolder(folder.url)

        for step in 0..<4 {
            let stamp = StoreFixtures.now.addingTimeInterval(Double(step * 60))
            let adapter = DocumentExportBackupAdapter(storeFolder: folder.url, now: { stamp })
            try Data("{\"corrupt\":\(step)".utf8).write(to: folder.file(DocumentExportBackupAdapter.ledgerFileName))
            await #expect(throws: BackupSyncError.unreadableExportLedger) {
                try await adapter.lastBackup()
            }
            // After quarantine, the next read recovers cleanly.
            #expect(try await adapter.lastBackup() == nil)
        }

        let quarantined = folder.names().filter { $0.hasPrefix("document-export.corrupt-") }
        #expect(quarantined.count == 2)

        // Writing over a newly corrupted ledger quarantines the corrupt bytes first.
        try Data("truncated-before-write".utf8).write(to: folder.file(DocumentExportBackupAdapter.ledgerFileName))
        let adapter = DocumentExportBackupAdapter(storeFolder: folder.url, now: { StoreFixtures.now })
        let file = try PublicBackupCodec.export(PublicArchive(), exportedAt: now, timeZone: .gmt)
        _ = try adapter.recordExport(of: file, to: URL(filePath: "/x/File Provider Storage/a.json"),
                                     at: StoreFixtures.now.addingTimeInterval(600))
        #expect(try await adapter.lastBackup()?.fileName == file.fileName)
        let afterWrite = folder.names().filter { $0.hasPrefix("document-export.corrupt-") }
        #expect(afterWrite.count == 2)
        #expect(afterWrite.contains { folder.bytes($0) == Data("truncated-before-write".utf8) })
    }

    @Test func corruptCloudSyncBaselineIsQuarantinedAndStillProtectsAccount() async throws {
        let folder = TemporaryFolder()
        let cloud = MemoryCloudRecords()
        let store = try StationPublicStore(folder: folder.url, now: { StoreFixtures.now })
        try await store.update { $0 = StoreFixtures.archiveWithProfile() }
        let sync = CloudKitAutoSyncCoordinator(store: store, cloud: CloudKitBackupAdapter(records: cloud),
                                               now: { StoreFixtures.now })
        #expect(try await sync.sync() == .uploaded)

        for step in 0..<4 {
            let corrupt = Data("{\"accountID\":\"_first-person\",\"archive\":BROKEN_\(step)".utf8)
            try corrupt.write(to: folder.file(CloudKitAutoSyncCoordinator.baselineFileName))
            let stepSync = CloudKitAutoSyncCoordinator(
                store: store, cloud: CloudKitBackupAdapter(records: cloud),
                now: { StoreFixtures.now.addingTimeInterval(Double(step * 60)) }
            )
            await cloud.signIn(as: .second)
            await #expect(throws: BackupSyncError.accountChanged(to: .second)) { try await stepSync.sync() }
        }

        let quarantined = folder.names().filter { $0.hasPrefix("cloudkit-sync.corrupt-") }
        #expect(quarantined.count == 2)
        for name in quarantined {
            #expect(try folder.file(name).resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        }
    }

    // MARK: - Future Schema, Missing Optional Keys, Deduplication & 50k Backup/Migration

    @Test func backupCodecDetectsNestedFutureArchiveSchemaVersion() throws {
        let data = Data("""
        {
          "format": "com.kaush.stationpublic.archive",
          "schemaVersion": 1,
          "exportedAt": 800000000,
          "archive": { "schemaVersion": 99 }
        }
        """.utf8)
        #expect(throws: PublicBackupError.newerSchema(found: 99, supported: PublicArchive.schemaVersion)) {
            try PublicBackupCodec.decode(data)
        }
    }

    @Test func archiveAndSubStoresDecodeWithMissingOptionalKeysAndDeduplicateStarred() throws {
        let json = Data("""
        {
          "format": "com.kaush.stationpublic.archive",
          "schemaVersion": 1,
          "exportedAt": 800000000,
          "archive": {
            "schemaVersion": 1,
            "profiles": {
              "byUID": {
                "1000000042": {
                  "role": { "uid": "1000000042", "region": "prod_gf_us", "nickname": "Proxy", "level": 60 }
                }
              }
            },
            "today": { "latest": {} },
            "activity": null,
            "endgame": {
              "shiyu": { "1000000042": {} },
              "assault": {}
            },
            "builds": { "tracks": {} },
            "pulls": { "histories": {} },
            "plans": { "plans": {} },
            "claims": {
              "byUID": {
                "1000000042": { "claimedEventIDs": ["e1"] }
              }
            },
            "roster": {
              "byUID": {
                "1000000042": { "starred": [1091, 1371, 1091, 1371, 1251] }
              }
            },
            "membership": {
              "accounts": {
                "1000000042": { "firstReadAt": 800000000 }
              }
            }
          }
        }
        """.utf8)

        let backup = try PublicBackupCodec.decode(json)
        #expect(backup.archive.profiles.selectedUID == uid)
        #expect(backup.archive.claims.claimedEventIDs(of: uid) == ["e1"])
        #expect(backup.archive.claims.redemptions(of: uid).isEmpty)
        #expect(backup.archive.endgame.shiyuCycles(of: uid).isEmpty)
        #expect(backup.archive.roster[uid].starred == [AgentID(1091), AgentID(1371), AgentID(1251)])
    }

    @Test func fiftyThousandPullArchiveRoundTripsThroughBackupCodecAndDeduplicatedMigration() async throws {
        let channels = SignalChannel.allCases
        let baseTime = StoreFixtures.time("2025-01-01T00:00:00Z")
        var records: [PullRecord] = []
        records.reserveCapacity(50_000)
        for index in 0..<50_000 {
            let channel = channels[index % channels.count]
            let itemID = switch channel {
            case .bangboo: 54001
            case .wEngine: 12001
            case .exclusive, .stable: index.isMultiple(of: 80) ? 1091 : 12001
            }
            let rarity: Rarity = index.isMultiple(of: 80) ? .s : (index.isMultiple(of: 10) ? .a : .b)
            records.append(PullRecord(
                id: PullID(rawValue: 1_750_000_000_000_000_000 + UInt64(index)),
                channel: channel,
                itemID: itemID,
                name: rarity == .s ? "Miyabi" : "Lunar",
                kind: PullItemKind(itemID: itemID)!,
                rarity: rarity,
                time: baseTime.addingTimeInterval(Double(index))
            ))
        }

        var archive = StoreFixtures.archiveWithProfile()
        archive.pulls.merge(records, for: uid)

        let exported = try PublicBackupCodec.export(archive, exportedAt: now, timeZone: .gmt)
        let decoded = try PublicBackupCodec.decode(exported.data)
        #expect(decoded.archive.pulls.history(of: uid).records.count == 50_000)
        #expect(decoded.archive == archive)

        let legacy = TemporaryFolder()
        let shared = TemporaryFolder()
        let expectedArchive = archive
        let legacyStore = try StationPublicStore(folder: legacy.url, now: { StoreFixtures.now })
        try await legacyStore.update { $0 = expectedArchive }

        // Passing duplicate legacy folder entries must deduplicate and migrate all 50,000 pulls cleanly.
        let migrated = try StationPublicStore(folder: shared.url,
                                              migratingFrom: [legacy.url, legacy.url],
                                              now: { StoreFixtures.now })
        #expect(await migrated.archive.pulls.history(of: uid).records.count == 50_000)
        #expect(await migrated.archive == archive)
        #expect(legacy.bytes(StationPublicStore.archiveFileName) == nil)
    }

    @Test func migrationRefusesFutureSchemaLegacyArchiveWithoutTouchingIt() throws {
        let legacy = TemporaryFolder()
        let shared = TemporaryFolder()
        try StoreFiles.createFolder(legacy.url)
        let future = Data(#"{"schemaVersion": 9, "profiles": {"byUID": {}}}"#.utf8)
        try future.write(to: legacy.file(StationPublicStore.archiveFileName))

        #expect(throws: StationPublicStoreError.newerSchema(found: 9, supported: PublicArchive.schemaVersion)) {
            try StationPublicStore(folder: shared.url, migratingFrom: [legacy.url], now: { StoreFixtures.now })
        }
        #expect(legacy.bytes(StationPublicStore.archiveFileName) == future)
        #expect(shared.names().isEmpty)
    }

    // MARK: - CloudKit Backoff, Quota, Conflict & Account-Switch Edge Cases

    @Test func partialOfflineMergeRetriesWithExponentialBackoffAndPreservesBothSides() async throws {
        let cloud = MemoryCloudRecords()
        let firstFolder = TemporaryFolder()
        let firstStore = try StationPublicStore(folder: firstFolder.url)
        let full = try StoreFixtures.fullArchive()
        try await firstStore.update { $0 = full }
        let firstSync = CloudKitAutoSyncCoordinator(store: firstStore, cloud: CloudKitBackupAdapter(records: cloud),
                                                    debounce: .zero, now: { StoreFixtures.now }, sleep: { _ in })
        #expect(try await firstSync.sync() == .uploaded)

        let secondFolder = TemporaryFolder()
        let secondStore = try StationPublicStore(folder: secondFolder.url)
        let recordedSleeps = Mutex<[Duration]>([])
        let secondSync = CloudKitAutoSyncCoordinator(
            store: secondStore,
            cloud: CloudKitBackupAdapter(records: cloud),
            debounce: .zero,
            retryBaseDelay: .seconds(2),
            retryMaxDelay: .seconds(10),
            maxRetryAttempts: 4,
            now: { StoreFixtures.now },
            sleep: { delay in recordedSleeps.withLock { $0.append(delay) } }
        )
        #expect(try await secondSync.sync() == .downloaded)

        // Both devices edit independently; first uploads.
        try await firstStore.update { _ = $0.pulls.merge([StoreFixtures.pull(1_700_000_501)], for: StoreFixtures.uid) }
        #expect(try await firstSync.sync() == .uploaded)
        try await secondStore.update { _ = $0.pulls.merge([StoreFixtures.pull(1_700_000_502)], for: StoreFixtures.uid) }

        // Second downloads & merges locally, then fails the upload step twice (partial offline), then recovers.
        await cloud.beforeNext(.save) {
            await cloud.failNext(.cloud(.networkUnavailable))
            await cloud.failNext(.cloud(.serviceUnavailable))
        }
        await secondSync.start()
        await secondSync.settle()
        await secondSync.stop()

        #expect(recordedSleeps.withLock { $0 } == [.seconds(2), .seconds(4)])
        #expect(await secondSync.status == CloudSyncStatus(phase: .synced, lastSyncedAt: now))
        let remote = try #require(try await CloudKitBackupAdapter(records: cloud).fetchLatestBackup()?.archive)
        let pullIDs = Set(remote.pulls.history(of: uid).records.map(\.id.rawValue))
        #expect(pullIDs == [1_700_000_001, 1_700_000_002, 1_700_000_501, 1_700_000_502])
        #expect(await secondStore.archive == remote)
    }

    @Test func backoffCapsAtMaxDelayAndStopsAfterMaxRetryAttempts() async throws {
        let cloud = MemoryCloudRecords()
        let folder = TemporaryFolder()
        let store = try StationPublicStore(folder: folder.url)
        try await store.update { $0 = StoreFixtures.archiveWithProfile() }
        let recordedSleeps = Mutex<[Duration]>([])
        let sync = CloudKitAutoSyncCoordinator(
            store: store,
            cloud: CloudKitBackupAdapter(records: cloud),
            debounce: .zero,
            retryBaseDelay: .seconds(3),
            retryMaxDelay: .seconds(10),
            maxRetryAttempts: 4,
            now: { StoreFixtures.now },
            sleep: { delay in recordedSleeps.withLock { $0.append(delay) } }
        )

        for _ in 0..<6 {
            await cloud.failNext(.cloud(.networkUnavailable))
        }
        await sync.start()
        await sync.settle()
        await sync.stop()

        #expect(recordedSleeps.withLock { $0 } == [.seconds(3), .seconds(6), .seconds(10), .seconds(10)])
        #expect(await sync.status.phase == .failed(.cloud(.networkUnavailable)))
    }

    @Test func quotaExceededDuringMergeUploadPreservesLocalMergeAndDoesNotRetryLoop() async throws {
        let cloud = MemoryCloudRecords()
        let firstStore = try StationPublicStore(folder: TemporaryFolder().url)
        let full = try StoreFixtures.fullArchive()
        try await firstStore.update { $0 = full }
        let firstSync = CloudKitAutoSyncCoordinator(store: firstStore, cloud: CloudKitBackupAdapter(records: cloud),
                                                    now: { StoreFixtures.now })
        #expect(try await firstSync.sync() == .uploaded)

        let secondStore = try StationPublicStore(folder: TemporaryFolder().url)
        let recordedSleeps = Mutex<[Duration]>([])
        let secondSync = CloudKitAutoSyncCoordinator(
            store: secondStore,
            cloud: CloudKitBackupAdapter(records: cloud),
            debounce: .zero,
            retryBaseDelay: .seconds(1),
            now: { StoreFixtures.now },
            sleep: { delay in recordedSleeps.withLock { $0.append(delay) } }
        )
        #expect(try await secondSync.sync() == .downloaded)

        try await firstStore.update { _ = $0.pulls.merge([StoreFixtures.pull(1_700_000_601)], for: StoreFixtures.uid) }
        #expect(try await firstSync.sync() == .uploaded)
        try await secondStore.update { _ = $0.pulls.merge([StoreFixtures.pull(1_700_000_602)], for: StoreFixtures.uid) }

        await cloud.beforeNext(.save) { await cloud.failNext(.cloud(.quotaExceeded)) }
        await secondSync.start()
        await secondSync.settle()
        await secondSync.stop()

        #expect(recordedSleeps.withLock { $0 }.isEmpty)
        #expect(await secondSync.status.phase == .failed(.cloud(.quotaExceeded)))
        // Local store already kept both devices' pulls even though iCloud rejected the upload for quota.
        let localPulls = Set(await secondStore.archive.pulls.history(of: uid).records.map(\.id.rawValue))
        #expect(localPulls == [1_700_000_001, 1_700_000_002, 1_700_000_601, 1_700_000_602])

        // Once the user frees iCloud storage, the next sync uploads the preserved merge cleanly.
        #expect(try await secondSync.sync() == .uploaded)
        let remotePulls = Set(try #require(try await CloudKitBackupAdapter(records: cloud).fetchLatestBackup()?.archive)
            .pulls.history(of: uid).records.map(\.id.rawValue))
        #expect(remotePulls == localPulls)
    }

    @Test func manualBackupAccountSwitchMidFlightNeverCrossContaminatesAccounts() async throws {
        let cloud = MemoryCloudRecords()
        let adapter = CloudKitBackupAdapter(records: cloud)

        // First account holds pull 1_700_000_001.
        var firstArchive = PublicArchive()
        firstArchive.profiles.upsert(StoreFixtures.role, linkedAccount: nil)
        _ = firstArchive.pulls.merge([StoreFixtures.pull(1_700_000_001)], for: StoreFixtures.uid)
        _ = try await adapter.deliver(try PublicBackupCodec.export(firstArchive, exportedAt: now, timeZone: .gmt))

        // Second account holds pull 1_700_900_001.
        await cloud.signIn(as: .second)
        var secondArchive = PublicArchive()
        secondArchive.profiles.upsert(StoreFixtures.otherRole, linkedAccount: nil)
        _ = secondArchive.pulls.merge([StoreFixtures.pull(1_700_900_001)], for: StoreFixtures.otherUID)
        _ = try await adapter.deliver(try PublicBackupCodec.export(secondArchive, exportedAt: now, timeZone: .gmt))

        // Start a manual backup while signed into .first, then switch to .second right as .record() runs.
        await cloud.signIn(as: .first)
        var manual = PublicArchive()
        manual.profiles.upsert(StoreFixtures.otherRole, linkedAccount: nil)
        _ = manual.pulls.merge([StoreFixtures.pull(1_700_900_002)], for: StoreFixtures.otherUID)
        let file = try PublicBackupCodec.export(manual, exportedAt: now, timeZone: .gmt)

        await cloud.beforeNext(.record) { await cloud.signIn(as: .second) }
        await #expect(throws: BackupSyncError.accountChanged(to: .second)) { try await adapter.deliver(file) }
        #expect(await cloud.saves == 2)

        // A fresh request for the second account can now merge its own file.
        _ = try await adapter.deliver(file)

        // Account .first is untouched, and account .second NEVER received .first's profile or pull!
        let firstStored = try #require(await cloud.stored(for: .first)?.value.backup().archive)
        #expect(firstStored.profiles.all.map(\.uid) == [StoreFixtures.uid])
        #expect(firstStored.pulls.history(of: StoreFixtures.uid).records.map(\.id.rawValue) == [1_700_000_001])

        let secondStored = try #require(await cloud.stored(for: .second)?.value.backup().archive)
        #expect(secondStored.profiles.all.map(\.uid) == [StoreFixtures.otherUID])
        #expect(secondStored.pulls.history(of: StoreFixtures.uid).isEmpty)
        #expect(Set(secondStored.pulls.history(of: StoreFixtures.otherUID).records.map(\.id.rawValue))
            == [1_700_900_001, 1_700_900_002])
    }

    @Test func quarantineClampsExtremeDatesAndBoundsBackupsWithoutTrapping() throws {
        let folder = TemporaryFolder()
        try StoreFiles.createFolder(folder.url)
        let extremeDates = [
            Date.distantPast,
            Date(timeIntervalSince1970: -.infinity),
            Date(timeIntervalSince1970: .nan),
            Date.distantFuture,
            Date(timeIntervalSince1970: Double(Int.max)),
            Date(timeIntervalSince1970: .infinity),
        ]

        for (index, date) in extremeDates.enumerated() {
            let source = folder.file(StationPublicStore.archiveFileName)
            let payload = Data("extreme-\(index)".utf8)
            try payload.write(to: source)
            let aside = try StoreFiles.quarantineCorruptFile(source, at: date, maxBackups: 2)
            #expect(aside.lastPathComponent.hasPrefix("archive.corrupt-"))
            #expect(aside.lastPathComponent.hasSuffix(".json"))
            #expect(folder.bytes(aside.lastPathComponent) == payload)
            #expect(try aside.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        }

        let quarantined = folder.names().filter { $0.hasPrefix("archive.corrupt-") }
        #expect(quarantined.count == 2)
    }

    @Test func quarantineFallsBackToUUIDSuffixWhenCollisionSaturatesIntMax() throws {
        let folder = TemporaryFolder()
        try StoreFiles.createFolder(folder.url)
        let stamp = Int(StoreFixtures.now.timeIntervalSince1970)
        try Data("older".utf8).write(to: folder.file("archive.corrupt-\(stamp)-1.json"))
        try Data("poison".utf8).write(to: folder.file("archive.corrupt-\(stamp)-\(Int.max).json"))

        for step in 0..<3 {
            let source = folder.file(StationPublicStore.archiveFileName)
            let payload = Data("fresh-\(step)".utf8)
            try payload.write(to: source)
            let aside = try StoreFiles.quarantineCorruptFile(source, at: StoreFixtures.now, maxBackups: 2)
            #expect(aside.lastPathComponent.hasPrefix("archive.corrupt-\(stamp)-"))
            #expect(aside.lastPathComponent.hasSuffix(".json"))
            #expect(folder.bytes(aside.lastPathComponent) == payload)

            let quarantined = folder.names().filter { $0.hasPrefix("archive.corrupt-") }
            #expect(quarantined.count == 2)
            #expect(quarantined.contains(aside.lastPathComponent))
        }
    }
}
