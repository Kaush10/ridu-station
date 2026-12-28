import Foundation
import Testing
@testable import StationCore

struct MultiAccountStoreTests {
    @Test func addsTwoAccountsToAnExistingArchiveAndDisconnectsOnlyTheRequestedAccount() async throws {
        let folder = TemporaryFolder()
        let old = try StoreFixtures.fullArchive()
        let firstRole = StoreFixtures.role
        let secondRole = StoreFixtures.otherRole
        let thirdRole = GameRole(uid: GameUID(rawValue: "1300002186")!, region: .asia, nickname: "Third Proxy", level: 27)
        let secondAlt = GameRole(uid: GameUID(rawValue: "1000000055")!, region: .america, nickname: "Alt", level: 20)
        let first = try jar("200000042")
        let second = try jar("200000077")
        let third = try jar("200000086")
        let vault = PublicKeychainVault(storage: MemorySecretStorage())
        let installer = try StationPublicStore(folder: folder.url)
        try await installer.update { $0 = old }
        try vault.save(first)

        let store = try StationPublicStore(folder: folder.url)
        #expect(await store.archive.profiles.selected?.linkedAccount == first.accountID)
        try await store.linkHoYoLAB(second, roles: [secondRole, secondAlt], selecting: secondRole.uid, in: vault)
        try await store.linkHoYoLAB(third, roles: [thirdRole], selecting: thirdRole.uid, in: vault)
        try await store.update { archive throws(PublicArchiveError) in
            try archive.recordToday(StoreFixtures.today(secondRole.uid, engagement: 300, battery: 77))
            archive.endgame.recordShiyuRead([StoreFixtures.previousShiyu], for: secondRole.uid, readAt: StoreFixtures.now)
            _ = archive.pulls.merge([StoreFixtures.pull(1_700_000_077)], for: secondRole.uid)
            archive.roster.recordStats(.init(activeDays: 72, agentsOwned: 9, bangboosOwned: 2, achievements: 12,
                                             shiyuFrontiers: 4, reputation: "Lv. 41"), for: secondRole.uid,
                                       readAt: StoreFixtures.now)
        }

        #expect(try vault.accounts() == [first.accountID, second.accountID, third.accountID])
        #expect(PublicWidgetSnapshot.read(from: folder.url)?.selected?.id == thirdRole.uid)
        try await store.update { archive throws(PublicArchiveError) in try archive.profiles.select(secondRole.uid) }
        let selected = try #require(PublicWidgetSnapshot.read(from: folder.url)?.selected)
        #expect(selected.id == secondRole.uid)
        #expect(selected.battery?.current == 77)

        try await store.unlinkHoYoLAB(second.accountID, in: vault)
        let reopened = try StationPublicStore(folder: folder.url)
        let archive = await reopened.archive
        #expect(try vault.accounts() == [first.accountID, third.accountID])
        #expect(try vault.load(first.accountID) == first)
        #expect(try vault.load(third.accountID) == third)
        #expect(archive.profiles.selected?.role == secondRole)
        #expect(archive.profiles[secondRole.uid]?.linkedAccount == nil)
        #expect(archive.profiles[secondAlt.uid]?.linkedAccount == nil)
        #expect(archive.profiles[thirdRole.uid]?.linkedAccount == third.accountID)
        #expect(archive.profiles[firstRole.uid]?.linkedAccount == first.accountID)
        #expect(archive.today[firstRole.uid]?.battery.current == 182)
        #expect(archive.today[secondRole.uid]?.battery.current == 77)
        #expect(archive.endgame.shiyuCycles(of: firstRole.uid).map { $0.cycle.id } == [62031, 62030])
        #expect(archive.endgame.shiyuCycles(of: secondRole.uid).map { $0.cycle.id } == [62030])
        #expect(archive.pulls.history(of: firstRole.uid).records.count == 2)
        #expect(archive.pulls.history(of: secondRole.uid).records.count == 1)
        #expect(archive.roster[secondRole.uid].stats?.value.activeDays == 72)
        #expect(archive.builds == old.builds)
        #expect(archive.claims == old.claims)
        let signedOut = try #require(PublicWidgetSnapshot.read(from: folder.url))
        #expect(signedOut.selected?.linked == false)
        #expect(signedOut.profile(firstRole.uid)?.linked == true)
        #expect(signedOut.profile(thirdRole.uid)?.linked == true)
    }

    @Test func onlySessionsWithoutAProfileAreRemoved() async throws {
        let folder = TemporaryFolder()
        let first = try jar("200000042")
        let second = try jar("200000077")
        let vault = PublicKeychainVault(storage: MemorySecretStorage())
        let store = try StationPublicStore(folder: folder.url)
        try await store.linkHoYoLAB(first, roles: [StoreFixtures.role], selecting: StoreFixtures.uid, in: vault)
        try await store.linkHoYoLAB(second, roles: [StoreFixtures.otherRole], selecting: StoreFixtures.otherUID, in: vault)
        try await store.removeUnlinkedSessions(from: vault)
        #expect(try vault.accounts() == [first.accountID, second.accountID])

        var other = PublicArchive()
        other.profiles.upsert(StoreFixtures.otherRole, linkedAccount: second.accountID)
        let backup = PublicBackup(exportedAt: StoreFixtures.now, archive: other)
        try await store.update { $0 = PublicBackupCodec.applying(backup, to: $0, mode: .replace) }
        try await StationPublicStore(folder: folder.url).removeUnlinkedSessions(from: vault)
        #expect(try vault.accounts() == [second.accountID])
    }

    @Test func anArchiveSetAsideAsCorruptKeepsItsSessions() async throws {
        let folder = TemporaryFolder()
        let vault = PublicKeychainVault(storage: MemorySecretStorage())
        let session = try jar("200000042")
        try await StationPublicStore(folder: folder.url)
            .linkHoYoLAB(session, roles: [StoreFixtures.role], selecting: StoreFixtures.uid, in: vault)
        try Data("corrupt archive".utf8).write(to: folder.file(StationPublicStore.archiveFileName))

        try await StationPublicStore(folder: folder.url).removeUnlinkedSessions(from: vault)
        #expect(try vault.accounts() == [session.accountID])

        let reopened = try StationPublicStore(folder: folder.url)
        try await reopened.removeUnlinkedSessions(from: vault)
        #expect(try vault.accounts() == [session.accountID])
    }

    @Test func rejectsAConflictingLinkWithoutReplacingTheOriginalSession() async throws {
        let folder = TemporaryFolder()
        let store = try StationPublicStore(folder: folder.url)
        let vault = PublicKeychainVault(storage: MemorySecretStorage())
        let role = StoreFixtures.role
        let original = try jar("200000042")
        let other = try jar("200000077")
        try await store.linkHoYoLAB(original, roles: [role], selecting: role.uid, in: vault)

        await #expect(throws: StationPublicStoreError.rejected(.profileLinkedToAnotherAccount(role.uid))) {
            try await store.linkHoYoLAB(other, roles: [role], selecting: role.uid, in: vault)
        }

        #expect(try vault.accounts() == [original.accountID])
        #expect(try vault.load(original.accountID) == original)
        #expect(await store.archive.profiles.selected?.linkedAccount == original.accountID)
    }

    @Test(arguments: [true, false])
    func unreadableSavedSessionCanBeReconnectedOrDisconnected(reconnect: Bool) async throws {
        let folder = TemporaryFolder()
        let store = try StationPublicStore(folder: folder.url)
        let storage = MemorySecretStorage()
        let vault = PublicKeychainVault(storage: storage)
        let role = StoreFixtures.role
        let session = try jar("200000042")
        try await store.linkHoYoLAB(session, roles: [role], selecting: role.uid, in: vault)
        storage.plant("damaged fixture", account: session.accountID.rawValue)

        if reconnect {
            try await store.linkHoYoLAB(session, roles: [role], selecting: role.uid, in: vault)
        } else {
            try await store.unlinkHoYoLAB(session.accountID, in: vault)
        }

        let reopened = try StationPublicStore(folder: folder.url)
        #expect(try vault.load(session.accountID)?.accountID == (reconnect ? session.accountID : nil))
        #expect(await reopened.archive.profiles.selected == PublicProfile(role: role, linkedAccount: reconnect ? session.accountID : nil))
    }

    private func jar(_ account: String) throws -> HoYoLABCookieJar {
        try #require(HoYoLABCookieJar(cookieHeader: "ltuid_v2=\(account); ltoken_v2=fixture-\(account)"))
    }
}
