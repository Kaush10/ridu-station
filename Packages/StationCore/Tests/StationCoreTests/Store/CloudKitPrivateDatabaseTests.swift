#if canImport(CloudKit)
import CloudKit
import Foundation
import Testing
@testable import StationCore

struct CloudKitPrivateDatabaseTests {
    private func blank() -> CKRecord {
        CKRecord(recordType: CloudKitPrivateDatabase.recordType, recordID: CloudKitPrivateDatabase.recordID)
    }

    @Test func smallPayloadsStayInlineAndLargeOnesMoveToAnAsset() throws {
        let staging = TemporaryFolder()
        try FileManager.default.createDirectory(at: staging.url, withIntermediateDirectories: true)
        let file = try PublicBackupCodec.export(try StoreFixtures.fullArchive(), exportedAt: StoreFixtures.now,
                                                timeZone: .gmt)
        let small = try CloudBackupRecord(file: file)
        let record = blank()

        #expect(try CloudKitPrivateDatabase.write(small, into: record, staging: staging.url) == nil)
        #expect(record["payload"] as? Data == small.payload)
        #expect(record["payloadAsset"] == nil)
        #expect(record["exportedAt"] as? Date == StoreFixtures.now)
        #expect(try CloudKitPrivateDatabase.backupRecord(of: record) == small)

        let noise = Data((0..<600_000).map { _ in UInt8.random(in: .min ... .max) })
        let large = CloudBackupRecord(header: small.header, payload: noise)
        let asset = try #require(try CloudKitPrivateDatabase.write(large, into: record, staging: staging.url))
        #expect(record["payload"] == nil)
        #expect((record["payloadAsset"] as? CKAsset)?.fileURL == asset)
        #expect(try CloudKitPrivateDatabase.backupRecord(of: record) == large)

        #expect(try CloudKitPrivateDatabase.write(small, into: record, staging: staging.url) == nil)
        #expect(record["payloadAsset"] == nil)
        #expect(try CloudKitPrivateDatabase.backupRecord(of: record) == small)
    }

    @Test func aRecordMissingItsFieldsIsUnreadable() {
        #expect(throws: BackupSyncError.unreadableBackup(.unreadable)) {
            try CloudKitPrivateDatabase.backupRecord(of: blank())
        }
    }

    @Test func aVersionForAnotherRecordTypeCannotAuthorizeAReplacement() {
        let other = CKRecord(recordType: "Other", recordID: CloudKitPrivateDatabase.recordID)
        #expect(throws: BackupSyncError.cloud(.serverConflict)) {
            try CloudKitPrivateDatabase.record(at: CloudKitPrivateDatabase.version(of: other))
        }
    }

    @Test func theServerChangeTagTravelsAsAnOpaqueVersion() throws {
        let record = blank()
        let restored = try CloudKitPrivateDatabase.record(at: CloudKitPrivateDatabase.version(of: record))
        #expect(restored.recordID == CloudKitPrivateDatabase.recordID)
        #expect(restored.recordType == "StationBackup")
        #expect(throws: BackupSyncError.cloud(.serverConflict)) {
            try CloudKitPrivateDatabase.record(at: CloudRecordVersion(token: Data("not an archive".utf8)))
        }
    }

    @Test func cloudKitErrorsBecomeTypedSyncStates() {
        let expected: [(CKError.Code, BackupSyncError)] = [
            (.notAuthenticated, .cloud(.notAuthenticated)),
            (.accountTemporarilyUnavailable, .cloud(.notAuthenticated)),
            (.managedAccountRestricted, .cloud(.notAuthenticated)),
            (.networkUnavailable, .cloud(.networkUnavailable)),
            (.networkFailure, .cloud(.networkUnavailable)),
            (.serviceUnavailable, .cloud(.serviceUnavailable)),
            (.requestRateLimited, .cloud(.serviceUnavailable)),
            (.zoneBusy, .cloud(.serviceUnavailable)),
            (.quotaExceeded, .cloud(.quotaExceeded)),
            (.serverRecordChanged, .cloud(.serverConflict)),
            (.missingEntitlement, .unavailable(.entitlementMissing)),
            (.badContainer, .unavailable(.entitlementMissing)),
            (.limitExceeded, .cloud(.rejected(code: CKError.Code.limitExceeded.rawValue))),
        ]
        for (code, error) in expected {
            #expect(BackupSyncError(cloudKit: CKError(code)) == error, "\(code)")
        }
        let partial = CKError(.partialFailure, userInfo: [
            CKPartialErrorsByItemIDKey: [CloudKitPrivateDatabase.recordID: CKError(.quotaExceeded)],
        ])
        #expect(BackupSyncError(cloudKit: partial) == .cloud(.quotaExceeded))
        #expect(BackupSyncError(cloudKit: URLError(.notConnectedToInternet)) == .cloud(.networkUnavailable))
    }

    @Test(arguments: [(CKAccountStatus.available, nil), (.noAccount, .cloud(.notAuthenticated)),
                      (.restricted, .cloud(.notAuthenticated)), (.temporarilyUnavailable, .cloud(.notAuthenticated)),
                      (.couldNotDetermine, .cloud(.serviceUnavailable))] as [(CKAccountStatus, BackupSyncError?)])
    func onlyAnAvailableAccountCanSync(status: CKAccountStatus, failure: BackupSyncError?) {
        #expect(BackupSyncError(accountStatus: status) == failure)
    }

    @Test func accountNotificationsReachTheStreamFromTheMomentItExists() async {
        let center = NotificationCenter()
        var changes = CloudKitPrivateDatabase.accountChanges(in: center, holding: nil).makeAsyncIterator()
        center.post(name: .CKAccountChanged, object: nil)
        center.post(name: .CKAccountChanged, object: nil)
        #expect(await changes.next() != nil)
    }

    /// An entitled build on an iPhone that is signed out of iCloud, or whose iCloud is restricted by its manager.
    @Test(arguments: [CKError.Code.notAuthenticated, .managedAccountRestricted, .accountTemporarilyUnavailable])
    func anUnusableICloudAccountKeepsBothCopiesAndRecovers(code: CKError.Code) async throws {
        let folder = TemporaryFolder()
        let store = try StationPublicStore(folder: folder.url)
        let cloud = MemoryCloudRecords()
        let adapter = CloudKitBackupAdapter(records: cloud)
        let sync = CloudKitAutoSyncCoordinator(store: store, cloud: adapter, now: { StoreFixtures.now })
        let archive = try StoreFixtures.fullArchive()
        try await store.update { $0 = archive }
        #expect(try await sync.sync() == .uploaded)
        let backup = await cloud.stored

        try await store.update { _ = $0.pulls.merge([StoreFixtures.pull(1_700_000_401)], for: StoreFixtures.uid) }
        let edited = await store.archive
        let refusal = BackupSyncError(cloudKit: CKError(code))
        await cloud.failNext(refusal)
        await #expect(throws: BackupSyncError.cloud(.notAuthenticated)) { try await sync.sync() }

        #expect(await sync.status == CloudSyncStatus(phase: .failed(.cloud(.notAuthenticated)),
                                                     lastSyncedAt: StoreFixtures.now))
        #expect(await store.archive == edited)
        #expect(await cloud.stored == backup)
        await cloud.failNext(refusal)
        await #expect(throws: BackupSyncError.cloud(.notAuthenticated)) { try await adapter.fetchLatestBackup() }

        #expect(try await sync.sync() == .uploaded)
        #expect(try await adapter.fetchLatestBackup()?.archive == edited)
    }

    @Test func partialFailureDeterministicUnwrappingAndUnknownItemDetection() {
        let otherID = CKRecord.ID(recordName: "unrelated-record")
        let mixedQuota = CKError(.partialFailure, userInfo: [
            CKPartialErrorsByItemIDKey: [
                otherID: CKError(.batchRequestFailed),
                CloudKitPrivateDatabase.recordID: CKError(.quotaExceeded),
            ],
        ])
        #expect(BackupSyncError(cloudKit: mixedQuota) == .cloud(.quotaExceeded))

        let mixedConflict = CKError(.partialFailure, userInfo: [
            CKPartialErrorsByItemIDKey: [
                otherID: CKError(.batchRequestFailed),
                CloudKitPrivateDatabase.recordID: CKError(.serverRecordChanged),
            ],
        ])
        #expect(BackupSyncError(cloudKit: mixedConflict) == .cloud(.serverConflict))

        let nestedUnknown = CKError(.partialFailure, userInfo: [
            CKPartialErrorsByItemIDKey: [
                CloudKitPrivateDatabase.recordID: CKError(.unknownItem),
            ],
        ])
        #expect(CloudKitPrivateDatabase.isUnknownItem(CKError(.unknownItem)))
        #expect(CloudKitPrivateDatabase.isUnknownItem(nestedUnknown))
        #expect(!CloudKitPrivateDatabase.isUnknownItem(mixedQuota))
    }

    @Test func cloudKitStagedAssetIsExcludedFromBackup() throws {
        let staging = TemporaryFolder()
        try StoreFiles.createFolder(staging.url)
        let record = blank()
        let header = CloudBackupHeader(fileName: "large.stationpublic.json", exportedAt: StoreFixtures.now,
                                       digest: CloudBackupDigest(rawValue: "abc"))
        let large = CloudBackupRecord(header: header, payload: Data(repeating: 0x5A, count: 600_000))
        let stagedURL = try #require(try CloudKitPrivateDatabase.write(large, into: record, staging: staging.url))
        #expect(try stagedURL.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    }
}
#endif
