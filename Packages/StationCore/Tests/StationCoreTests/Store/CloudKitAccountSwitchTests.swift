import Foundation
import Testing
@testable import StationCore

/// One iPhone moving between Apple IDs. `CloudAccountID.first` owns the two pulls the phone starts with.
struct CloudKitAccountSwitchTests {
    private static let firstPulls: Set<UInt64> = [1_700_000_001, 1_700_000_002]
    private static let secondPull: UInt64 = 1_700_900_001
    private static let edit: UInt64 = 1_700_000_777

    private struct Phone {
        let folder = TemporaryFolder()
        let cloud: MemoryCloudRecords
        let store: StationPublicStore
        let sync: CloudKitAutoSyncCoordinator

        init(_ cloud: MemoryCloudRecords) throws {
            self.cloud = cloud
            store = try StationPublicStore(folder: folder.url)
            sync = CloudKitAutoSyncCoordinator(store: store, cloud: CloudKitBackupAdapter(records: cloud),
                                               debounce: .zero, now: { StoreFixtures.now })
        }

        var pulls: Set<UInt64> { get async { CloudKitAccountSwitchTests.pulls(in: await store.archive) } }
        var baseline: Data? { folder.bytes("cloudkit-sync.json") }

        func addPull(_ id: UInt64) async throws {
            try await store.update { _ = $0.pulls.merge([StoreFixtures.pull(id)], for: StoreFixtures.uid) }
        }

        func relaunched() throws -> (store: StationPublicStore, sync: CloudKitAutoSyncCoordinator) {
            let store = try StationPublicStore(folder: folder.url)
            return (store, CloudKitAutoSyncCoordinator(store: store, cloud: CloudKitBackupAdapter(records: cloud),
                                                       now: { StoreFixtures.now }))
        }

        func rewriteBaseline(_ change: (inout [String: Any]) -> Void) throws {
            let data = try #require(baseline)
            var object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
            change(&object)
            try JSONSerialization.data(withJSONObject: object).write(to: folder.file("cloudkit-sync.json"))
        }
    }

    private static func pulls(in archive: PublicArchive) -> Set<UInt64> {
        Set([StoreFixtures.uid, StoreFixtures.otherUID].flatMap { archive.pulls.history(of: $0).records.map(\.id.rawValue) })
    }

    /// The pulls `account` holds in iCloud, or nil when it has no backup.
    private func backup(of account: CloudAccountID, in cloud: MemoryCloudRecords) async throws -> Set<UInt64>? {
        try await cloud.stored(for: account).map { Self.pulls(in: try $0.value.backup().archive) }
    }

    /// The phone synced its two pulls with the first account.
    private func syncedPhone(_ cloud: MemoryCloudRecords) async throws -> Phone {
        let phone = try Phone(cloud)
        let archive = try StoreFixtures.fullArchive()
        try await phone.store.update { $0 = archive }
        #expect(try await phone.sync.sync() == .uploaded)
        return phone
    }

    /// The second person backed up one pull of their own from another device.
    private func secondPersonBacksUp(to cloud: MemoryCloudRecords) async throws {
        var archive = PublicArchive()
        archive.profiles.upsert(StoreFixtures.otherRole, linkedAccount: nil)
        _ = archive.pulls.merge([StoreFixtures.pull(Self.secondPull)], for: StoreFixtures.otherUID)
        let file = try PublicBackupCodec.export(archive, exportedAt: StoreFixtures.now, timeZone: .gmt)
        let signedIn = await cloud.account
        await cloud.signIn(as: .second)
        _ = try await cloud.save(CloudBackupRecord(file: file), replacing: nil)
        await cloud.signIn(as: signedIn)
    }

    // MARK: Switching

    @Test(arguments: [false, true])
    func anAppleIDWithoutABackupReceivesNothingUntilConfirmed(edited: Bool) async throws {
        let cloud = MemoryCloudRecords()
        let phone = try await syncedPhone(cloud)
        if edited { try await phone.addPull(Self.edit) }
        let before = await phone.store.archive
        let baseline = phone.baseline

        await cloud.signIn(as: .second)
        let relaunched = try phone.relaunched()
        for sync in [phone.sync, phone.sync, relaunched.sync] {
            await #expect(throws: BackupSyncError.accountChanged(to: .second)) { try await sync.sync() }
            #expect(await sync.status.phase == .accountChanged(to: .second))
        }

        #expect(await phone.sync.status.lastSyncedAt == StoreFixtures.now)
        #expect(await cloud.stored(for: .second) == nil)
        #expect(try await backup(of: .first, in: cloud) == Self.firstPulls)
        #expect(await cloud.saves == 1)
        #expect(await phone.store.archive == before)
        #expect(await relaunched.store.archive == before)
        #expect(phone.baseline == baseline)
    }

    @Test(arguments: [false, true])
    func anAppleIDWithItsOwnBackupDoesNotReplaceOrReceiveThisPhonesRecords(edited: Bool) async throws {
        let cloud = MemoryCloudRecords()
        try await secondPersonBacksUp(to: cloud)
        let phone = try await syncedPhone(cloud)
        if edited { try await phone.addPull(Self.edit) }
        let before = await phone.store.archive

        await cloud.signIn(as: .second)
        await #expect(throws: BackupSyncError.accountChanged(to: .second)) { try await phone.sync.sync() }

        #expect(await phone.sync.status.phase == .accountChanged(to: .second))
        #expect(await phone.store.archive == before)
        #expect(try await backup(of: .second, in: cloud) == [Self.secondPull])
        #expect(try await backup(of: .first, in: cloud) == Self.firstPulls)
        #expect(await cloud.downloads == 0)
    }

    @Test func switchingBackResumesWithTheEditsMadeInBetween() async throws {
        let cloud = MemoryCloudRecords()
        try await secondPersonBacksUp(to: cloud)
        let phone = try await syncedPhone(cloud)

        await cloud.signIn(as: .second)
        _ = try? await phone.sync.sync()
        await cloud.signIn(as: .first)
        #expect(try await phone.sync.sync() == .unchanged)
        #expect(await phone.sync.status == CloudSyncStatus(phase: .synced, lastSyncedAt: StoreFixtures.now))

        await cloud.signIn(as: .second)
        try await phone.addPull(Self.edit)
        _ = try? await phone.sync.sync()
        await cloud.signIn(as: .first)
        #expect(try await phone.relaunched().sync.sync() == .uploaded)

        #expect(await phone.pulls == Self.firstPulls.union([Self.edit]))
        #expect(try await backup(of: .first, in: cloud) == Self.firstPulls.union([Self.edit]))
        #expect(try await backup(of: .second, in: cloud) == [Self.secondPull])
    }

    @Test func switchingBackCollectsWhatAnotherDeviceOfTheFirstAccountSynced() async throws {
        let cloud = MemoryCloudRecords()
        let phone = try await syncedPhone(cloud)
        let other = try Phone(cloud)
        _ = try await other.sync.sync()

        await cloud.signIn(as: .second)
        _ = try? await phone.sync.sync()
        await cloud.signIn(as: .first)
        try await other.addPull(Self.edit)
        #expect(try await other.sync.sync() == .uploaded)

        #expect(try await phone.sync.sync() == .downloaded)
        #expect(await phone.pulls == Self.firstPulls.union([Self.edit]))
    }

    // MARK: Confirming

    @Test func confirmingAMergeCombinesBothAndMovesThePhoneToTheNewAccount() async throws {
        let cloud = MemoryCloudRecords()
        try await secondPersonBacksUp(to: cloud)
        let phone = try await syncedPhone(cloud)
        await cloud.signIn(as: .second)
        _ = try? await phone.sync.sync()

        #expect(try await phone.sync.confirmAccount(.second, .merge) == .merged)

        let both = Self.firstPulls.union([Self.secondPull])
        #expect(await phone.sync.status == CloudSyncStatus(phase: .synced, lastSyncedAt: StoreFixtures.now))
        #expect(await phone.pulls == both)
        #expect(try await backup(of: .second, in: cloud) == both)
        #expect(try await backup(of: .first, in: cloud) == Self.firstPulls)

        // Sync runs again without asking, and the first account is now the one that needs confirming.
        #expect(try await phone.relaunched().sync.sync() == .unchanged)
        try await phone.addPull(Self.edit)
        #expect(try await phone.sync.sync() == .uploaded)
        await cloud.signIn(as: .first)
        await #expect(throws: BackupSyncError.accountChanged(to: .first)) { try await phone.sync.sync() }
        #expect(try await backup(of: .first, in: cloud) == Self.firstPulls)
    }

    @Test func confirmingAMergeIntoAnAccountWithoutABackupUploadsThisPhonesRecords() async throws {
        let cloud = MemoryCloudRecords()
        let phone = try await syncedPhone(cloud)
        await cloud.signIn(as: .second)

        #expect(try await phone.sync.confirmAccount(.second, .merge) == .uploaded)
        #expect(await phone.pulls == Self.firstPulls)
        #expect(try await backup(of: .second, in: cloud) == Self.firstPulls)
        #expect(try await phone.sync.sync() == .unchanged)
    }

    @Test func aConfirmedMergeSurvivesAFailedUploadAndARelaunch() async throws {
        let cloud = MemoryCloudRecords()
        try await secondPersonBacksUp(to: cloud)
        let phone = try await syncedPhone(cloud)
        await cloud.signIn(as: .second)
        await cloud.beforeNext(.record) { await cloud.failNext(.cloud(.networkUnavailable)) }
        await #expect(throws: BackupSyncError.cloud(.networkUnavailable)) {
            try await phone.sync.confirmAccount(.second, .merge)
        }
        #expect(await phone.pulls == Self.firstPulls)

        #expect(try await phone.relaunched().sync.sync() == .merged)
        #expect(try await backup(of: .second, in: cloud) == Self.firstPulls.union([Self.secondPull]))
    }

    @Test func confirmingAReplaceTakesTheNewAccountsBackupAndUploadsNothing() async throws {
        let cloud = MemoryCloudRecords()
        try await secondPersonBacksUp(to: cloud)
        let phone = try await syncedPhone(cloud)
        try await phone.addPull(Self.edit)
        await cloud.signIn(as: .second)

        #expect(try await phone.sync.confirmAccount(.second, .replaceWithBackup) == .downloaded)
        #expect(await phone.pulls == [Self.secondPull])
        #expect(try await backup(of: .second, in: cloud) == [Self.secondPull])
        #expect(try await backup(of: .first, in: cloud) == Self.firstPulls)
        #expect(await cloud.saves == 2)

        // A second tap answers nothing, so it can't discard what happened since.
        try await phone.addPull(Self.edit)
        #expect(try await phone.sync.confirmAccount(.second, .replaceWithBackup) == .uploaded)
        #expect(await phone.pulls == [Self.secondPull, Self.edit])
    }

    @Test func replacingWithABackupThatDoesNotExistKeepsWaiting() async throws {
        let cloud = MemoryCloudRecords()
        let phone = try await syncedPhone(cloud)
        let before = (await phone.store.archive, phone.baseline)
        await cloud.signIn(as: .second)

        await #expect(throws: BackupSyncError.accountChanged(to: .second)) {
            try await phone.sync.confirmAccount(.second, .replaceWithBackup)
        }
        #expect(await phone.sync.status.phase == .accountChanged(to: .second))
        #expect(await phone.store.archive == before.0)
        #expect(phone.baseline == before.1)
        #expect(await cloud.stored(for: .second) == nil)
    }

    @Test(arguments: [CloudAccountChoice.merge, .replaceWithBackup])
    func anAnswerForOneAccountNeverAppliesToAnother(choice: CloudAccountChoice) async throws {
        let cloud = MemoryCloudRecords()
        try await secondPersonBacksUp(to: cloud)
        let phone = try await syncedPhone(cloud)
        let before = await phone.store.archive

        await cloud.signIn(as: .third)
        await #expect(throws: BackupSyncError.accountChanged(to: .third)) {
            try await phone.sync.confirmAccount(.second, choice)
        }
        #expect(await phone.sync.status.phase == .accountChanged(to: .third))
        #expect(await cloud.stored(for: .third) == nil)
        #expect(await phone.store.archive == before)

        await cloud.signIn(as: .first)
        #expect(try await phone.sync.confirmAccount(.second, choice) == .unchanged)
        #expect(await phone.store.archive == before)
    }

    // MARK: Switching during a sync

    @Test(arguments: [MemoryCloudRecords.Call.accountID, .header])
    func aSwitchWhileReadingTheHeaderUploadsNothing(call: MemoryCloudRecords.Call) async throws {
        let cloud = MemoryCloudRecords()
        let phone = try await syncedPhone(cloud)
        try await phone.addPull(Self.edit)
        await cloud.beforeNext(call) { await cloud.signIn(as: .second) }

        await #expect(throws: BackupSyncError.accountChanged(to: .second)) { try await phone.sync.sync() }
        #expect(await cloud.stored(for: .second) == nil)
        #expect(await phone.pulls == Self.firstPulls.union([Self.edit]))
    }

    @Test func aSwitchWhileDownloadingDoesNotReplaceThisPhonesRecords() async throws {
        let cloud = MemoryCloudRecords()
        try await secondPersonBacksUp(to: cloud)
        let phone = try await syncedPhone(cloud)
        let other = try Phone(cloud)
        _ = try await other.sync.sync()
        try await other.addPull(Self.edit)
        _ = try await other.sync.sync()
        await cloud.beforeNext(.record) { await cloud.signIn(as: .second) }

        await #expect(throws: BackupSyncError.accountChanged(to: .second)) { try await phone.sync.sync() }
        #expect(await phone.pulls == Self.firstPulls)
        #expect(try await backup(of: .second, in: cloud) == [Self.secondPull])
        await cloud.signIn(as: .first)
        #expect(try await phone.sync.sync() == .downloaded)
        #expect(await phone.pulls == Self.firstPulls.union([Self.edit]))
    }

    @Test func aSwitchImmediatelyAfterTheFirstSaveCannotReplayItIntoAnotherAccount() async throws {
        let cloud = MemoryCloudRecords()
        let phone = try Phone(cloud)
        try await phone.addPull(Self.edit)
        await cloud.beforeNext(.save) { await cloud.beforeNext(.accountID) { await cloud.signIn(as: .second) } }

        await #expect(throws: BackupSyncError.accountChanged(to: .second)) { try await phone.sync.sync() }
        let relaunched = try phone.relaunched()
        await #expect(throws: BackupSyncError.accountChanged(to: .second)) { try await relaunched.sync.sync() }
        #expect(try await backup(of: .first, in: cloud) == [Self.edit])
        #expect(await cloud.stored(for: .second) == nil)
    }

    @Test func aSwitchRightAfterAnUploadLosesNeitherSide() async throws {
        let cloud = MemoryCloudRecords()
        let phone = try await syncedPhone(cloud)
        try await phone.addPull(Self.edit)
        await cloud.beforeNext(.save) { await cloud.beforeNext(.accountID) { await cloud.signIn(as: .second) } }

        await #expect(throws: BackupSyncError.accountChanged(to: .second)) { try await phone.sync.sync() }
        #expect(await cloud.stored(for: .second) == nil)
        await cloud.signIn(as: .first)
        _ = try await phone.sync.sync()
        #expect(await phone.pulls == Self.firstPulls.union([Self.edit]))
        #expect(try await backup(of: .first, in: cloud) == Self.firstPulls.union([Self.edit]))
    }

    // MARK: Signing out and account notifications

    @Test func signingOutKeepsTheRecordsAndTheBaseline() async throws {
        let cloud = MemoryCloudRecords()
        let phone = try await syncedPhone(cloud)
        let baseline = phone.baseline
        try await phone.addPull(Self.edit)

        await cloud.signIn(as: nil)
        await #expect(throws: BackupSyncError.cloud(.notAuthenticated)) { try await phone.sync.sync() }
        #expect(await phone.sync.status == CloudSyncStatus(phase: .failed(.cloud(.notAuthenticated)),
                                                           lastSyncedAt: StoreFixtures.now))
        #expect(phone.baseline == baseline)
        #expect(await phone.pulls == Self.firstPulls.union([Self.edit]))

        await cloud.signIn(as: .second)
        await #expect(throws: BackupSyncError.accountChanged(to: .second)) { try await phone.sync.sync() }
        await cloud.signIn(as: .first)
        #expect(try await phone.sync.sync() == .uploaded)
    }

    @Test func accountNotificationsMoveTheStatusWithoutAnEditOrARelaunch() async throws {
        let cloud = MemoryCloudRecords()
        let phone = try await syncedPhone(cloud)
        let sync = phone.sync
        let before = await phone.store.archive
        await sync.start()
        await sync.settle()
        #expect(await sync.status.phase == .synced)

        await cloud.signIn(as: .second)
        #expect(await eventually { await sync.status.phase == .accountChanged(to: .second) })
        await cloud.signIn(as: nil)
        #expect(await eventually { await sync.status.phase == .failed(.cloud(.notAuthenticated)) })
        await cloud.signIn(as: .first)
        #expect(await eventually { await sync.status.phase == .synced })

        #expect(await cloud.stored(for: .second) == nil)
        #expect(await cloud.saves == 1)
        #expect(await phone.store.archive == before)
        await sync.stop()
    }

    // MARK: Baselines that don't name a usable account

    @Test func aBaselineFromBeforeAccountsWereRecordedKeepsTheAccountThatHoldsItsBackup() async throws {
        let cloud = MemoryCloudRecords()
        let phone = try await syncedPhone(cloud)
        try phone.rewriteBaseline { $0["accountID"] = nil }

        #expect(try await phone.sync.sync() == .unchanged)
        #expect(await cloud.saves == 1)
        // The account is on file now, so even a later change to its backup can't be mistaken for a switch.
        let other = try Phone(cloud)
        _ = try await other.sync.sync()
        try await other.addPull(Self.edit)
        _ = try await other.sync.sync()
        #expect(try await phone.relaunched().sync.sync() == .downloaded)
        await cloud.signIn(as: .second)
        await #expect(throws: BackupSyncError.accountChanged(to: .second)) { try await phone.sync.sync() }
    }

    @Test(arguments: [false, true], [false, true])
    func aBaselineWithoutAnAccountAsksWhenTheBackupIsNotTheOneItNames(secondHasBackup: Bool, readable: Bool) async throws {
        let cloud = MemoryCloudRecords()
        if secondHasBackup { try await secondPersonBacksUp(to: cloud) }
        let phone = try await syncedPhone(cloud)
        if readable {
            try phone.rewriteBaseline { $0["accountID"] = nil }
        } else {
            try Data("{".utf8).write(to: phone.folder.file("cloudkit-sync.json"))
        }

        await cloud.signIn(as: .second)
        await #expect(throws: BackupSyncError.accountChanged(to: .second)) { try await phone.sync.sync() }
        #expect(await phone.pulls == Self.firstPulls)
        #expect(try await backup(of: .second, in: cloud) == (secondHasBackup ? [Self.secondPull] : nil))

        let merged = secondHasBackup ? Self.firstPulls.union([Self.secondPull]) : Self.firstPulls
        _ = try await phone.sync.confirmAccount(.second, .merge)
        #expect(await phone.pulls == merged)
        #expect(try await backup(of: .second, in: cloud) == merged)
        #expect(try await phone.sync.sync() == .unchanged)
    }

    @Test(arguments: [true, false])
    func aMissingBaselineAfterRecoveryStillRequiresAccountConfirmation(corrupt: Bool) async throws {
        let cloud = MemoryCloudRecords()
        let phone = try await syncedPhone(cloud)
        let url = phone.folder.file(CloudKitAutoSyncCoordinator.baselineFileName)
        // Simulate termination after setting the file aside and before committing its replacement.
        if corrupt {
            try Data("{".utf8).write(to: url)
            try StoreFiles.quarantineCorruptFile(url, at: StoreFixtures.now)
        } else {
            try StoreFiles.move(url, to: phone.folder.file("cloudkit-sync.orphaned-1-\(UUID().uuidString).json"))
        }
        await cloud.signIn(as: .second)
        let relaunched = try phone.relaunched()
        await #expect(throws: BackupSyncError.accountChanged(to: .second)) { try await relaunched.sync.sync() }
        #expect(await cloud.stored(for: .second) == nil)
    }

    @Test func aBaselineWithUnreadableRecordsStillNamesItsAccount() async throws {
        let cloud = MemoryCloudRecords()
        let phone = try await syncedPhone(cloud)
        try phone.rewriteBaseline { $0["archive"] = ["schemaVersion": 99] }

        await cloud.signIn(as: .second)
        await #expect(throws: BackupSyncError.accountChanged(to: .second)) { try await phone.sync.sync() }
        await cloud.signIn(as: .first)
        _ = try await phone.sync.sync()
        #expect(await phone.pulls == Self.firstPulls)
        #expect(try await backup(of: .first, in: cloud) == Self.firstPulls)
        #expect(await cloud.stored(for: .second) == nil)
    }

    @Test func aLostArchiveStillRemembersItsAccount() async throws {
        let cloud = MemoryCloudRecords()
        let phone = try await syncedPhone(cloud)
        try Data("{".utf8).write(to: phone.folder.file("archive.json"))
        await cloud.signIn(as: .second)

        let recovered = try phone.relaunched()
        await #expect(throws: BackupSyncError.accountChanged(to: .second)) { try await recovered.sync.sync() }
        try await recovered.store.update { _ = $0.pulls.merge([StoreFixtures.pull(Self.edit)], for: StoreFixtures.uid) }
        await #expect(throws: BackupSyncError.accountChanged(to: .second)) { try await recovered.sync.sync() }
        #expect(await cloud.stored(for: .second) == nil)

        // Back on the first account, the near-empty phone must not overwrite the good backup.
        await cloud.signIn(as: .first)
        let reopened = try phone.relaunched()
        #expect(try await reopened.sync.sync() == .merged)
        #expect(Self.pulls(in: await reopened.store.archive) == Self.firstPulls.union([Self.edit]))
        #expect(try await backup(of: .first, in: cloud) == Self.firstPulls.union([Self.edit]))
    }
}
