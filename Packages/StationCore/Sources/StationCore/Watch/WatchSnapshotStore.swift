import Foundation

/// The last published snapshot on iPhone or the Watch's offline copy in its App Group.
public struct WatchSnapshotStore: Hashable, Sendable {
    public static let folderName = "StationWatch"
    public static let fileName = "snapshot.json"

    public let folder: URL

    public init(folder: URL) {
        self.folder = folder
    }

    /// Nil when there is no App Group identifier or the system has no container for it.
    public init?(appGroupIdentifier: String?, containerForAppGroup: (String) -> URL? = {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0)
    }) {
        guard let appGroupIdentifier, !appGroupIdentifier.isEmpty,
              let container = containerForAppGroup(appGroupIdentifier) else { return nil }
        folder = container.appending(path: Self.folderName, directoryHint: .isDirectory)
    }

    private var file: URL { folder.appending(path: Self.fileName) }

    /// Nil when nothing was saved, or what was saved exceeds the payload ceiling or can't be read by this build.
    public func load() -> WatchStationSnapshot? {
        if let fileSize = (try? file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize,
           fileSize > WatchWire.maxPayloadBytes {
            StationLog.record(.refresh(.watchSnapshotRejected))
            return nil
        }
        guard let data = try? StoreFiles.read(file) else { return nil }
        do {
            return try WatchWire.decodeSnapshot(data)
        } catch {
            StationLog.record(.refresh(.watchSnapshotRejected))
            return nil
        }
    }

    /// One atomic write, so a complication never reads half a snapshot.
    public func save(_ snapshot: WatchStationSnapshot) throws {
        do {
            let data = try WatchWire.encode(snapshot)
            try StoreFiles.createFolder(folder)
            try StoreFiles.write(data, to: file)
        } catch {
            StationLog.record(.store(.watchSnapshotWriteFailed))
            throw error
        }
    }
}
