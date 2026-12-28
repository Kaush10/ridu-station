import Foundation
import Testing
@testable import StationCore

struct PublicStoreMigrationTests {
    private let legacy = TemporaryFolder()
    private let shared = TemporaryFolder()
    private let now: @Sendable () -> Date = { StoreFixtures.now }

    @Test func migrationPreservesConflictingPullsInBothArchives() async throws {
        var source = StoreFixtures.archiveWithProfile()
        source.pulls.merge([StoreFixtures.pull(1), StoreFixtures.pull(2)], for: StoreFixtures.uid)
        try await seedLegacy(source)
        let store = try StationPublicStore(folder: shared.url, now: now)
        try await store.update { archive in
            archive.pulls.merge([StoreFixtures.pull(1, 1091, .s)], for: StoreFixtures.uid)
        }
        let original = try #require(legacy.bytes("archive.json"))
        let destination = try #require(shared.bytes("archive.json"))

        #expect(throws: StationPublicStoreError.rejected(.pullFileConflict)) { try openShared() }
        #expect(legacy.bytes("archive.json") == original)
        #expect(shared.bytes("archive.json") == destination)
        #expect(shared.bytes(".archive-migration-v1") == nil)
    }

    @Test func freshInstallRecordsCompletionWithoutWritingAnEmptyArchive() async throws {
        let store = try openShared()
        #expect(store.opening == .fresh)
        #expect(await store.archive == PublicArchive())
        #expect(shared.names() == [".archive-migration-v1", "widget-snapshot.json"])
        #expect(legacy.names().isEmpty)
    }

    @Test func upgradeMovesTheFullArchiveAndPublishesTheWidgetSnapshot() async throws {
        let archive = try StoreFixtures.fullArchive()
        try await seedLegacy(archive)

        let store = try openShared()

        #expect(store.opening == .loaded)
        #expect(await store.archive == archive)
        #expect(await store.archive.pulls.history(of: StoreFixtures.uid).records.map(\.id.rawValue).sorted()
                == [1_700_000_001, 1_700_000_002])
        #expect(PublicWidgetSnapshot.read(from: shared.url)?.selected?.endgame?.assault?.score == 14_920)
        #expect(legacy.bytes("archive.json") == nil)
    }

    @Test func anInterruptedCopyIsReplacedFromTheLegacyArchive() async throws {
        let archive = try StoreFixtures.fullArchive()
        try await seedLegacy(archive)
        try FileManager.default.createDirectory(at: shared.url, withIntermediateDirectories: true)
        try Data(#"{"schemaVersion":1,"profiles":"#.utf8).write(to: shared.file("archive.json.migration.tmp"))

        let store = try openShared()

        #expect(await store.archive == archive)
        #expect(shared.names() == [".archive-migration-v1", "archive.json", "widget-snapshot.json"])
        #expect(legacy.bytes("archive.json") == nil)
    }

    @Test func secondLaunchLeavesNewSharedWritesAndTheSentinelAlone() async throws {
        try await seedLegacy(try StoreFixtures.fullArchive())
        let store = try openShared()
        try await store.update { $0 = PublicArchive() }
        let written = try #require(shared.bytes("archive.json"))
        let sentinel = shared.file(".archive-migration-v1")
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: sentinel.path)
        try await seedLegacy(try StoreFixtures.fullArchive())

        let reopened = try openShared()

        #expect(await reopened.archive == PublicArchive())
        #expect(shared.bytes("archive.json") == written)
        #expect(try sentinel.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate == date)
        #expect(legacy.bytes("archive.json") != nil)
    }

    @Test func aCorruptSourceIsPreservedAndCanBeRetriedAfterRepair() async throws {
        try FileManager.default.createDirectory(at: legacy.url, withIntermediateDirectories: true)
        let damaged = Data(#"{"schemaVersion":1,"profiles":"#.utf8)
        try damaged.write(to: legacy.file("archive.json"))

        #expect(throws: StationPublicStoreError.self) { try openShared() }
        #expect(legacy.bytes("archive.json") == damaged)
        #expect(shared.names().isEmpty)

        let archive = try StoreFixtures.fullArchive()
        try FileManager.default.removeItem(at: legacy.file("archive.json"))
        try await seedLegacy(archive)
        #expect(try await openShared().archive == archive)
    }

    @Test func anExistingUnreadableDestinationDoesNotCauseLegacyDeletion() async throws {
        let archive = try StoreFixtures.fullArchive()
        try await seedLegacy(archive)
        let original = try #require(legacy.bytes("archive.json"))
        try FileManager.default.createDirectory(at: shared.url, withIntermediateDirectories: true)
        let damaged = Data("broken destination".utf8)
        try damaged.write(to: shared.file("archive.json"))

        #expect(throws: StationPublicStoreError.self) { try openShared() }
        #expect(legacy.bytes("archive.json") == original)
        #expect(shared.bytes("archive.json") == damaged)
        #expect(shared.names() == ["archive.json"])
    }

    @Test func interruptedCleanupMergesLegacyDataIntoAnExistingSharedArchive() async throws {
        var archive = try StoreFixtures.fullArchive()
        archive.plans.update(for: StoreFixtures.uid) { $0.createPlan(name: "Legacy plan", at: StoreFixtures.now) }
        try await seedLegacy(archive)
        let store = try StationPublicStore(folder: shared.url, now: now)
        try await store.update {
            $0.pulls.merge([StoreFixtures.pull(1_700_000_003)], for: StoreFixtures.uid)
            $0.plans.update(for: StoreFixtures.uid) { $0.createPlan(name: "Shared plan", at: StoreFixtures.now) }
        }

        let migrated = try openShared()
        let pulls = await migrated.archive.pulls.history(of: StoreFixtures.uid).records.map(\.id.rawValue).sorted()

        #expect(pulls == [1_700_000_001, 1_700_000_002, 1_700_000_003])
        let reopened = try StationPublicStore(folder: shared.url, now: now)
        let planner = await reopened.archive.plans.planner(of: StoreFixtures.uid)
        #expect(planner.plans.map(\.name) == ["Shared plan", "Default Plan", "Legacy plan"])
        #expect(planner.activePlan?.name == "Shared plan")
        #expect(PublicWidgetSnapshot.read(from: shared.url)?.selected?.endgame?.assault?.score == 14_920)
        #expect(legacy.bytes("archive.json") == nil)
    }

    @Test func interruptedCleanupKeepsAPlanEditedSinceItWasCopied() async throws {
        let uid = StoreFixtures.uid
        var copied = StoreFixtures.archiveWithProfile()
        copied.plans.update(for: uid) { $0.createPlan(name: "Winter", at: StoreFixtures.now) }
        try await seedLegacy(copied)
        var edited = copied
        let id = try #require(copied.plans.planner(of: uid).activePlanID)
        edited.plans.update(for: uid) { $0.renamePlan(id, to: "Spring", at: StoreFixtures.now.addingTimeInterval(60)) }
        let store = try StationPublicStore(folder: shared.url, now: now)
        try await store.update { [edited] in $0 = edited }

        #expect(try await openShared().archive == edited)
        #expect(legacy.bytes("archive.json") == nil)
    }

    @Test func settingsCopyIntoTheSharedDomainOnceAndKeepTheNewerValue() throws {
        let legacyName = "StationPublicSettings.Legacy.\(UUID().uuidString)"
        let sharedName = "StationPublicSettings.Shared.\(UUID().uuidString)"
        let previous = try #require(UserDefaults(suiteName: legacyName))
        let shared = try #require(UserDefaults(suiteName: sharedName))
        defer {
            previous.removePersistentDomain(forName: legacyName)
            shared.removePersistentDomain(forName: sharedName)
        }
        let key = "StationPublic.notify"
        let before = Data(#"{"batteryBeforeCap":true}"#.utf8)
        let updated = Data(#"{"batteryBeforeCap":false}"#.utf8)
        previous.set(before, forKey: key)
        previous.set(Data("test".utf8), forKey: "unrelated")

        StationPublicStore.migratePreferences([key], from: previous, to: shared)

        #expect(shared.data(forKey: key) == before)
        #expect(shared.data(forKey: "unrelated") == nil)
        shared.set(updated, forKey: key)

        StationPublicStore.migratePreferences([key], from: previous, to: shared)

        #expect(shared.data(forKey: key) == updated)
        #expect(previous.data(forKey: key) == before)
    }

    private func seedLegacy(_ archive: PublicArchive) async throws {
        let store = try StationPublicStore(folder: legacy.url, now: now)
        try await store.update { $0 = archive }
    }

    private func openShared() throws -> StationPublicStore {
        try StationPublicStore(folder: shared.url, migratingFrom: [legacy.url], now: now)
    }
}
