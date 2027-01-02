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
    /// Hard ceiling matching WatchConnectivity's 65,536-byte (64 KiB) payload limit, checked before decoding.
    public static let maxPayloadBytes = 64 * 1024
    static let snapshotKey = "ridu.watch.snapshot"
    static let commandKey = "ridu.watch.command"
    static let uidKey = "ridu.watch.uid"
    static let resultKey = "ridu.watch.result"

    private struct Header: Decodable {
        let schemaVersion: Int
    }

    private enum ResultHeader: Decodable {
        case claimed(Header)
        case alreadyClaimed(Header)
        case accountMismatch
        case requiresPhone(reason: String)
        case failed(message: String)

        var schemaVersion: Int? {
            switch self {
            case .claimed(let header), .alreadyClaimed(let header): header.schemaVersion
            case .accountMismatch, .requiresPhone, .failed: nil
            }
        }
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
        let data: Data
        if let fast = FastWatchWireCodec.encode(snapshot) {
            data = fast
        } else {
            guard let encoded = try? JSONEncoder().encode(snapshot) else { throw .malformed }
            data = encoded
        }
        guard data.count <= maxPayloadBytes else { throw .tooLarge(bytes: data.count) }
        return data
    }

    static func decodeSnapshot(_ data: Data) throws(WatchPayloadError) -> WatchStationSnapshot {
        guard data.count <= maxPayloadBytes else { throw .tooLarge(bytes: data.count) }
        if let fast = FastWatchWireCodec.decode(data) {
            return fast
        }
        let decoder = JSONDecoder()
        if let snapshot = try? decoder.decode(WatchStationSnapshot.self, from: data) {
            guard snapshot.schemaVersion == WatchStationSnapshot.schemaVersion else {
                throw .unsupportedVersion(snapshot.schemaVersion)
            }
            guard snapshot.hasValidTimers else { throw .malformed }
            return snapshot
        }
        if let header = try? decoder.decode(Header.self, from: data),
           header.schemaVersion != WatchStationSnapshot.schemaVersion {
            throw .unsupportedVersion(header.schemaVersion)
        }
        throw .malformed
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
        guard let data = try? JSONEncoder().encode(result), data.count <= maxPayloadBytes else { return [:] }
        return [resultKey: data]
    }

    public static func result(in reply: [String: Any]) throws(WatchPayloadError) -> WatchCommandResult {
        guard let data = reply[resultKey] as? Data else { throw .missing }
        guard data.count <= maxPayloadBytes else { throw .tooLarge(bytes: data.count) }
        let decoder = JSONDecoder()
        if let result = try? decoder.decode(WatchCommandResult.self, from: data) {
            if let snapshot = result.snapshot {
                guard snapshot.schemaVersion == WatchStationSnapshot.schemaVersion else {
                    throw .unsupportedVersion(snapshot.schemaVersion)
                }
                guard snapshot.hasValidTimers else { throw .malformed }
            }
            return result
        }
        if let header = try? decoder.decode(ResultHeader.self, from: data),
           let version = header.schemaVersion, version != WatchStationSnapshot.schemaVersion {
            throw .unsupportedVersion(version)
        }
        throw .malformed
    }
}
