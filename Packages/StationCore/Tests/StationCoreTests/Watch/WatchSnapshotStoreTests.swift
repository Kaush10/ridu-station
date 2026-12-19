import Foundation
import StationCore
import Testing

struct WatchSnapshotStoreTests {
    private let folder = FileManager.default.temporaryDirectory
        .appending(path: "WatchSnapshotStoreTests-\(UUID().uuidString)", directoryHint: .isDirectory)

    @Test func aSavedSnapshotLoadsBackInAnotherProcessesStore() throws {
        let sent = WatchSamples.snapshot(timers: [
            .init(kind: .shiyuDefense(.reached(frontier: 4)), title: "Shiyu Defense",
                  closesAt: WatchSamples.after(minutes: 900)),
        ])

        try WatchSnapshotStore(folder: folder).save(sent)

        #expect(WatchSnapshotStore(folder: folder).load() == sent)
    }

    @Test func theNewestSaveReplacesTheLast() throws {
        let store = WatchSnapshotStore(folder: folder)
        try store.save(WatchSamples.snapshot())
        let later = WatchSamples.snapshot(syncedAt: WatchSamples.after(minutes: 5), battery: nil)

        try store.save(later)

        #expect(store.load()?.syncedAt == WatchSamples.after(minutes: 5))
        #expect(store.load()?.battery == nil)
    }

    @Test func nothingSavedOrAnUnreadableFileLoadsAsNoSnapshot() throws {
        let store = WatchSnapshotStore(folder: folder)
        #expect(store.load() == nil)

        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("{\"schemaVersion\":1,\"battery\":".utf8).write(to: folder.appending(path: WatchSnapshotStore.fileName))
        #expect(store.load() == nil)

        try Data("{\"schemaVersion\":2}".utf8).write(to: folder.appending(path: WatchSnapshotStore.fileName))
        #expect(store.load() == nil)
    }

    @Test func theAppGroupFolderLivesInsideTheSharedContainer() throws {
        let container = URL(filePath: "/containers/group", directoryHint: .isDirectory)
        let store = try #require(WatchSnapshotStore(appGroupIdentifier: "group.example") {
            $0 == "group.example" ? container : nil
        })

        #expect(store.folder.path == "/containers/group/StationWatch")
        #expect(WatchSnapshotStore(appGroupIdentifier: "group.other") { $0 == "group.example" ? container : nil } == nil)
        #expect(WatchSnapshotStore(appGroupIdentifier: nil) { _ in container } == nil)
        #expect(WatchSnapshotStore(appGroupIdentifier: "") { _ in container } == nil)
    }

    @Test func oversizedFileOnDiskLoadsAsNilWhileExactPayloadLimitLoadsCleanly() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = WatchSnapshotStore(folder: folder)
        let sent = WatchSamples.snapshot()
        let encoded = try JSONEncoder().encode(sent)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: WatchSnapshotStore.fileName)

        let exactLimit = encoded + Data(repeating: 0x20, count: WatchWire.maxPayloadBytes - encoded.count)
        try exactLimit.write(to: file)
        #expect(store.load() == sent)

        let oneByteOver = exactLimit + Data([0x20])
        try oneByteOver.write(to: file)
        #expect(store.load() == nil)

        try Data(repeating: 0xFF, count: WatchWire.maxPayloadBytes + 1024).write(to: file)
        #expect(store.load() == nil)
    }

    @Test func savingAnOversizedOrUnencodableSnapshotPreservesExistingFileAndCreatesNoNewFolder() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = WatchSnapshotStore(folder: folder)
        var oversized = WatchSamples.snapshot()
        oversized.checkedInArt = Data(repeating: 0xAB, count: WatchWire.maxPayloadBytes)

        do {
            try store.save(oversized)
            Issue.record("Expected WatchPayloadError.tooLarge")
        } catch WatchPayloadError.tooLarge(let bytes) {
            #expect(bytes > WatchWire.maxPayloadBytes)
        }
        #expect(!FileManager.default.fileExists(atPath: folder.path))

        let baseline = WatchSamples.snapshot(revision: 4)
        try store.save(baseline)

        do {
            try store.save(oversized)
            Issue.record("Expected WatchPayloadError.tooLarge")
        } catch WatchPayloadError.tooLarge(let bytes) {
            #expect(bytes > WatchWire.maxPayloadBytes)
        }
        #expect(store.load() == baseline)

        let nonFinite = WatchSamples.snapshot(syncedAt: Date(timeIntervalSinceReferenceDate: .infinity))
        #expect(throws: WatchPayloadError.malformed) { try store.save(nonFinite) }
        #expect(store.load() == baseline)
    }
}
