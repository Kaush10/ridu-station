import Foundation
import Testing
@testable import StationCore

struct CloudKitSyncTests {
    private let uid = StoreFixtures.uid
    private let now = StoreFixtures.now
    private let claim = "Special Visitor@2026-12-02T11:00:00"

    private struct Device {
        let folder = TemporaryFolder()
        let store: StationPublicStore
        let sync: CloudKitAutoSyncCoordinator

        init(_ cloud: MemoryCloudRecords, debounce: Duration = .zero,
             sleep: @escaping @Sendable (Duration) async throws -> Void = { _ in }) throws {
            store = try StationPublicStore(folder: folder.url)
            sync = CloudKitAutoSyncCoordinator(store: store, cloud: CloudKitBackupAdapter(records: cloud),
                                               debounce: debounce, now: { StoreFixtures.now }, sleep: sleep)
        }

        func seed(_ archive: PublicArchive) async throws {
            try await store.update { $0 = archive }
        }

        func relaunched(_ cloud: MemoryCloudRecords) throws -> CloudKitAutoSyncCoordinator {
            CloudKitAutoSyncCoordinator(store: try StationPublicStore(folder: folder.url),
                                        cloud: CloudKitBackupAdapter(records: cloud), now: { StoreFixtures.now })
        }
    }

    @Test func aManualBackupUploadsAndRestoresTheSameArchive() async throws {
        let cloud = MemoryCloudRecords()
        let adapter = CloudKitBackupAdapter(records: cloud)
        let archive = try StoreFixtures.fullArchive()
        let file = try PublicBackupCodec.export(archive, exportedAt: now, timeZone: StoreFixtures.eastern)

        #expect(adapter.availability == .available)
        #expect(try await adapter.lastBackup() == nil)
        #expect(try await adapter.fetchLatestBackup() == nil)

        let delivered = try await adapter.deliver(file)
        let record = BackupRecord(destination: .cloudKit, fileName: "StationPublic-2026-12-04.stationpublic.json",
                                  at: now, place: .iCloudDrive(folder: ""))
        #expect(delivered == .stored(record))
        #expect(try await adapter.lastBackup() == record)
        #expect(try await adapter.fetchLatestBackup() == PublicBackup(exportedAt: now, archive: archive))

        let stored = try #require(await cloud.stored?.value)
        #expect(stored.payload.count < file.data.count / 4)
        #expect(stored.header == CloudBackupHeader(fileName: "StationPublic-2026-12-04.stationpublic.json",
                                                   exportedAt: now, digest: CloudBackupDigest(of: file.data)))
    }

    @Test func aStaleManualBackupKeepsAnotherDevicesSyncedPulls() async throws {
        let cloud = MemoryCloudRecords()
        let first = try Device(cloud)
        try await first.seed(try StoreFixtures.fullArchive())
        _ = try await first.sync.sync()
        let second = try Device(cloud)
        _ = try await second.sync.sync()

        try await second.store.update { _ = $0.pulls.merge([StoreFixtures.pull(1_700_800_001)], for: StoreFixtures.uid) }
        #expect(try await second.sync.sync() == .uploaded)
        try await first.store.update { archive in
            _ = archive.pulls.merge([StoreFixtures.pull(1_700_800_101)], for: StoreFixtures.uid)
            archive.claims.setClaimed(true, eventID: "Hollow Zero@2026-12-05T11:00:00", for: StoreFixtures.uid)
        }
        let file = try PublicBackupCodec.export(await first.store.archive, exportedAt: now,
                                                timeZone: StoreFixtures.eastern)
        let adapter = CloudKitBackupAdapter(records: cloud)
        let record = BackupRecord(destination: .cloudKit, fileName: "StationPublic-2026-12-04.stationpublic.json",
                                  at: now, place: .iCloudDrive(folder: ""))
        #expect(try await adapter.deliver(file) == .stored(record))

        let pulls: Set<UInt64> = [1_700_000_001, 1_700_000_002, 1_700_800_001, 1_700_800_101]
        let claims: Set<String> = [claim, "Hollow Zero@2026-12-05T11:00:00"]
        let remote = try #require(try await adapter.fetchLatestBackup())
        #expect(remote.exportedAt == now)
        #expect(Set(remote.archive.pulls.history(of: uid).records.map(\.id.rawValue)) == pulls)
        #expect(remote.archive.claims.claimedEventIDs(of: uid) == claims)
        #expect(try await adapter.lastBackup() == record)

        #expect(try await second.sync.sync() == .downloaded)
        #expect(Set(await second.store.archive.pulls.history(of: uid).records.map(\.id.rawValue)) == pulls)
        #expect(await second.store.archive.claims.claimedEventIDs(of: uid) == claims)
    }

    @Test func manualBackupStopsWhenTheAccountChangesDuringDownload() async throws {
        let cloud = MemoryCloudRecords()
        let adapter = CloudKitBackupAdapter(records: cloud)
        let file = try backupFile(adding: [])
        await cloud.beforeNext(.record) { await cloud.signIn(as: .second) }

        await #expect(throws: BackupSyncError.accountChanged(to: .second)) { try await adapter.deliver(file) }
        #expect(await cloud.saves == 0)
    }

    @Test func manualRestoreDoesNotReturnAnotherAccountsArchive() async throws {
        let cloud = MemoryCloudRecords()
        let adapter = CloudKitBackupAdapter(records: cloud)
        _ = try await adapter.deliver(try backupFile(adding: []))
        await cloud.signIn(as: .second)
        await cloud.beforeNext(.record) { await cloud.signIn(as: .first) }

        await #expect(throws: BackupSyncError.accountChanged(to: .first)) { try await adapter.fetchLatestBackup() }
    }

    @Test func compressedBackupRoundTripsMultipleOutputBuffers() throws {
        let file = try backupFile(adding: Array(1_700_010_000...1_700_010_999))
        #expect(file.data.count > 2 * 64 * 1024)
        let record = try CloudBackupRecord(file: file)
        #expect(try record.backup() == PublicBackupCodec.decode(file.data))
    }

    @Test func compressedBackupRequiresOneCompleteStream() throws {
        let record = try CloudBackupRecord(file: backupFile(adding: []))
        for payload in [record.payload.dropLast(), record.payload + Data([0]), record.payload + record.payload] {
            let damaged = CloudBackupRecord(header: record.header, payload: payload)
            #expect(throws: BackupSyncError.unreadableBackup(.unreadable), "Extra bytes: \(payload.count - record.payload.count)") {
                _ = try damaged.backup()
            }
        }
    }

    @Test func aManualBackupThatLosesTheRaceRefetchesAndMerges() async throws {
        let cloud = MemoryCloudRecords()
        let adapter = CloudKitBackupAdapter(records: cloud)
        _ = try await adapter.deliver(try backupFile(adding: []))
        await rivalSaves(1, of: try backupFile(adding: [1_700_800_001]), into: cloud)

        _ = try await adapter.deliver(try backupFile(adding: [1_700_800_101]))

        let remote = try #require(try await adapter.fetchLatestBackup()?.archive)
        #expect(Set(remote.pulls.history(of: uid).records.map(\.id.rawValue))
            == [1_700_000_001, 1_700_000_002, 1_700_800_001, 1_700_800_101])
        #expect(await cloud.saves == 3)
    }

    @Test func aManualBackupGivesUpAfterThreeConflictsWithoutOverwriting() async throws {
        let cloud = MemoryCloudRecords()
        let adapter = CloudKitBackupAdapter(records: cloud)
        _ = try await adapter.deliver(try backupFile(adding: []))
        let rival = try backupFile(adding: [1_700_800_001])
        await rivalSaves(5, of: rival, into: cloud)

        await #expect(throws: BackupSyncError.cloud(.serverConflict)) {
            try await adapter.deliver(try backupFile(adding: [1_700_800_101]))
        }
        #expect(await cloud.saves == 1 + 3)
        #expect(await cloud.stored?.value.header.digest == CloudBackupDigest(of: rival.data))
    }

    @Test func anUnreadableManualBackupNeverReachesICloud() async throws {
        let cloud = MemoryCloudRecords()
        let adapter = CloudKitBackupAdapter(records: cloud)
        _ = try await adapter.deliver(try backupFile(adding: []))
        let before = await cloud.stored
        let corrupt = PublicBackupFile(data: Data("not a backup".utf8), fileName: "corrupt.stationpublic.json",
                                       contentTypeIdentifier: PublicBackupCodec.contentTypeIdentifier, exportedAt: now)

        await #expect(throws: BackupSyncError.unreadableBackup(.unreadable)) { try await adapter.deliver(corrupt) }
        #expect(await cloud.stored == before)
        #expect(await cloud.saves == 1)
    }

    private func backupFile(adding pulls: [UInt64]) throws -> PublicBackupFile {
        var archive = try StoreFixtures.fullArchive()
        _ = archive.pulls.merge(pulls.map { StoreFixtures.pull($0) }, for: uid)
        return try PublicBackupCodec.export(archive, exportedAt: now, timeZone: .gmt)
    }

    @Test func aSwappedRemotePayloadFailsItsChecksum() async throws {
        let cloud = MemoryCloudRecords()
        let adapter = CloudKitBackupAdapter(records: cloud)
        _ = try await adapter.deliver(try PublicBackupCodec.export(try StoreFixtures.fullArchive(), exportedAt: now,
                                                                   timeZone: .gmt))
        let other = try CloudBackupRecord(file: PublicBackupCodec.export(PublicArchive(), exportedAt: now, timeZone: .gmt))
        #expect(throws: Never.self) { try other.backup() }
        await cloud.replacePayload(with: other.payload)

        await #expect(throws: BackupSyncError.unreadableBackup(.unreadable)) { try await adapter.fetchLatestBackup() }
    }

    @Test func anUnchangedArchiveSkipsTheUploadEvenAfterRelaunch() async throws {
        let cloud = MemoryCloudRecords()
        let phone = try Device(cloud)
        #expect(try await phone.sync.sync() == .unchanged)
        #expect(await cloud.saves == 0)

        try await phone.seed(try StoreFixtures.fullArchive())
        #expect(try await phone.sync.sync() == .uploaded)
        #expect(try await phone.sync.sync() == .unchanged)
        #expect(try await phone.relaunched(cloud).sync() == .unchanged)
        #expect(await cloud.saves == 1)
        #expect(await cloud.downloads == 0)

        try await phone.store.update { $0.claims.setClaimed(false, eventID: claim, for: uid) }
        #expect(try await phone.sync.sync() == .uploaded)
        #expect(await cloud.saves == 2)
        #expect(await phone.sync.status == CloudSyncStatus(phase: .synced, lastSyncedAt: now))
    }

    @Test func aNewDeviceAdoptsTheCloudArchive() async throws {
        let cloud = MemoryCloudRecords()
        let first = try Device(cloud)
        let archive = try StoreFixtures.fullArchive()
        try await first.seed(archive)
        _ = try await first.sync.sync()

        let second = try Device(cloud)
        #expect(try await second.sync.sync() == .downloaded)
        #expect(await second.store.archive == archive)
        #expect(try await second.sync.sync() == .unchanged)
        #expect(await cloud.saves == 1)
    }

    @Test func aNewerRemoteReplacesAnUneditedPhoneSoRemovalsCarryOver() async throws {
        let cloud = MemoryCloudRecords()
        let first = try Device(cloud)
        try await first.seed(try StoreFixtures.fullArchive())
        _ = try await first.sync.sync()
        let second = try Device(cloud)
        _ = try await second.sync.sync()
        #expect(await second.store.archive.claims.claimedEventIDs(of: uid) == [claim])

        try await first.store.update { $0.claims.setClaimed(false, eventID: claim, for: uid) }
        #expect(try await first.sync.sync() == .uploaded)

        #expect(try await second.sync.sync() == .downloaded)
        #expect(await second.store.archive.claims.claimedEventIDs(of: uid).isEmpty)
        #expect(await second.store.archive == first.store.archive)
    }

    @Test func unsyncedPhoneEditsMergeWithANewerRemoteInsteadOfBeingClobbered() async throws {
        let cloud = MemoryCloudRecords()
        let first = try Device(cloud)
        try await first.seed(try StoreFixtures.fullArchive())
        _ = try await first.sync.sync()
        let second = try Device(cloud)
        _ = try await second.sync.sync()

        try await first.store.update { _ = $0.pulls.merge([StoreFixtures.pull(1_700_000_101)], for: StoreFixtures.uid) }
        _ = try await first.sync.sync()
        try await second.store.update { _ = $0.pulls.merge([StoreFixtures.pull(1_700_000_202)], for: StoreFixtures.uid) }

        #expect(try await second.sync.sync() == .merged)
        let pulls = await second.store.archive.pulls.history(of: uid).records.map(\.id.rawValue)
        #expect(Set(pulls) == [1_700_000_001, 1_700_000_002, 1_700_000_101, 1_700_000_202])
        #expect(try await first.sync.sync() == .downloaded)
        #expect(await first.store.archive == second.store.archive)
        #expect(try await CloudKitBackupAdapter(records: cloud).fetchLatestBackup()?.archive == second.store.archive)
    }

    @Test func aSaveThatLosesTheRaceRefetchesAndMerges() async throws {
        let cloud = MemoryCloudRecords()
        let first = try Device(cloud)
        try await first.seed(try StoreFixtures.fullArchive())
        _ = try await first.sync.sync()
        let second = try Device(cloud)
        _ = try await second.sync.sync()

        try await first.store.update { _ = $0.pulls.merge([StoreFixtures.pull(1_700_000_101)], for: StoreFixtures.uid) }
        try await second.store.update { _ = $0.pulls.merge([StoreFixtures.pull(1_700_000_202)], for: StoreFixtures.uid) }
        await cloud.beforeNext(.save) { _ = try? await first.sync.sync() }

        #expect(try await second.sync.sync() == .merged)
        let remote = try #require(try await CloudKitBackupAdapter(records: cloud).fetchLatestBackup()?.archive)
        #expect(Set(remote.pulls.history(of: uid).records.map(\.id.rawValue)).isSuperset(of: [1_700_000_101, 1_700_000_202]))
        #expect(await cloud.saves == 3)
    }

    @Test func iCloudFailuresSurfaceAsStatusAndTheNextSyncRecovers() async throws {
        let cloud = MemoryCloudRecords()
        let phone = try Device(cloud)
        try await phone.seed(try StoreFixtures.fullArchive())

        for failure in [CloudSyncFailure.notAuthenticated, .networkUnavailable, .quotaExceeded] {
            await cloud.failNext(.cloud(failure))
            await #expect(throws: BackupSyncError.cloud(failure)) { try await phone.sync.sync() }
            #expect(await phone.sync.status == CloudSyncStatus(phase: .failed(.cloud(failure)), lastSyncedAt: nil))
        }
        #expect(try await phone.sync.sync() == .uploaded)
        #expect(await phone.sync.status == CloudSyncStatus(phase: .synced, lastSyncedAt: now))
    }

    @Test func withoutTheEntitlementTheCoordinatorStaysUnavailable() async throws {
        let folder = TemporaryFolder()
        let sync = CloudKitAutoSyncCoordinator(store: try StationPublicStore(folder: folder.url),
                                               cloud: CloudKitBackupAdapter(capability: .noEntitlement))
        #expect(await sync.status == CloudSyncStatus(phase: .unavailable(.entitlementMissing), lastSyncedAt: nil))
        await #expect(throws: BackupSyncError.unavailable(.entitlementMissing)) { try await sync.sync() }
        await sync.start()
        #expect(!folder.names().contains(CloudKitAutoSyncCoordinator.baselineFileName))
    }

    @Test func aBurstOfEditsUploadsOnceAfterTheDebounce() async throws {
        let cloud = MemoryCloudRecords()
        let gate = Gate()
        let phone = try Device(cloud, debounce: .seconds(30), sleep: { _ in try await gate.wait() })
        try await phone.seed(try StoreFixtures.fullArchive())

        for id in UInt64(1_700_000_301)...1_700_000_303 {
            try await phone.store.update { _ = $0.pulls.merge([StoreFixtures.pull(id)], for: StoreFixtures.uid) }
            await phone.sync.localArchiveChanged()
        }
        #expect(await cloud.headerReads == 0)
        await gate.release()
        await phone.sync.settle()

        #expect(await cloud.headerReads == 1)
        #expect(await cloud.saves == 1)
        let remote = try #require(try await CloudKitBackupAdapter(records: cloud).fetchLatestBackup()?.archive)
        #expect(remote.pulls.history(of: uid).records.count == 5)
    }

    @Test func startedSyncFollowsStoreCommits() async throws {
        let cloud = MemoryCloudRecords()
        let phone = try Device(cloud)
        await phone.sync.start()
        await phone.sync.settle()
        #expect(await cloud.saves == 0)

        try await phone.seed(try StoreFixtures.fullArchive())
        #expect(await eventually { await cloud.saves == 1 })
        await phone.sync.stop()
    }

    @Test func hoYoLABCookiesNeverReachTheCloudPayload() async throws {
        let cloud = MemoryCloudRecords()
        let phone = try Device(cloud)
        try await phone.seed(try StoreFixtures.fullArchive())
        let secrets = ["ltoken-SECRET-4f1c", "cookie-token-SECRET-9a2e", "ltmid-SECRET-77"]
        let jar = try #require(HoYoLABCookieJar(cookieHeader: """
            ltuid_v2=200000042; ltoken_v2=\(secrets[0]); cookie_token_v2=\(secrets[1]); ltmid_v2=\(secrets[2])
            """))
        let keychain = MemorySecretStorage()
        try await phone.store.linkHoYoLAB(jar, roles: [StoreFixtures.role], selecting: uid,
                                          in: PublicKeychainVault(storage: keychain))
        #expect(secrets.allSatisfy { String(decoding: keychain.everything, as: UTF8.self).contains($0) })

        #expect(try await phone.sync.sync() == .uploaded)
        let record = try #require(await cloud.stored?.value)
        let payload = try (record.payload as NSData).decompressed(using: .lzfse) as Data
        let text = String(decoding: payload, as: UTF8.self) + record.header.fileName + record.header.digest.rawValue
        #expect(text.contains(#""linkedAccount" : "200000042""#))
        #expect(!secrets.contains { text.contains($0) })
        for name in ["ltoken", "cookie_token", "ltmid"] { #expect(!text.contains(name)) }
    }

    @Test func completedSyncsReleaseInFlightTaskHandleAcrossSequentialFailingAndOverlappingCalls() async throws {
        let cloud = MemoryCloudRecords()
        let phone = try Device(cloud)
        try await phone.seed(try StoreFixtures.fullArchive())

        for _ in 0..<20 {
            _ = try await phone.sync.sync()
        }
        #expect(await phone.sync.hasInFlightSync == false)

        await cloud.failNext(.cloud(.networkUnavailable))
        await #expect(throws: BackupSyncError.cloud(.networkUnavailable)) { try await phone.sync.sync() }
        #expect(await phone.sync.hasInFlightSync == false)

        let gate = Gate()
        await cloud.beforeNext(.header) { try? await gate.wait() }
        let coordinator = phone.sync
        async let concurrent: [CloudSyncOutcome] = withThrowingTaskGroup(of: CloudSyncOutcome.self) { group in
            for _ in 0..<8 {
                group.addTask { try await coordinator.sync() }
            }
            var outcomes: [CloudSyncOutcome] = []
            for try await outcome in group { outcomes.append(outcome) }
            return outcomes
        }
        #expect(await eventually { await coordinator.hasInFlightSync })
        await gate.release()
        let outcomes = try await concurrent
        #expect(outcomes.count == 8)
        #expect(await coordinator.hasInFlightSync == false)
    }

    @Test func extremeAndNonFiniteDatesClampSafelyWhenOrphaningOrQuarantiningBaselines() async throws {
        let maxSafe = Int(Double(Int.max).nextDown)
        #expect(CloudKitAutoSyncCoordinator.safeTimestamp(for: now) == Int(now.timeIntervalSince1970))
        #expect(CloudKitAutoSyncCoordinator.safeTimestamp(for: .distantPast) == Int(Date.distantPast.timeIntervalSince1970))
        #expect(CloudKitAutoSyncCoordinator.safeTimestamp(for: .distantFuture) == Int(Date.distantFuture.timeIntervalSince1970))
        #expect(CloudKitAutoSyncCoordinator.safeTimestamp(for: Date(timeIntervalSince1970: .nan)) == 0)
        #expect(CloudKitAutoSyncCoordinator.safeTimestamp(for: Date(timeIntervalSince1970: .infinity)) == maxSafe)
        #expect(CloudKitAutoSyncCoordinator.safeTimestamp(for: Date(timeIntervalSince1970: -.infinity)) == Int.min)
        #expect(CloudKitAutoSyncCoordinator.safeTimestamp(for: Date(timeIntervalSince1970: 1e20)) == maxSafe)
        #expect(CloudKitAutoSyncCoordinator.safeTimestamp(for: Date(timeIntervalSince1970: -1e20)) == Int.min)

        let cloud = MemoryCloudRecords()
        let phone = try Device(cloud)
        try await phone.seed(try StoreFixtures.fullArchive())
        #expect(try await phone.sync.sync() == .uploaded)

        // Removing archive.json forces reopening with canUseBaseline == false so readBaseline() orphans the old baseline.
        try FileManager.default.removeItem(at: phone.folder.file(StationPublicStore.archiveFileName))
        let reopened = CloudKitAutoSyncCoordinator(
            store: try StationPublicStore(folder: phone.folder.url),
            cloud: CloudKitBackupAdapter(records: cloud),
            now: { Date(timeIntervalSince1970: .infinity) }
        )
        #expect(try await reopened.sync() == .downloaded)
        #expect(phone.folder.names().contains { $0.hasPrefix("cloudkit-sync.orphaned-") })
        #expect(await reopened.hasInFlightSync == false)

        // Corrupt baseline with a NaN clock quarantines safely without trapping.
        try Data("{".utf8).write(to: phone.folder.file(CloudKitAutoSyncCoordinator.baselineFileName))
        let corruptSync = CloudKitAutoSyncCoordinator(
            store: try StationPublicStore(folder: phone.folder.url),
            cloud: CloudKitBackupAdapter(records: cloud),
            now: { Date(timeIntervalSince1970: .nan) }
        )
        _ = try? await corruptSync.sync()
        #expect(phone.folder.names().contains { $0.hasPrefix("cloudkit-sync.corrupt-") })
        #expect(await corruptSync.hasInFlightSync == false)
    }
}

private actor Gate {
    private var isOpen = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    /// Like `Task.sleep`, a cancelled wait throws.
    func wait() async throws {
        if !isOpen { await withCheckedContinuation { waiters.append($0) } }
        try Task.checkCancellation()
    }

    func release() {
        isOpen = true
        waiters.forEach { $0.resume() }
        waiters = []
    }
}

/// Another device saves `file` just before each of the next `count` saves, so each of those saves conflicts.
private func rivalSaves(_ count: Int, of file: PublicBackupFile, into cloud: MemoryCloudRecords) async {
    guard count > 0 else { return }
    await cloud.beforeNext(.save) {
        _ = try? await cloud.save(CloudBackupRecord(file: file), replacing: await cloud.stored?.version)
        await rivalSaves(count - 1, of: file, into: cloud)
    }
}
