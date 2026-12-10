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

    @Test func anEntitledBuildIsAvailableAndAnUnsignedOneIsNot() {
        #expect(CloudKitBackupAdapter(capability: .entitledBuild).availability == .available)
        #expect(CloudKitBackupAdapter(capability: .noEntitlement).availability == .unavailable(.entitlementMissing))
    }
}
#endif
