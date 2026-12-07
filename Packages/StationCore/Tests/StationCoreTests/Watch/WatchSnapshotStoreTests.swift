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
}
