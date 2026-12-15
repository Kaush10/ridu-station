import Foundation
import Testing
@testable import StationCore

/// The archive file vanishing or breaking while a store has it open.
struct LostArchiveTests {
    enum Save: CaseIterable, Sendable { case edit, noChange, rejected, widgetFacts }

    private let folder = TemporaryFolder()
    private let thirdRole = GameRole(uid: GameUID(rawValue: "1300002186")!, region: .asia, nickname: "Third Proxy",
                                     level: 27)
    private let facts = PublicWidgetFacts(feed: [], checkIn: nil, gate: .open)
    private var file: URL { folder.file("archive.json") }

    @Test(arguments: Save.allCases)
    func aLostFileComesBackWithEverythingItHeld(save: Save) async throws {
        var expected = try StoreFixtures.fullArchive()
        let store = try await savedStore(expected)
        try FileManager.default.removeItem(at: file)

        switch save {
        case .edit:
            expected.claims.setClaimed(true, eventID: "after loss", for: StoreFixtures.uid)
            try await store.update { $0.claims.setClaimed(true, eventID: "after loss", for: StoreFixtures.uid) }
        case .noChange:
            try await store.update { _ in }
        case .rejected:
            let stranger = thirdRole.uid
            await #expect(throws: StationPublicStoreError.rejected(.unknownProfile(stranger))) {
                try await store.update { archive throws(PublicArchiveError) in try archive.profiles.select(stranger) }
            }
        case .widgetFacts:
            try await store.setWidgetFacts(facts)
        }

        #expect(await store.archive == expected)
        let reopened = try StationPublicStore(folder: folder.url)
        #expect(reopened.opening == .loaded)
        #expect(await reopened.archive == expected)
        #expect(folder.names() == ["archive.json", "widget-snapshot.json"])
    }

    @Test func accountChangesAfterALossKeepEveryProfile() async throws {
        let store = try await savedStore(try StoreFixtures.fullArchive())
        let vault = PublicKeychainVault(storage: MemorySecretStorage())
        let first = try jar("200000042")
        let third = try jar("200000086")
        try vault.save(first)

        try FileManager.default.removeItem(at: file)
        try await store.linkHoYoLAB(third, roles: [thirdRole], selecting: thirdRole.uid, in: vault)
        try FileManager.default.removeItem(at: file)
        try await store.unlinkHoYoLAB(first.accountID, in: vault)

        let archive = try await StationPublicStore(folder: folder.url).archive
        #expect(Set(archive.profiles.all.map(\.uid)) == [StoreFixtures.uid, StoreFixtures.otherUID, thirdRole.uid])
        #expect(archive.profiles.selected == PublicProfile(role: thirdRole, linkedAccount: third.accountID))
        #expect(archive.profiles[StoreFixtures.uid] == PublicProfile(role: StoreFixtures.role, linkedAccount: nil))
        #expect(archive.pulls.history(of: StoreFixtures.uid).records.count == 2)
        #expect(try vault.accounts() == [third.accountID])
    }

    @Test func aLostFileNeverUploadsAnEmptyArchiveOverTheICloudBackup() async throws {
        let archive = try StoreFixtures.fullArchive()
        let store = try await savedStore(archive)
        let records = MemoryCloudRecords()
        let cloud = CloudKitBackupAdapter(records: records)
        let sync = CloudKitAutoSyncCoordinator(store: store, cloud: cloud)
        #expect(try await sync.sync() == .uploaded)

        try FileManager.default.removeItem(at: file)
        try await store.setWidgetFacts(facts)

        #expect(try await sync.sync() == .unchanged)
        #expect(await records.saves == 1)
        #expect(try await cloud.fetchLatestBackup()?.archive == archive)
    }

    @Test(arguments: [PublicBackupCodec.ImportMode.merge, .replace])
    func restoringABackupAfterALossFollowsTheChosenMode(mode: PublicBackupCodec.ImportMode) async throws {
        let store = try await savedStore(try StoreFixtures.fullArchive())
        var other = PublicArchive()
        other.profiles.upsert(thirdRole, linkedAccount: nil)
        let exported = try PublicBackupCodec.export(other, exportedAt: StoreFixtures.now, timeZone: .gmt)
        let backup = try PublicBackupCodec.decode(exported.data)

        try FileManager.default.removeItem(at: file)
        try await store.update { $0 = PublicBackupCodec.applying(backup, to: $0, mode: mode) }

        let archive = try await StationPublicStore(folder: folder.url).archive
        switch mode {
        case .merge:
            #expect(Set(archive.profiles.all.map(\.uid)) == [StoreFixtures.uid, StoreFixtures.otherUID, thirdRole.uid])
            #expect(archive.profiles.selectedUID == StoreFixtures.uid)
            #expect(archive.pulls.history(of: StoreFixtures.uid).records.count == 2)
        case .replace:
            #expect(archive == other)
        }
    }

    @Test func aLossAfterAResetDoesNotBringOldDataBack() async throws {
        let store = try await savedStore(try StoreFixtures.fullArchive())
        try await store.update { $0 = PublicArchive() }
        try FileManager.default.removeItem(at: file)

        try await store.update { $0.claims.setClaimed(true, eventID: "after reset", for: nil) }

        var expected = PublicArchive()
        expected.claims.setClaimed(true, eventID: "after reset", for: nil)
        #expect(try await StationPublicStore(folder: folder.url).archive == expected)
    }

    @Test func aStoreThatNeverSavedWritesNoArchiveUntilItsFirstEdit() async throws {
        let store = try StationPublicStore(folder: folder.url)
        try await store.setWidgetFacts(facts)
        try await store.update { _ in }
        #expect(folder.names() == ["widget-snapshot.json"])

        try await store.update { $0.profiles.upsert(StoreFixtures.role, linkedAccount: nil) }
        #expect(try await StationPublicStore(folder: folder.url).archive.profiles.selected?.role == StoreFixtures.role)
    }

    @Test func restoringKeepsAFileAnotherWriterSavedFirst() throws {
        let theirs = Data("another process".utf8)
        try StoreFiles.createFolder(folder.url)
        try theirs.write(to: file)

        #expect(try StoreFiles.restoreIfMissing(Data("ours".utf8), to: file) == theirs)
        #expect(folder.bytes("archive.json") == theirs)
        #expect(folder.names() == ["archive.json"])
    }

    @Test func aSecondHandleContinuesFromTheRestoredFile() async throws {
        let first = try await savedStore(try StoreFixtures.fullArchive())
        let second = try StationPublicStore(folder: folder.url)
        try FileManager.default.removeItem(at: file)

        try await first.update { $0.claims.setClaimed(true, eventID: "first", for: StoreFixtures.uid) }
        try await second.update { $0.claims.setClaimed(true, eventID: "second", for: StoreFixtures.uid) }

        let archive = try await StationPublicStore(folder: folder.url).archive
        #expect(archive.claims.claimedEventIDs(of: StoreFixtures.uid)
            == ["Special Visitor@2026-12-02T11:00:00", "first", "second"])
        #expect(archive.pulls.history(of: StoreFixtures.uid).records.count == 2)
    }

    @Test func concurrentEditsSurviveAFileThatKeepsVanishing() async throws {
        let store = try StationPublicStore(folder: folder.url)
        let lost = file
        try await withThrowingTaskGroup(of: Void.self) { group in
            for id in UInt64(1)...120 {
                group.addTask {
                    try await store.update { _ = $0.pulls.merge([StoreFixtures.pull(id)], for: StoreFixtures.uid) }
                }
                if id.isMultiple(of: 3) {
                    // An unchanged save writes nothing, so this removes the file between two other saves.
                    group.addTask { try await store.update { _ in _ = try? FileManager.default.removeItem(at: lost) } }
                }
            }
            try await group.waitForAll()
        }
        // A removal can run after the last edit. The next save puts the file back.
        try await store.update { _ in }

        let reopened = try StationPublicStore(folder: folder.url)
        let pulls = await reopened.archive.pulls.history(of: StoreFixtures.uid).records.map(\.id.rawValue)
        #expect(pulls == Array(1...120))
        #expect(folder.names() == ["archive.json", "widget-snapshot.json"])
    }

    @Test func aHalfWrittenFileRefusesEditsAndLeavesBothCopiesAlone() async throws {
        let archive = try StoreFixtures.fullArchive()
        let store = try await savedStore(archive)
        let good = try #require(folder.bytes("archive.json"))
        let half = Data(good.prefix(good.count / 2))
        try half.write(to: file)

        await #expect(throws: StationPublicStoreError.unreadableArchive(file)) {
            try await store.update { $0.claims.setClaimed(true, eventID: "refused", for: StoreFixtures.uid) }
        }
        await #expect(throws: StationPublicStoreError.unreadableArchive(file)) { try await store.setWidgetFacts(facts) }
        #expect(await store.archive == archive)
        #expect(folder.bytes("archive.json") == half)
    }

    @Test func aLostFolderFailsTheSaveAndKeepsTheArchiveForWhenItReturns() async throws {
        let archive = try StoreFixtures.fullArchive()
        let store = try await savedStore(archive)
        try FileManager.default.removeItem(at: folder.url)

        await #expect(throws: StationPublicStoreError.self) { try await store.update { $0 = PublicArchive() } }
        #expect(await store.archive == archive)

        try StoreFiles.createFolder(folder.url)
        try await store.update { _ in }
        #expect(try await StationPublicStore(folder: folder.url).archive == archive)
    }

    private func savedStore(_ archive: PublicArchive) async throws -> StationPublicStore {
        let store = try StationPublicStore(folder: folder.url)
        try await store.update { $0 = archive }
        return store
    }

    private func jar(_ account: String) throws -> HoYoLABCookieJar {
        try #require(HoYoLABCookieJar(cookieHeader: "ltuid_v2=\(account); ltoken_v2=fixture-\(account)"))
    }
}
