import Foundation

/// What the Watch can ask the iPhone to do.
public enum WatchCommand: Hashable, Sendable {
    case claimDailyCheckIn(uid: GameUID)
    case legacyClaimDailyCheckIn
}

public enum WatchCommandResult: Hashable, Codable, Sendable {
    case claimed(WatchStationSnapshot)
    case alreadyClaimed(WatchStationSnapshot)
    case accountMismatch
    /// The Watch shows "Open on iPhone".
    case requiresPhone(reason: String)
    case failed(message: String)

    public var snapshot: WatchStationSnapshot? {
        switch self {
        case .claimed(let snapshot), .alreadyClaimed(let snapshot): snapshot
        case .accountMismatch, .requiresPhone, .failed: nil
        }
    }
}

public enum WatchPayloadError: Error, Hashable, Sendable {
    case missing
    case tooLarge(bytes: Int)
    case unsupportedVersion(Int)
    case malformed
}

/// The dictionaries that cross `WCSession`: each carries one entry under its own key.
public enum WatchWire {
    public static let snapshotByteLimit = 5 * 1024
    static let snapshotKey = "ridu.watch.snapshot"
    static let commandKey = "ridu.watch.command"
    static let uidKey = "ridu.watch.uid"
    static let resultKey = "ridu.watch.result"

    private struct Header: Decodable {
        let schemaVersion: Int
    }

    public static func applicationContext(_ snapshot: WatchStationSnapshot) throws(WatchPayloadError) -> [String: Any] {
        let data = try encode(snapshot)
        guard data.count < snapshotByteLimit else { throw .tooLarge(bytes: data.count) }
        return [snapshotKey: data]
    }

    public static func snapshot(in context: [String: Any]) throws(WatchPayloadError) -> WatchStationSnapshot {
        guard let data = context[snapshotKey] as? Data else { throw .missing }
        return try decodeSnapshot(data)
    }

    static func encode(_ snapshot: WatchStationSnapshot) throws(WatchPayloadError) -> Data {
        guard let data = try? JSONEncoder().encode(snapshot) else { throw .malformed }
        return data
    }

    static func decodeSnapshot(_ data: Data) throws(WatchPayloadError) -> WatchStationSnapshot {
        guard let header = try? JSONDecoder().decode(Header.self, from: data) else { throw .malformed }
        guard header.schemaVersion == WatchStationSnapshot.schemaVersion else {
            throw .unsupportedVersion(header.schemaVersion)
        }
        guard let snapshot = try? JSONDecoder().decode(WatchStationSnapshot.self, from: data) else { throw .malformed }
        return snapshot
    }

    public static func message(_ command: WatchCommand) -> [String: Any] {
        switch command {
        case .claimDailyCheckIn(let uid):
            // A phone with the legacy command parser must reject the UID-bound request.
            [commandKey: "claimDailyCheckInForUID", uidKey: uid.rawValue]
        case .legacyClaimDailyCheckIn:
            [commandKey: "claimDailyCheckIn"]
        }
    }

    public static func command(in message: [String: Any]) -> WatchCommand? {
        switch message[commandKey] as? String {
        case "claimDailyCheckInForUID":
            (message[uidKey] as? String).flatMap(GameUID.init(rawValue:)).map(WatchCommand.claimDailyCheckIn)
        case "claimDailyCheckIn": .legacyClaimDailyCheckIn
        default: nil
        }
    }

    public static func reply(_ result: WatchCommandResult) -> [String: Any] {
        (try? JSONEncoder().encode(result)).map { [resultKey: $0] } ?? [:]
    }

    public static func result(in reply: [String: Any]) throws(WatchPayloadError) -> WatchCommandResult {
        guard let data = reply[resultKey] as? Data else { throw .missing }
        guard let result = try? JSONDecoder().decode(WatchCommandResult.self, from: data) else { throw .malformed }
        if let version = result.snapshot?.schemaVersion, version != WatchStationSnapshot.schemaVersion {
            throw .unsupportedVersion(version)
        }
        return result
    }
}
