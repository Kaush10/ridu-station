import Foundation

/// Reads the Zenless Zone Zero pulls out of a UIGF v4 JSON file exported by a PC app. It never touches the network.
/// Format: https://uigf.org/en/standards/uigf.html
public enum UIGFPullImport {
    public enum ImportError: LocalizedError, Hashable, CaseIterable, Sendable {
        case tooLarge
        case unreadable
        case unsupportedVersion
        case noPulls
        case unsupportedServer
        case differentAccount
        case severalAccounts
        case unsupportedChannel
        case damagedPulls
        case contradictoryPulls
        case conflictsWithSavedPulls

        public var errorDescription: String? {
            switch self {
            case .tooLarge:
                "This file is too large to be a Signal Search export."
            case .unreadable:
                "This file can't be read. Choose the UIGF v4 JSON file your PC app exported."
            case .unsupportedVersion:
                "This file isn't in the UIGF v4 format. Choose UIGF v4 in your PC app and export again."
            case .noPulls:
                "This file has no Zenless Zone Zero pulls."
            case .unsupportedServer:
                "This file has no pulls from a global server (America, Europe, Asia, TW/HK/MO)."
            case .differentAccount:
                "This file has no pulls for the selected UID. Switch accounts or choose another file."
            case .severalAccounts:
                "This file has pulls from more than one account. Select a UID first, then import it again."
            case .unsupportedChannel:
                "This file has pulls from a Signal Search channel that isn't supported yet. Nothing was imported."
            case .damagedPulls:
                "Some pulls in this file have missing or invalid details. Nothing was imported."
            case .contradictoryPulls:
                "Some pulls in this file contradict each other. Nothing was imported."
            case .conflictsWithSavedPulls:
                "Some pulls in this file don't match the ones already saved. Nothing was imported."
            }
        }
    }

    public static let maximumBytes = 32 * 1024 * 1024
    static let maximumPullsPerAccount = 100_000

    /// Every supported row of the account must be valid, or nothing is imported. The summary carries no pity evidence: a file
    /// can't show that it holds every pull since the last S-rank.
    public static func read(_ data: Data, selected: GameUID?, archive: PullHistory,
                            now: Date) throws -> SignalSearchImporter.Summary {
        guard data.count <= maximumBytes else { throw ImportError.tooLarge }
        let file: UIGFFile
        do {
            file = try JSONDecoder().decode(UIGFFile.self, from: data)
        } catch let error as ImportError {
            throw error
        } catch {
            throw ImportError.unreadable
        }
        guard Self.isSupportedVersion(file.version) else { throw ImportError.unsupportedVersion }
        let accounts = file.accounts.filter { !$0.pulls.isEmpty }
        guard !accounts.isEmpty else { throw ImportError.noPulls }
        let (uid, region) = try account(in: accounts, selected: selected)
        let (records, sortedRecords, skipped) = try records(of: accounts.filter { $0.uid == uid.rawValue },
                                                            region: region, now: now)
        guard !records.isEmpty else { throw ImportError.unsupportedChannel }
        for saved in archive.records {
            if let record = records[saved.id], !record.isSamePull(as: saved) { throw ImportError.conflictsWithSavedPulls }
        }

        let newRecords = archive.isEmpty ? sortedRecords : sortedRecords.filter { !archive.contains($0.id) }
        var added = SignalChannel.allCases.reduce(into: [SignalChannel: Int]()) { $0[$1] = 0 }
        for record in newRecords {
            added[record.channel, default: 0] += 1
        }
        var progress = SignalSearchImporter.Progress()
        progress.count(sortedRecords)
        return SignalSearchImporter.Summary(uid: uid, importedAt: now, history: archive.merging(newRecords),
                                            added: added, newRecords: newRecords, progress: progress,
                                            pityEvidence: [:], skippedReruns: skipped)
    }

    private static func isSupportedVersion(_ version: String?) -> Bool {
        guard let version, version.hasPrefix("v4.") else { return false }
        let minor = version.utf8.dropFirst(3)
        return !minor.isEmpty && minor.allSatisfy { $0 >= 0x30 && $0 <= 0x39 }
    }

    private static func account(in accounts: [UIGFAccount],
                                selected: GameUID?) throws(ImportError) -> (GameUID, ServerRegion) {
        let global = Set(accounts.compactMap { GameUID(rawValue: $0.uid) }.filter { $0.region != nil })
        guard !global.isEmpty else { throw .unsupportedServer }
        if let selected, !global.contains(selected) { throw .differentAccount }
        guard selected != nil || global.count == 1 else { throw .severalAccounts }
        guard let uid = selected ?? global.first, let region = uid.region else { throw .unsupportedServer }
        return (uid, region)
    }

    private static func records(of accounts: [UIGFAccount], region: ServerRegion,
                                now: Date) throws(ImportError) -> ([PullID: PullRecord], [PullRecord], Int) {
        let totalRows = accounts.reduce(0) { $0 + $1.pulls.count }
        guard totalRows <= maximumPullsPerAccount else { throw .tooLarge }
        var skipped = 0
        var records: [PullID: PullRecord] = [:]
        records.reserveCapacity(totalRows)
        for account in accounts {
            guard let hours = account.timezone, (-12...14).contains(hours) else { throw .damagedPulls }
            // HoYo's ZZZ endpoint reports time zone 0 for server-local times, and Starward exports that 0 unchanged.
            // No ZZZ server runs on UTC, so 0 means the zone is missing.
            let utcOffset = hours == 0 ? region.utcOffsetSeconds : hours * 3600
            for pull in account.pulls {
                guard pull.uid == nil || pull.uid == account.uid else { throw .contradictoryPulls }
                // Starward exports independent rerun channels alongside the standard four.
                if pull.gachaType == "102" || pull.gachaType == "103" {
                    skipped += 1
                    continue
                }
                let record = try pull.record(utcOffset: utcOffset, now: now)
                if let earlier = records[record.id], !earlier.isSamePull(as: record) { throw .contradictoryPulls }
                records[record.id] = record
            }
        }
        let sortedRecords = records.values.sorted { $0.id < $1.id }
        // Pity counts pulls in ID order, so IDs that run against the clock aren't HoYo's.
        var lastTimeByChannel: [SignalChannel: Date] = [:]
        for record in sortedRecords {
            if let previous = lastTimeByChannel[record.channel], record.time < previous {
                throw .contradictoryPulls
            }
            lastTimeByChannel[record.channel] = record.time
        }
        return (records, sortedRecords, skipped)
    }
}

extension PullRecord {
    /// The name is left out because it depends on the export's language.
    func isSamePull(as other: PullRecord) -> Bool {
        id == other.id && channel == other.channel && itemID == other.itemID && rarity == other.rarity
            && time == other.time
    }
}

private struct UIGFFile: Decodable {
    let version: String?
    let accounts: [UIGFAccount]

    private enum CodingKeys: String, CodingKey { case info, nap }

    private struct Info: Decodable { let version: String? }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Info.self, forKey: .info)?.version
        accounts = try c.decodeIfPresent([UIGFAccount].self, forKey: .nap) ?? []
    }
}

private struct UIGFAccount: Decodable {
    let uid: String
    let timezone: Int?
    let pulls: [UIGFPull]

    private enum CodingKeys: String, CodingKey { case uid, timezone, list }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        uid = c.text(.uid) ?? ""
        timezone = c.text(.timezone).flatMap { Int($0) }
        var list = try c.nestedUnkeyedContainer(forKey: .list)
        var pulls: [UIGFPull] = []
        if let count = list.count {
            guard count <= UIGFPullImport.maximumPullsPerAccount else { throw UIGFPullImport.ImportError.tooLarge }
            pulls.reserveCapacity(count)
        }
        while !list.isAtEnd {
            guard pulls.count < UIGFPullImport.maximumPullsPerAccount else { throw UIGFPullImport.ImportError.tooLarge }
            pulls.append(try list.decode(UIGFPull.self))
        }
        self.pulls = pulls
    }
}

private struct UIGFPull: Decodable {
    private static let earliest = EventTime.WallClock(year: 2024, month: 7, day: 1, hour: 0, minute: 0, second: 0)!
    private static let clockTolerance: TimeInterval = 3600

    let uid: String?
    let id: String?
    let gachaType: String?
    let itemID: String?
    let name: String?
    let rankType: String?
    let time: String?
    let count: String?

    private enum CodingKeys: String, CodingKey {
        case uid, id, name, time, count
        case gachaType = "gacha_type"
        case itemID = "item_id"
        case rankType = "rank_type"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        uid = c.text(.uid)
        // A pull ID has 19 digits. A JSON number that long may already have been rounded, so only text counts.
        id = c.contains(.id) ? (try? c.decode(String.self, forKey: .id)) : nil
        gachaType = c.text(.gachaType)
        itemID = c.text(.itemID)
        name = c.text(.name)
        rankType = c.text(.rankType)
        time = c.text(.time)
        count = c.text(.count)
    }

    func record(utcOffset: Int, now: Date) throws(UIGFPullImport.ImportError) -> PullRecord {
        guard let gachaType = gachaType.flatMap({ Int($0) }) else { throw .damagedPulls }
        // Some trackers keep the game's 1001 form instead of the UIGF number.
        guard let channel = Self.channel(for: gachaType) else { throw .unsupportedChannel }
        guard let id, let pullID = Self.parsePullID(id),
              let item = itemID.flatMap({ Int($0) }), let kind = PullItemKind(itemID: item),
              let rarity = rankType.flatMap({ Rarity(signalRankType: $0) }),
              let rawName = name, let trimmed = Self.trimmedName(rawName),
              let rawTime = time, let wall = Self.parseWallClock(rawTime), wall >= Self.earliest,
              // Some apps write an empty count for a single pull.
              count == nil || count == "" || count == "1"
        else { throw .damagedPulls }
        let instant = wall.instant(atUTCOffset: utcOffset)
        guard GameClock.supportedInstants.contains(instant),
              instant <= now.addingTimeInterval(Self.clockTolerance) else { throw .damagedPulls }
        return PullRecord(id: pullID, channel: channel, itemID: item, name: trimmed, kind: kind, rarity: rarity,
                          time: instant)
    }

    private static func channel(for gachaType: Int) -> SignalChannel? {
        switch gachaType {
        case 1, 1001: .stable
        case 2, 2001: .exclusive
        case 3, 3001: .wEngine
        case 5, 5001: .bangboo
        default: nil
        }
    }

    private static func parsePullID(_ text: String) -> PullID? {
        let utf8 = text.utf8
        guard utf8.count == 19 else { return nil }
        var value: UInt64 = 0
        var first = true
        for byte in utf8 {
            let digit = byte &- 0x30
            guard digit <= 9, (!first || digit > 0) else { return nil }
            first = false
            let (mul, overflow1) = value.multipliedReportingOverflow(by: 10)
            let (add, overflow2) = mul.addingReportingOverflow(UInt64(digit))
            guard !overflow1, !overflow2 else { return nil }
            value = add
        }
        return PullID(rawValue: value)
    }

    private static func trimmedName(_ text: String) -> String? {
        let utf8 = text.utf8
        guard let first = utf8.first, let last = utf8.last else { return nil }
        let result: String
        if first > 0x20 && first < 0x7F && last > 0x20 && last < 0x7F {
            result = text
        } else {
            result = text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return (1...100).contains(result.count) ? result : nil
    }

    private static func parseWallClock(_ text: String) -> EventTime.WallClock? {
        let bytes = Array(text.utf8)
        if bytes.count == 19,
           bytes[4] == 0x2D, bytes[7] == 0x2D,
           (bytes[10] == 0x20 || bytes[10] == 0x54),
           bytes[13] == 0x3A, bytes[16] == 0x3A,
           let year = parseDigits(bytes, 0, 4),
           let month = parseDigits(bytes, 5, 2),
           let day = parseDigits(bytes, 8, 2),
           let hour = parseDigits(bytes, 11, 2),
           let minute = parseDigits(bytes, 14, 2),
           let second = parseDigits(bytes, 17, 2) {
            return EventTime.WallClock(year: year, month: month, day: day, hour: hour, minute: minute, second: second)
        }
        return EventTime.WallClock(text)
    }

    @inline(__always)
    private static func parseDigits(_ bytes: [UInt8], _ offset: Int, _ length: Int) -> Int? {
        var value = 0
        for index in offset..<(offset + length) {
            let digit = bytes[index] &- 0x30
            guard digit <= 9 else { return nil }
            value = value * 10 + Int(digit)
        }
        return value
    }
}

private extension KeyedDecodingContainer {
    /// Exporters disagree on which fields are numbers and which are text.
    func text(_ key: Key) -> String? {
        guard contains(key) else { return nil }
        if let text = try? decodeIfPresent(String.self, forKey: key) { return text }
        return (try? decodeIfPresent(Int.self, forKey: key)).map(String.init)
    }
}
