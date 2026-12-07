import Foundation

/// The Watch's copy of the station, which the Watch app writes and its complications read through the App Group.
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

    /// Nil when nothing was saved, or what was saved can't be read by this build.
    public func load() -> WatchStationSnapshot? {
        guard let data = try? StoreFiles.read(file) else { return nil }
        return try? WatchWire.decodeSnapshot(data)
    }

    /// One atomic write, so a complication never reads half a snapshot.
    public func save(_ snapshot: WatchStationSnapshot) throws {
        try StoreFiles.createFolder(folder)
        try StoreFiles.write(WatchWire.encode(snapshot), to: file)
    }
}
