import Foundation
import Synchronization
import Testing
@testable import StationCore

/// Guest work and account links across migration, merges, switching, and half-finished saves.
struct ProfileContinuityTests {
    private let uid = StoreFixtures.uid
    private let otherUID = StoreFixtures.otherUID
    private let newRole = GameRole(uid: GameUID(rawValue: "1300002186")!, region: .asia, nickname: "Third Proxy", level: 27)
    private let savedTarget = PullTarget(agent: AgentID(1371), copy: .mindscape(1))!
    private let guestTarget = PullTarget(agent: AgentID(1091), copy: .mindscape(0))!
    private let savedClaim = "Special Visitor@2026-12-02T11:00:00"
    private let guestClaim = "All-New Program@2026-12-02T15:00:00"

    @Test(arguments: [PublicBackupCodec.ImportMode.merge, .replace])
    func guestBackupRestoresPlansAndClaimsWithoutAProfile(mode: PublicBackupCodec.ImportMode) async throws {
        let folder = TemporaryFolder()
        var guest = guestArchive()
        guest.plans.update(for: nil) {
            $0.setPity(GachaPity(pulls: 79, guaranteed: true), on: .wEngine, at: StoreFixtures.now)
        }
        let file = try PublicBackupCodec.export(guest, exportedAt: StoreFixtures.now, timeZone: .gmt)
        let backup = try PublicBackupCodec.decode(file.data)
        let store = try StationPublicStore(folder: folder.url)
        try await store.update { $0 = PublicBackupCodec.applying(backup, to: $0, mode: mode) }
        let restored = try await StationPublicStore(folder: folder.url).archive
        #expect(restored.profiles.selectedUID == nil)
        #expect(restored.plans == guest.plans)
        #expect(restored.claims.claimedEventIDs(of: nil) == [guestClaim])
    }

    @Test(arguments: [Int.min, -1, 80])
    func guestBackupRejectsPityOutsideTheChannelRange(pulls: Int) throws {
        var guest = guestArchive()
        guest.plans.update(for: nil) {
            $0.setPity(GachaPity(pulls: pulls, guaranteed: false), on: .wEngine, at: StoreFixtures.now)
        }
        let file = try PublicBackupCodec.export(guest, exportedAt: StoreFixtures.now, timeZone: .gmt)
        #expect(throws: PublicBackupError.unreadable) { try PublicBackupCodec.decode(file.data) }
    }

    @Test func guestFillsOnlyMissingBalancesAndChannels() throws {
        var plans = PullPlanStore()
        let wallet = try #require(PullWallet(polychromes: 1600, encryptedMasterTapes: 3))
        let pity = GachaPity(pulls: 24, guaranteed: true)
        plans.update(for: uid) { $0.setPity(.fresh, on: .exclusive, at: StoreFixtures.now) }
        plans.update(for: nil) {
            $0.setWallet(wallet, at: StoreFixtures.now)
            $0.setPity(pity, on: .exclusive, at: StoreFixtures.now)
            $0.setPity(pity, on: .wEngine, at: StoreFixtures.now)
        }
        plans.absorbGuest(into: uid)
        let saved = plans.planner(of: uid)
        #expect(saved.wallet == wallet)
        #expect(saved.walletSetAt == StoreFixtures.now)
        #expect(saved.pity(on: .exclusive) == .fresh)
        #expect(saved.pity(on: .wEngine) == pity)
    }

    @Test(arguments: [true, false])
    func migrationHandsGuestWorkToTheSavedProfile(guestIsLegacy: Bool) async throws {
        let legacy = TemporaryFolder()
        let shared = TemporaryFolder()
        let guest = guestArchive()
        let linked = try StoreFixtures.fullArchive()
        let older = try StationPublicStore(folder: legacy.url)
        try await older.update { $0 = guestIsLegacy ? guest : linked }
        let newer = try StationPublicStore(folder: shared.url)
        try await newer.update { $0 = guestIsLegacy ? linked : guest }

        let migrated = try StationPublicStore(folder: shared.url, migratingFrom: [legacy.url])
        #expect(await migrated.archive.profiles.selected == linked.profiles.selected)
        expectGuestWork(in: await migrated.archive)

        try await migrated.update { $0.roster.setStarred(true, agent: AgentID(1091), for: StoreFixtures.uid) }
        let reopened = try StationPublicStore(folder: shared.url, migratingFrom: [legacy.url])
        expectGuestWork(in: await reopened.archive)
        #expect(await reopened.archive == migrated.archive)
    }

    @Test func mergingGuestWorkTwiceAddsItOnceToTheSelectedProfileOnly() async throws {
        let folder = TemporaryFolder()
        let store = try StationPublicStore(folder: folder.url)
        let linked = try StoreFixtures.fullArchive()
        let guest = guestArchive()
        try await store.update { $0 = linked }

        for _ in 0..<2 {
            try await store.update { $0 = $0.merging(guest) }
            expectGuestWork(in: await store.archive)
        }

        try await store.update { archive throws(PublicArchiveError) in try archive.profiles.select(StoreFixtures.otherUID) }
        let reopened = try StationPublicStore(folder: folder.url)
        #expect(await reopened.archive.profiles.selectedUID == otherUID)
        expectGuestWork(in: await reopened.archive)
    }

    @Test func strandedGuestWorkStaysWithItsProfileWhenAnotherAccountIsLinked() async throws {
        let folder = TemporaryFolder()
        let stranded = try StoreFixtures.fullArchive().merging(guestArchive())
        try #require(stranded.plans.planner(of: nil).queue == [guestTarget])
        try StoreFiles.createFolder(folder.url)
        try StoreFiles.write(StoreFiles.encoder().encode(stranded), to: folder.file(StationPublicStore.archiveFileName))

        let store = try StationPublicStore(folder: folder.url)
        let vault = PublicKeychainVault(storage: MemorySecretStorage())
        try await store.linkHoYoLAB(try jar("200000086"), roles: [newRole], selecting: newRole.uid, in: vault)

        let archive = try await StationPublicStore(folder: folder.url).archive
        #expect(archive.profiles.selectedUID == newRole.uid)
        #expect(archive.plans.planner(of: newRole.uid) == PullPlanner())
        #expect(archive.claims.claimedEventIDs(of: newRole.uid).isEmpty)
        expectGuestWork(in: archive)
    }

    @Test func aFailedFirstLinkKeepsGuestWorkAndTheRetryHandsItToTheChosenProfile() async throws {
        let folder = TemporaryFolder()
        let store = try StationPublicStore(folder: folder.url)
        let guest = guestArchive()
        try await store.update { $0 = guest }
        let vault = PublicKeychainVault(storage: MemorySecretStorage())
        let session = try jar("200000042")
        let roles = [StoreFixtures.role, StoreFixtures.otherRole]

        try setSaving(false, in: folder)
        await #expect(throws: StationPublicStoreError.self) {
            try await store.linkHoYoLAB(session, roles: roles, selecting: StoreFixtures.otherUID, in: vault)
        }
        try setSaving(true, in: folder)
        #expect(try vault.accounts().isEmpty)
        #expect(await store.archive == guest)
        #expect(try await StationPublicStore(folder: folder.url).archive == guest)

        try await store.linkHoYoLAB(session, roles: roles, selecting: StoreFixtures.otherUID, in: vault)
        let archive = await store.archive
        #expect(try vault.load(session.accountID) == session)
        #expect(archive.profiles.selectedUID == otherUID)
        #expect(archive.plans.planner(of: otherUID).queue == [guestTarget])
        #expect(archive.claims.claimedEventIDs(of: otherUID) == [guestClaim])
        #expect(archive.plans.planner(of: uid) == PullPlanner())
        #expect(archive.claims.claimedEventIDs(of: uid).isEmpty)
    }

    @Test func aFailedSaveRestoresOnlyTheAccountItTouched() async throws {
        let folder = TemporaryFolder()
        let store = try StationPublicStore(folder: folder.url)
        let vault = PublicKeychainVault(storage: MemorySecretStorage())
        let first = try jar("200000042")
        let second = try jar("200000086")
        try await store.linkHoYoLAB(first, roles: [StoreFixtures.role], selecting: uid, in: vault)
        try await store.linkHoYoLAB(second, roles: [newRole], selecting: newRole.uid, in: vault)
        let linked = await store.archive

        try setSaving(false, in: folder)
        await #expect(throws: StationPublicStoreError.self) {
            try await store.unlinkHoYoLAB(second.accountID, in: vault)
        }
        let renamed = GameRole(uid: uid, region: .america, nickname: "Renamed Proxy", level: 61)
        let refreshed = try jar("200000042", token: "refreshed")
        await #expect(throws: StationPublicStoreError.self) {
            try await store.linkHoYoLAB(refreshed, roles: [renamed], selecting: renamed.uid, in: vault)
        }
        try setSaving(true, in: folder)
        #expect(try vault.load(first.accountID) == first)
        #expect(try vault.load(second.accountID) == second)
        #expect(await store.archive == linked)
        #expect(try await StationPublicStore(folder: folder.url).archive == linked)

        try await store.unlinkHoYoLAB(second.accountID, in: vault)
        #expect(try vault.accounts() == [first.accountID])
        #expect(await store.archive.profiles[newRole.uid] == PublicProfile(role: newRole, linkedAccount: nil))
        #expect(await store.archive.profiles[uid] == linked.profiles[uid])
    }

    @Test func aKeychainRefusalChangesNeitherGuestWorkNorALink() async throws {
        let folder = TemporaryFolder()
        let store = try StationPublicStore(folder: folder.url)
        let guest = guestArchive()
        try await store.update { $0 = guest }
        let storage = RefusingSecretStorage()
        let vault = PublicKeychainVault(storage: storage)
        let session = try jar("200000042")
        let refusal = StationPublicStoreError.keychain(RefusingSecretStorage.refusal)

        storage.setRefusing(true)
        await #expect(throws: refusal) {
            try await store.linkHoYoLAB(session, roles: [StoreFixtures.role], selecting: StoreFixtures.uid, in: vault)
        }
        #expect(await store.archive == guest)
        #expect(try await StationPublicStore(folder: folder.url).archive == guest)

        storage.setRefusing(false)
        try await store.linkHoYoLAB(session, roles: [StoreFixtures.role], selecting: uid, in: vault)
        let linked = await store.archive
        storage.setRefusing(true)
        await #expect(throws: refusal) { try await store.unlinkHoYoLAB(session.accountID, in: vault) }
        #expect(try vault.load(session.accountID) == session)
        #expect(await store.archive == linked)
        #expect(try await StationPublicStore(folder: folder.url).archive == linked)
    }

    private func guestArchive() -> PublicArchive {
        var archive = PublicArchive()
        archive.plans.update(for: nil) { $0 = PullPlanner(queue: [guestTarget]) }
        archive.claims.setClaimed(true, eventID: guestClaim, for: nil)
        return archive
    }

    /// `StoreFixtures.fullArchive()` plus guest work: the linked profile owns both, and its neighbour owns neither.
    private func expectGuestWork(in archive: PublicArchive, sourceLocation: SourceLocation = #_sourceLocation) {
        let planner = archive.plans.planner(of: uid)
        #expect(planner.activePlans.map(\.namedTargets) == [[savedTarget], [guestTarget]], sourceLocation: sourceLocation)
        #expect(planner.queue == [savedTarget], sourceLocation: sourceLocation)
        #expect(archive.claims.claimedEventIDs(of: uid) == [savedClaim, guestClaim], sourceLocation: sourceLocation)
        #expect(archive.plans.planner(of: otherUID) == PullPlanner(), sourceLocation: sourceLocation)
        #expect(archive.claims.claimedEventIDs(of: otherUID).isEmpty, sourceLocation: sourceLocation)
        #expect(archive.plans.planner(of: nil) == PullPlanner(), sourceLocation: sourceLocation)
        #expect(archive.claims.claimedEventIDs(of: nil).isEmpty, sourceLocation: sourceLocation)
    }

    private func jar(_ account: String, token: String = "fixture") throws -> HoYoLABCookieJar {
        try #require(HoYoLABCookieJar(cookieHeader: "ltuid_v2=\(account); ltoken_v2=\(token)-\(account)"))
    }

    /// An immutable file still reads, but nothing can replace it.
    private func setSaving(_ allowed: Bool, in folder: TemporaryFolder) throws {
        try FileManager.default.setAttributes([.immutable: !allowed],
                                              ofItemAtPath: folder.file(StationPublicStore.archiveFileName).path)
    }
}

private final class RefusingSecretStorage: SecretStorage {
    static let refusal = HoYoLABVaultError.keychain(status: -25308)

    private let items = MemorySecretStorage()
    private let isRefusing = Mutex(false)

    func setRefusing(_ refusing: Bool) {
        isRefusing.withLock { $0 = refusing }
    }

    func write(_ secret: Data, account: String) throws(HoYoLABVaultError) {
        try check()
        try items.write(secret, account: account)
    }

    func read(account: String) throws(HoYoLABVaultError) -> Data? {
        try items.read(account: account)
    }

    func remove(account: String) throws(HoYoLABVaultError) {
        try check()
        try items.remove(account: account)
    }

    func accounts() throws(HoYoLABVaultError) -> [String] {
        try items.accounts()
    }

    private func check() throws(HoYoLABVaultError) {
        if isRefusing.withLock({ $0 }) { throw Self.refusal }
    }
}
