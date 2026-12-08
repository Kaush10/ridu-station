import Foundation
import Synchronization
import Testing
@testable import StationCore

private final class CallCounter: Sendable {
    let count = Mutex(0)
}

struct StorageFuzzTests {
    @Test func archiveRoundTripsPreserveEveryClaimAndRejectDamagedFiles() throws {
        let folder = TemporaryFolder()
        try FileManager.default.createDirectory(at: folder.url, withIntermediateDirectories: true)
        var corpus = SplitMix64(seed: 0xBAC0)
        var archive = try StoreFixtures.fullArchive()
        for region in ServerRegion.allCases {
            for _ in 0..<48 {
                archive.claims.setClaimed(true, eventID: "event-\(corpus.index(4000))", for: StoreFixtures.uid)
            }
            let backup = try PublicBackupCodec.export(archive, exportedAt: StoreFixtures.now, timeZone: region.timeZone)
            let url = folder.file(backup.fileName)
            try backup.data.write(to: url, options: .atomic)
            let decoded = try PublicBackupCodec.decode(Data(contentsOf: url))
            #expect(decoded.archive == archive)
            #expect(decoded.exportedAt == StoreFixtures.now)
            #expect(PublicBackupCodec.applying(decoded, to: archive, mode: .merge) == archive)
            for damaged in corpus.truncated(backup.data) {
                try damaged.write(to: url, options: .atomic)
                #expect(throws: PublicBackupError.unreadable) { try PublicBackupCodec.decode(Data(contentsOf: url)) }
            }
        }
    }

    @Test func catalogRoundTripsAndRejectsCorruptBytesAndDuplicateIDs() throws {
        let folder = TemporaryFolder()
        try FileManager.default.createDirectory(at: folder.url, withIntermediateDirectories: true)
        let url = folder.file("catalog.json")
        var corpus = SplitMix64(seed: 0xCA7A)
        let rows = (0..<64).map { CatalogSample.agent($0, "agent-\(corpus.index(10_000))") }
        let original = CatalogSample.json(agents: rows)
        let catalog = try PublicCatalog.decode(original)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        #expect(try PublicCatalog.decode(encoder.encode(catalog)) == catalog)
        for _ in 0..<8 {
            let i = corpus.index(rows.count)
            #expect(throws: CatalogError.invalid(.duplicateAgent(AgentID(i)))) {
                try PublicCatalog.decode(CatalogSample.json(agents: rows + [rows[i]]))
            }
        }
        let sorted = try JSONSerialization.data(withJSONObject: JSONSerialization.jsonObject(with: original),
                                               options: .sortedKeys)
        for damaged in corpus.truncated(sorted) + [Data([0xff])] {
            try damaged.write(to: url)
            #expect(throws: CatalogError.malformed) { try PublicCatalog.decode(Data(contentsOf: url)) }
        }
    }

    @Test func corruptArchiveRecoveryRetainsTheOriginalBytes() async throws {
        var corpus = SplitMix64(seed: 0xD15C)
        for data in [Data(), Data([0xff])] + corpus.truncated(try StoreFiles.encoder().encode(StoreFixtures.fullArchive())) {
            let folder = TemporaryFolder()
            try FileManager.default.createDirectory(at: folder.url, withIntermediateDirectories: true)
            try data.write(to: folder.file(StationPublicStore.archiveFileName))
            let store = try StationPublicStore(folder: folder.url, now: { StoreFixtures.now })
            guard case let .setAsideCorruptFile(saved) = store.opening else {
                Issue.record("Expected quarantine for \(data.count) bytes")
                continue
            }
            #expect(try Data(contentsOf: saved) == data)
            #expect(await store.archive == PublicArchive())
            try await store.update { $0.claims.setClaimed(true, eventID: "recovered", for: nil) }
            let reopened = try StationPublicStore(folder: folder.url)
            #expect(await reopened.archive.claims.claimedEventIDs(of: nil) == ["recovered"])
        }
    }

    @Test func concurrentMigrationAndUpdatesPreserveAllIndependentWrites() async throws {
        let source = TemporaryFolder(), target = TemporaryFolder()
        let legacy = try StationPublicStore(folder: source.url)
        try await legacy.update { $0.claims.setClaimed(true, eventID: "legacy", for: nil) }
        var corpus = SplitMix64(seed: 0xC011)
        let keys = (0..<48).map { "claim-\($0)-\(corpus.index(1000))" }
        try await withThrowingTaskGroup(of: Void.self) { group in
            for key in keys {
                group.addTask {
                    let store = try StationPublicStore(folder: target.url, migratingFrom: [source.url])
                    try await store.update { $0.claims.setClaimed(true, eventID: key, for: nil) }
                    let reader = try StationPublicStore(folder: target.url)
                    let claims = await reader.archive.claims.claimedEventIDs(of: nil)
                    #expect(claims.contains(key) && claims.contains("legacy"))
                }
            }
            try await group.waitForAll()
        }
        let reopened = try StationPublicStore(folder: target.url, migratingFrom: [source.url])
        #expect(await reopened.archive.claims.claimedEventIDs(of: nil) == Set(keys + ["legacy"]))
    }

    @Test func concurrentWatchReadersOnlySeeCompleteSnapshots() async throws {
        let folder = TemporaryFolder()
        try FileManager.default.createDirectory(at: folder.url, withIntermediateDirectories: true)
        let store = WatchSnapshotStore(folder: folder.url)
        for data in [Data(), Data([0xff, 0, 4])] {
            try data.write(to: folder.file(WatchSnapshotStore.fileName))
            #expect(store.load() == nil)
        }
        var corpus = SplitMix64(seed: 0x7A7C)
        let frames = (0..<24).map { _ in WatchSamples.snapshot(syncedAt: WatchSamples.after(minutes: Double(corpus.index(10_000)))) }
        try store.save(frames[0])
        try await withThrowingTaskGroup(of: Void.self) { group in
            for frame in frames {
                group.addTask {
                    let handle = WatchSnapshotStore(folder: folder.url)
                    let before = try #require(handle.load())
                    try handle.save(frame)
                    let after = try #require(handle.load())
                    #expect(frames.contains(before) && frames.contains(after))
                }
            }
            try await group.waitForAll()
        }
        let final = try #require(store.load())
        #expect(frames.contains(final))
    }

    @Test func concurrentCacheMissesRepairCorruptionOnceAndThenWorkOffline() async throws {
        let folder = TemporaryFolder()
        func cache() -> CompanionCache<Int> {
            CompanionCache(directory: folder.url, namespace: "numbers", freshFor: 60, now: { StoreFixtures.now })
        }
        let original = cache()
        _ = try await original.value(for: "key") { 10 }
        let directory = folder.file("numbers")
        let url = try #require(FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil).first)
        for damaged in [Data(), Data([0xff, 0])] {
            try damaged.write(to: url)
            let cold = cache()
            let calls = CallCounter()
            try await withThrowingTaskGroup(of: Int.self) { group in
                for _ in 0..<32 {
                    group.addTask {
                        try await cold.value(for: "key") {
                            calls.count.withLock { $0 += 1 }
                            return 42
                        }
                    }
                }
                for try await value in group { #expect(value == 42) }
            }
            #expect(calls.count.withLock { $0 } == 1)
            #expect(try await cache().value(for: "key") { throw URLError(.notConnectedToInternet) } == 42)
        }
    }
}

extension StorageFuzzTests {
    @Test func backupRejectsDatesOutsideTheGameCalendar() throws {
        let backup = try PublicBackupCodec.export(StoreFixtures.fullArchive(), exportedAt: StoreFixtures.now,
                                                  timeZone: .gmt)
        let text = String(decoding: backup.data, as: UTF8.self)
        for field in ["readAt", "expiresAt", "exportedAt"] {
            let pattern = #""\#(field)"\s*:\s*[\d.]+"#
            let damaged = text.replacingOccurrences(of: pattern, with: #""\#(field)":1e200"#,
                                                   options: .regularExpression)
            #expect(damaged != text)
            #expect(throws: PublicBackupError.unreadable) { try PublicBackupCodec.decode(Data(damaged.utf8)) }
        }
    }
}
