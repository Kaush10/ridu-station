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
        if let fast = FastUIGFParser.read(data, selected: selected, archive: archive, now: now) {
            return try fast.get()
        }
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
        let (sortedRecords, skipped) = try records(of: accounts.filter { $0.uid == uid.rawValue }, region: region,
                                                   now: now)
        guard !sortedRecords.isEmpty else { throw ImportError.unsupportedChannel }
        return try finalizeImport(uid: uid, sortedRecords: sortedRecords, skipped: skipped, archive: archive, now: now)
    }

    fileprivate static func finalizeImport(
        uid: GameUID, sortedRecords: [PullRecord], skipped: Int, archive: PullHistory, now: Date
    ) throws(ImportError) -> SignalSearchImporter.Summary {
        let merged = archive.merge(PullHistory(validatedSortedUnique: sortedRecords))
        guard !merged.contradictsSaved else { throw .conflictsWithSavedPulls }

        var added = SignalChannel.allCases.reduce(into: [SignalChannel: Int]()) { $0[$1] = 0 }
        for record in merged.added {
            added[record.channel, default: 0] += 1
        }
        var progress = SignalSearchImporter.Progress()
        progress.count(sortedRecords)
        return SignalSearchImporter.Summary(uid: uid, importedAt: now, history: merged.history,
                                            added: added, newRecords: merged.added, progress: progress,
                                            pityEvidence: [:], skippedReruns: skipped)
    }

    fileprivate static func isSupportedVersion(_ version: String?) -> Bool {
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
                                now: Date) throws(ImportError) -> ([PullRecord], Int) {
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
        return (sortedRecords, skipped)
    }
}

extension PullRecord {
    /// The name is left out because it depends on the export's language.
    @inline(__always)
    func isSamePull(as other: PullRecord) -> Bool {
        id == other.id && channel == other.channel && itemID == other.itemID && rarity == other.rarity
            && timeReferenceInterval == other.timeReferenceInterval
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
    let hasValidMetadata: Bool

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
        name = try? c.decode(String.self, forKey: .name)
        rankType = c.text(.rankType)
        time = c.text(.time)
        // A missing count or an empty string denotes one pull. A malformed value is not an omission.
        let count = c.text(.count)
        hasValidMetadata = (!c.contains(.uid) || uid != nil) && (!c.contains(.count) || count == "" || count == "1")
    }

    func record(utcOffset: Int, now: Date) throws(UIGFPullImport.ImportError) -> PullRecord {
        guard let gachaType = gachaType.flatMap({ Int($0) }) else { throw .damagedPulls }
        // Some trackers keep the game's 1001 form instead of the UIGF number.
        guard let channel = Self.channel(for: gachaType) else { throw .unsupportedChannel }
        guard hasValidMetadata, let id, let pullID = Self.parsePullID(id),
              let item = itemID.flatMap({ Int($0) }), let kind = PullItemKind(itemID: item),
              let rarity = rankType.flatMap({ Rarity(signalRankType: $0) }),
              let rawName = name, let trimmed = Self.trimmedName(rawName),
              let rawTime = time, let wall = Self.parseWallClock(rawTime), wall >= Self.earliest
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
        if let parsed = text.utf8.withContiguousStorageIfAvailable({ buf -> EventTime.WallClock? in
            guard buf.count == 19, let ptr = buf.baseAddress else { return nil }
            return Self.parseWallClockBytes(ptr, 0, 19)
        }) {
            return parsed
        }
        return EventTime.WallClock(text)
    }

    @inline(__always)
    static func parseWallClockBytes(_ ptr: UnsafePointer<UInt8>, _ offset: Int, _ length: Int) -> EventTime.WallClock? {
        guard length == 19,
              ptr[offset &+ 4] == 0x2D, ptr[offset &+ 7] == 0x2D,
              (ptr[offset &+ 10] == 0x20 || ptr[offset &+ 10] == 0x54),
              ptr[offset &+ 13] == 0x3A, ptr[offset &+ 16] == 0x3A,
              let year = parseDigits(ptr, offset, 4),
              let month = parseDigits(ptr, offset &+ 5, 2),
              let day = parseDigits(ptr, offset &+ 8, 2),
              let hour = parseDigits(ptr, offset &+ 11, 2),
              let minute = parseDigits(ptr, offset &+ 14, 2),
              let second = parseDigits(ptr, offset &+ 17, 2) else {
            return nil
        }
        return EventTime.WallClock(year: year, month: month, day: day, hour: hour, minute: minute, second: second)
    }

    @inline(__always)
    private static func parseDigits(_ ptr: UnsafePointer<UInt8>, _ offset: Int, _ length: Int) -> Int? {
        var value = 0
        var i = 0
        while i < length {
            let digit = ptr[offset &+ i] &- 0x30
            guard digit <= 9 else { return nil }
            value = value &* 10 &+ Int(digit)
            i &+= 1
        }
        return value
    }
}

/// Fast UTF-8 byte scanner for clean UIGF v4 exports. Returns `nil` on any escape sequence, non-standard JSON
/// structure, or edge case so the standard `JSONDecoder` path preserves every validation and error contract.
private enum FastUIGFParser {
    private static let earliest = EventTime.WallClock(year: 2024, month: 7, day: 1, hour: 0, minute: 0, second: 0)!
    private static let clockTolerance: TimeInterval = 3600

    private struct RawAccount {
        let uid: String
        let timezone: Int?
        let listRange: Range<Int>
        let listEmpty: Bool
    }

    static func read(_ data: Data, selected: GameUID?, archive: PullHistory,
                     now: Date) -> Result<SignalSearchImporter.Summary, UIGFPullImport.ImportError>? {
        guard data.count >= 1024 else { return nil }
        return data.withUnsafeBytes { raw -> Result<SignalSearchImporter.Summary, UIGFPullImport.ImportError>? in
            guard let ptr = raw.bindMemory(to: UInt8.self).baseAddress else { return nil }
            let count = raw.count
            var i = 0
            skipWS(ptr, count, &i)
            guard i < count, ptr[i] == 0x7B else { return nil } // '{'
            i &+= 1

            var version: String?
            var rawAccounts: [RawAccount] = []
            var sawInfo = false
            var sawNap = false

            skipWS(ptr, count, &i)
            guard i < count else { return nil }
            if ptr[i] != 0x7D {
                while true {
                    skipWS(ptr, count, &i)
                    guard i < count else { return nil }
                    let kStart = i
                    guard skipPlainString(ptr, count, &i) else { return nil }
                    let keyStart = kStart &+ 1
                    let keyEnd = i &- 1
                    skipWS(ptr, count, &i)
                    guard i < count, ptr[i] == 0x3A else { return nil }
                    i &+= 1
                    skipWS(ptr, count, &i)

                    if equalsLiteral(ptr, keyStart, keyEnd, "info") {
                        guard !sawInfo else { return nil }
                        sawInfo = true
                        guard let parsedVersion = parseInfoVersion(ptr, count, &i) else { return nil }
                        version = parsedVersion
                    } else if equalsLiteral(ptr, keyStart, keyEnd, "nap") {
                        guard !sawNap else { return nil }
                        sawNap = true
                        guard let parsedAccounts = scanNapAccounts(ptr, count, &i) else { return nil }
                        rawAccounts = parsedAccounts
                    } else {
                        guard skipJSONValue(ptr, count, &i) else { return nil }
                    }
                    skipWS(ptr, count, &i)
                    guard i < count else { return nil }
                    if ptr[i] == 0x2C { i &+= 1; continue }
                    if ptr[i] == 0x7D { i &+= 1; break }
                    return nil
                }
            } else {
                i &+= 1
            }
            skipWS(ptr, count, &i)
            guard i == count else { return nil }

            guard UIGFPullImport.isSupportedVersion(version) else { return nil }
            let nonEmpty = rawAccounts.filter { !$0.listEmpty }
            guard !nonEmpty.isEmpty else { return nil }
            let global = Set(nonEmpty.compactMap { GameUID(rawValue: $0.uid) }.filter { $0.region != nil })
            guard !global.isEmpty else { return nil }
            if let selected, !global.contains(selected) { return nil }
            guard selected != nil || global.count == 1 else { return nil }
            guard let uid = selected ?? global.first, let region = uid.region else { return nil }

            let matchingAccounts = nonEmpty.filter { $0.uid == uid.rawValue }
            var records: [PullRecord] = []
            records.reserveCapacity(min(UIGFPullImport.maximumPullsPerAccount, max(64, count / 140)))
            var totalRows = 0
            var skipped = 0
            var strictlyAscending = true
            var strictlyDescending = true
            var nameCache = NameCache()
            var dayCache = DayCache()
            let maxRef = now.addingTimeInterval(clockTolerance).timeIntervalSinceReferenceDate
            let minSupportedRef = GameClock.supportedInstants.lowerBound.timeIntervalSinceReferenceDate
            let maxSupportedRef = GameClock.supportedInstants.upperBound.timeIntervalSinceReferenceDate

            for account in matchingAccounts {
                guard let hours = account.timezone, (-12...14).contains(hours) else { return nil }
                let utcOffset = hours == 0 ? region.utcOffsetSeconds : hours * 3600
                var pos = account.listRange.lowerBound
                let end = account.listRange.upperBound
                guard pos < end, ptr[pos] == 0x5B else { return nil } // '['
                pos &+= 1
                skipWS(ptr, end, &pos)
                if pos < end, ptr[pos] == 0x5D { continue }
                while true {
                    totalRows &+= 1
                    guard totalRows <= UIGFPullImport.maximumPullsPerAccount else { return .failure(.tooLarge) }
                    skipWS(ptr, end, &pos)
                    guard let parsed = parsePullObject(ptr, end, &pos, accountUID: account.uid,
                                                       utcOffset: utcOffset, maxRef: maxRef,
                                                       minSupportedRef: minSupportedRef,
                                                       maxSupportedRef: maxSupportedRef,
                                                       nameCache: &nameCache, dayCache: &dayCache) else {
                        return nil
                    }
                    switch parsed {
                    case .skipRerun:
                        skipped &+= 1
                    case .record(let rec):
                        if let prev = records.last {
                            if rec.id <= prev.id { strictlyAscending = false }
                            if rec.id >= prev.id { strictlyDescending = false }
                        }
                        records.append(rec)
                    }
                    skipWS(ptr, end, &pos)
                    guard pos < end else { return nil }
                    if ptr[pos] == 0x2C { pos &+= 1; continue }
                    if ptr[pos] == 0x5D { pos &+= 1; break }
                    return nil
                }
            }

            guard !records.isEmpty else { return nil }
            let sortedRecords: [PullRecord]
            if strictlyAscending {
                sortedRecords = records
            } else if strictlyDescending {
                sortedRecords = records.reversed()
            } else {
                var byID: [PullID: PullRecord] = [:]
                byID.reserveCapacity(records.count)
                for rec in records {
                    if let earlier = byID[rec.id], !earlier.isSamePull(as: rec) {
                        return .failure(.contradictoryPulls)
                    }
                    byID[rec.id] = rec
                }
                sortedRecords = byID.values.sorted { $0.id < $1.id }
            }

            var lastEx = -Double.infinity
            var lastWE = -Double.infinity
            var lastSt = -Double.infinity
            var lastBb = -Double.infinity
            for rec in sortedRecords {
                let t = rec.timeReferenceInterval
                switch rec.channel {
                case .exclusive:
                    if t < lastEx { return .failure(.contradictoryPulls) }
                    lastEx = t
                case .wEngine:
                    if t < lastWE { return .failure(.contradictoryPulls) }
                    lastWE = t
                case .stable:
                    if t < lastSt { return .failure(.contradictoryPulls) }
                    lastSt = t
                case .bangboo:
                    if t < lastBb { return .failure(.contradictoryPulls) }
                    lastBb = t
                }
            }

            do throws(UIGFPullImport.ImportError) {
                return .success(try UIGFPullImport.finalizeImport(
                    uid: uid, sortedRecords: sortedRecords, skipped: skipped, archive: archive, now: now
                ))
            } catch {
                return .failure(error)
            }
        }
    }

    private struct NameCache {
        var starts = (0, 0, 0, 0, 0, 0, 0, 0)
        var lens = (0, 0, 0, 0, 0, 0, 0, 0)
        var values = ("", "", "", "", "", "", "", "")

        @inline(__always)
        mutating func intern(_ ptr: UnsafePointer<UInt8>, start: Int, len: Int) -> String? {
            let slot = (len &+ Int(ptr[start]) &+ Int(ptr[start &+ len &- 1])) & 7
            let hitLen: Int
            let hitStart: Int
            switch slot {
            case 0: hitLen = lens.0; hitStart = starts.0
            case 1: hitLen = lens.1; hitStart = starts.1
            case 2: hitLen = lens.2; hitStart = starts.2
            case 3: hitLen = lens.3; hitStart = starts.3
            case 4: hitLen = lens.4; hitStart = starts.4
            case 5: hitLen = lens.5; hitStart = starts.5
            case 6: hitLen = lens.6; hitStart = starts.6
            default: hitLen = lens.7; hitStart = starts.7
            }
            if hitLen == len && memcmp(ptr + start, ptr + hitStart, len) == 0 {
                switch slot {
                case 0: return values.0
                case 1: return values.1
                case 2: return values.2
                case 3: return values.3
                case 4: return values.4
                case 5: return values.5
                case 6: return values.6
                default: return values.7
                }
            }
            var isASCII = true
            var k = start
            let end = start &+ len
            while k < end {
                if ptr[k] >= 0x80 { isASCII = false; break }
                k &+= 1
            }
            let decoded: String
            if isASCII {
                guard len >= 1 && len <= 100 else { return nil }
                decoded = String(decoding: UnsafeBufferPointer(start: ptr + start, count: len), as: UTF8.self)
            } else {
                guard let text = String(bytes: UnsafeBufferPointer(start: ptr + start, count: len), encoding: .utf8),
                      (1...100).contains(text.count) else { return nil }
                decoded = text
            }
            switch slot {
            case 0: starts.0 = start; lens.0 = len; values.0 = decoded
            case 1: starts.1 = start; lens.1 = len; values.1 = decoded
            case 2: starts.2 = start; lens.2 = len; values.2 = decoded
            case 3: starts.3 = start; lens.3 = len; values.3 = decoded
            case 4: starts.4 = start; lens.4 = len; values.4 = decoded
            case 5: starts.5 = start; lens.5 = len; values.5 = decoded
            case 6: starts.6 = start; lens.6 = len; values.6 = decoded
            default: starts.7 = start; lens.7 = len; values.7 = decoded
            }
            return decoded
        }
    }

    private struct DayCache {
        var year = -1
        var month = -1
        var day = -1
        var daySeconds = 0

        @inline(__always)
        mutating func secondsSinceEpoch(_ ptr: UnsafePointer<UInt8>, _ offset: Int, _ length: Int) -> Int? {
            guard length == 19,
                  ptr[offset &+ 4] == 0x2D, ptr[offset &+ 7] == 0x2D,
                  (ptr[offset &+ 10] == 0x20 || ptr[offset &+ 10] == 0x54),
                  ptr[offset &+ 13] == 0x3A, ptr[offset &+ 16] == 0x3A else { return nil }
            @inline(__always)
            func d2(_ p: Int) -> Int? {
                let a = ptr[p] &- 0x30
                let b = ptr[p &+ 1] &- 0x30
                guard a <= 9 && b <= 9 else { return nil }
                return Int(a) &* 10 &+ Int(b)
            }
            guard let yHi = d2(offset), let yLo = d2(offset &+ 2),
                  let m = d2(offset &+ 5), let d = d2(offset &+ 8),
                  let h = d2(offset &+ 11), let min = d2(offset &+ 14), let s = d2(offset &+ 17),
                  h <= 23, min <= 59, s <= 59 else { return nil }
            let y = yHi &* 100 &+ yLo
            let baseDaySec: Int
            if y == year && m == month && d == day {
                baseDaySec = daySeconds
            } else {
                guard let gameDay = GameDay(year: y, month: m, day: d) else { return nil }
                year = y; month = m; day = d
                baseDaySec = gameDay.index &* 86_400
                daySeconds = baseDaySec
            }
            return baseDaySec &+ h &* 3600 &+ min &* 60 &+ s
        }
    }

    private enum PullParseResult {
        case record(PullRecord)
        case skipRerun
    }

    private static let earliestEpochSeconds = earliest.secondsSinceEpoch

    private static func parsePullObject(
        _ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int,
        accountUID: String, utcOffset: Int, maxRef: Double,
        minSupportedRef: Double, maxSupportedRef: Double,
        nameCache: inout NameCache, dayCache: inout DayCache
    ) -> PullParseResult? {
        guard i < count, ptr[i] == 0x7B else { return nil } // '{'
        i &+= 1

        var hasGacha = false
        var gachaRaw = 0
        var hasID = false
        var pullIDRaw: UInt64 = 0
        var hasItemID = false
        var itemIDRaw = 0
        var hasRank = false
        var rarity = Rarity.unknown
        var hasName = false
        var name = ""
        var hasTime = false
        var wallSeconds = 0

        skipWS(ptr, count, &i)
        guard i < count, ptr[i] != 0x7D else { return nil }
        while true {
            skipWS(ptr, count, &i)
            guard i < count else { return nil }
            let kStart = i
            guard skipPlainString(ptr, count, &i) else { return nil }
            let keyStart = kStart &+ 1
            let keyLen = (i &- 1) &- keyStart
            skipWS(ptr, count, &i)
            guard i < count, ptr[i] == 0x3A else { return nil }
            i &+= 1
            skipWS(ptr, count, &i)

            switch keyLen {
            case 2: // "id"
                if ptr[keyStart] == 0x69 && ptr[keyStart &+ 1] == 0x64 {
                    guard !hasID, let parsed = parseQuoted19DigitID(ptr, count, &i) else { return nil }
                    pullIDRaw = parsed
                    hasID = true
                } else {
                    guard skipJSONValue(ptr, count, &i) else { return nil }
                }
            case 3: // "uid"
                if equalsLiteral(ptr, keyStart, keyStart &+ 3, "uid") {
                    guard let uidText = parseStringOrIntText(ptr, count, &i), uidText == accountUID else { return nil }
                } else {
                    guard skipJSONValue(ptr, count, &i) else { return nil }
                }
            case 4: // "name" | "time"
                if equalsLiteral(ptr, keyStart, keyStart &+ 4, "name") {
                    guard !hasName else { return nil }
                    let sStart = i
                    guard skipPlainString(ptr, count, &i) else { return nil }
                    let nStart = sStart &+ 1
                    let nLen = (i &- 1) &- nStart
                    guard nLen > 0, ptr[nStart] > 0x20, ptr[nStart] < 0x7F,
                          ptr[nStart &+ nLen &- 1] > 0x20, ptr[nStart &+ nLen &- 1] < 0x7F,
                          let interned = nameCache.intern(ptr, start: nStart, len: nLen) else { return nil }
                    name = interned
                    hasName = true
                } else if equalsLiteral(ptr, keyStart, keyStart &+ 4, "time") {
                    guard !hasTime else { return nil }
                    let sStart = i
                    guard skipPlainString(ptr, count, &i) else { return nil }
                    let tStart = sStart &+ 1
                    let tLen = (i &- 1) &- tStart
                    guard let sec = dayCache.secondsSinceEpoch(ptr, tStart, tLen),
                          sec >= earliestEpochSeconds else { return nil }
                    wallSeconds = sec
                    hasTime = true
                } else {
                    guard skipJSONValue(ptr, count, &i) else { return nil }
                }
            case 5: // "count"
                if equalsLiteral(ptr, keyStart, keyStart &+ 5, "count") {
                    guard parseCountOneOrEmpty(ptr, count, &i) else { return nil }
                } else {
                    guard skipJSONValue(ptr, count, &i) else { return nil }
                }
            case 7: // "item_id"
                if equalsLiteral(ptr, keyStart, keyStart &+ 7, "item_id") {
                    guard !hasItemID, let parsed = parseQuotedOrPlainInt(ptr, count, &i) else { return nil }
                    itemIDRaw = parsed
                    hasItemID = true
                } else {
                    guard skipJSONValue(ptr, count, &i) else { return nil }
                }
            case 9: // "rank_type"
                if equalsLiteral(ptr, keyStart, keyStart &+ 9, "rank_type") {
                    guard !hasRank, let parsed = parseRankType(ptr, count, &i) else { return nil }
                    rarity = parsed
                    hasRank = true
                } else {
                    guard skipJSONValue(ptr, count, &i) else { return nil }
                }
            case 10: // "gacha_type"
                if equalsLiteral(ptr, keyStart, keyStart &+ 10, "gacha_type") {
                    guard !hasGacha, let parsed = parseQuotedOrPlainInt(ptr, count, &i) else { return nil }
                    gachaRaw = parsed
                    hasGacha = true
                } else {
                    guard skipJSONValue(ptr, count, &i) else { return nil }
                }
            default:
                guard skipJSONValue(ptr, count, &i) else { return nil }
            }

            skipWS(ptr, count, &i)
            guard i < count else { return nil }
            if ptr[i] == 0x2C { i &+= 1; continue }
            if ptr[i] == 0x7D { i &+= 1; break }
            return nil
        }

        guard hasGacha else { return nil }
        if gachaRaw == 102 || gachaRaw == 103 { return .skipRerun }
        let channel: SignalChannel
        switch gachaRaw {
        case 1, 1001: channel = .stable
        case 2, 2001: channel = .exclusive
        case 3, 3001: channel = .wEngine
        case 5, 5001: channel = .bangboo
        default: return nil
        }
        guard hasID, hasItemID, hasRank, hasName, hasTime,
              let kind = PullItemKind(itemID: itemIDRaw) else { return nil }
        let ref = (Double(wallSeconds) - Double(utcOffset)) - Date.timeIntervalBetween1970AndReferenceDate
        guard ref >= minSupportedRef, ref < maxSupportedRef, ref <= maxRef else { return nil }
        return .record(PullRecord(id: PullID(rawValue: pullIDRaw), channel: channel, itemID: itemIDRaw,
                                  name: name, kind: kind, rarity: rarity, timeReferenceInterval: ref))
    }

    private static func parseInfoVersion(_ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int) -> String? {
        guard i < count, ptr[i] == 0x7B else { return nil }
        i &+= 1
        var version: String?
        skipWS(ptr, count, &i)
        guard i < count else { return nil }
        if ptr[i] == 0x7D { i &+= 1; return nil }
        while true {
            skipWS(ptr, count, &i)
            guard i < count else { return nil }
            let kStart = i
            guard skipPlainString(ptr, count, &i) else { return nil }
            let keyStart = kStart &+ 1
            let keyEnd = i &- 1
            skipWS(ptr, count, &i)
            guard i < count, ptr[i] == 0x3A else { return nil }
            i &+= 1
            skipWS(ptr, count, &i)
            if equalsLiteral(ptr, keyStart, keyEnd, "version") {
                let sStart = i
                guard version == nil, skipPlainString(ptr, count, &i),
                      let parsed = decodeASCIIOrUTF8(ptr, sStart &+ 1, i &- 1) else { return nil }
                version = parsed
            } else {
                guard skipJSONValue(ptr, count, &i) else { return nil }
            }
            skipWS(ptr, count, &i)
            guard i < count else { return nil }
            if ptr[i] == 0x2C { i &+= 1; continue }
            if ptr[i] == 0x7D { i &+= 1; return version }
            return nil
        }
    }

    private static func scanNapAccounts(_ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int) -> [RawAccount]? {
        guard i < count, ptr[i] == 0x5B else { return nil } // '['
        i &+= 1
        skipWS(ptr, count, &i)
        guard i < count else { return nil }
        if ptr[i] == 0x5D { i &+= 1; return [] }
        var accounts: [RawAccount] = []
        while true {
            skipWS(ptr, count, &i)
            guard i < count, ptr[i] == 0x7B else { return nil }
            i &+= 1
            var uid: String?
            var timezone: Int?
            var listRange: Range<Int>?
            var listEmpty = true
            skipWS(ptr, count, &i)
            guard i < count else { return nil }
            if ptr[i] != 0x7D {
                while true {
                    skipWS(ptr, count, &i)
                    guard i < count else { return nil }
                    let kStart = i
                    guard skipPlainString(ptr, count, &i) else { return nil }
                    let keyStart = kStart &+ 1
                    let keyEnd = i &- 1
                    skipWS(ptr, count, &i)
                    guard i < count, ptr[i] == 0x3A else { return nil }
                    i &+= 1
                    skipWS(ptr, count, &i)
                    if equalsLiteral(ptr, keyStart, keyEnd, "uid") {
                        guard uid == nil, let parsed = parseStringOrIntText(ptr, count, &i) else { return nil }
                        uid = parsed
                    } else if equalsLiteral(ptr, keyStart, keyEnd, "timezone") {
                        guard timezone == nil, let parsed = parseQuotedOrPlainInt(ptr, count, &i) else { return nil }
                        timezone = parsed
                    } else if equalsLiteral(ptr, keyStart, keyEnd, "list") {
                        let start = i
                        guard listRange == nil, i < count, ptr[i] == 0x5B else { return nil }
                        var probe = i &+ 1
                        skipWS(ptr, count, &probe)
                        listEmpty = probe < count && ptr[probe] == 0x5D
                        guard skipJSONValue(ptr, count, &i) else { return nil }
                        listRange = start..<i
                    } else {
                        guard skipJSONValue(ptr, count, &i) else { return nil }
                    }
                    skipWS(ptr, count, &i)
                    guard i < count else { return nil }
                    if ptr[i] == 0x2C { i &+= 1; continue }
                    if ptr[i] == 0x7D { i &+= 1; break }
                    return nil
                }
            } else {
                i &+= 1
            }
            guard let uid, let listRange else { return nil }
            accounts.append(RawAccount(uid: uid, timezone: timezone, listRange: listRange, listEmpty: listEmpty))
            skipWS(ptr, count, &i)
            guard i < count else { return nil }
            if ptr[i] == 0x2C { i &+= 1; continue }
            if ptr[i] == 0x5D { i &+= 1; return accounts }
            return nil
        }
    }

    @inline(__always)
    private static func skipWS(_ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int) {
        while i < count {
            let b = ptr[i]
            if b == 0x20 || b == 0x0A || b == 0x0D || b == 0x09 { i &+= 1 } else { return }
        }
    }

    @inline(__always)
    private static func skipPlainString(_ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int) -> Bool {
        guard i < count, ptr[i] == 0x22 else { return false }
        i &+= 1
        while i < count {
            let b = ptr[i]
            if b == 0x22 { i &+= 1; return true }
            if b == 0x5C || b < 0x20 { return false }
            i &+= 1
        }
        return false
    }

    @inline(__always)
    private static func parseQuoted19DigitID(_ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int) -> UInt64? {
        guard i &+ 20 < count, ptr[i] == 0x22, ptr[i &+ 20] == 0x22 else { return nil }
        let start = i &+ 1
        let first = ptr[start] &- 0x30
        guard first >= 1 && first <= 9 else { return nil }
        var value = UInt64(first)
        var k = 1
        while k < 19 {
            let d = ptr[start &+ k] &- 0x30
            guard d <= 9 else { return nil }
            let (mul, o1) = value.multipliedReportingOverflow(by: 10)
            let (add, o2) = mul.addingReportingOverflow(UInt64(d))
            guard !o1, !o2 else { return nil }
            value = add
            k &+= 1
        }
        i &+= 21
        return value
    }

    @inline(__always)
    private static func parseQuotedOrPlainInt(_ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int) -> Int? {
        guard i < count else { return nil }
        let quoted = ptr[i] == 0x22
        if quoted { i &+= 1 }
        guard i < count else { return nil }
        var negative = false
        if ptr[i] == 0x2D {
            negative = true
            i &+= 1
        }
        let start = i
        var value: UInt64 = 0
        while i < count {
            let d = ptr[i] &- 0x30
            if d > 9 { break }
            let (mul, o1) = value.multipliedReportingOverflow(by: 10)
            let (add, o2) = mul.addingReportingOverflow(UInt64(d))
            guard !o1, !o2 else { return nil }
            value = add
            i &+= 1
        }
        guard i > start else { return nil }
        // Rank and rerun codes are exact text. Let the decoder handle padded strings per field.
        if i &- start > 1, ptr[start] == 0x30 { return nil }
        if quoted {
            guard i < count, ptr[i] == 0x22 else { return nil }
            i &+= 1
        } else {
            if i < count, (ptr[i] == 0x2E || ptr[i] == 0x65 || ptr[i] == 0x45) { return nil }
        }
        if negative {
            guard value <= UInt64(Int.max) + 1 else { return nil }
            return value == UInt64(Int.max) + 1 ? Int.min : -Int(value)
        }
        guard value <= UInt64(Int.max) else { return nil }
        return Int(value)
    }

    @inline(__always)
    private static func parseRankType(_ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int) -> Rarity? {
        guard let v = parseQuotedOrPlainInt(ptr, count, &i) else { return nil }
        switch v {
        case 4: return .s
        case 3: return .a
        case 2: return .b
        default: return nil
        }
    }

    @inline(__always)
    private static func parseCountOneOrEmpty(_ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int) -> Bool {
        guard i < count else { return false }
        if ptr[i] == 0x22 {
            if i &+ 1 < count && ptr[i &+ 1] == 0x22 { i &+= 2; return true }
            if i &+ 2 < count && ptr[i &+ 1] == 0x31 && ptr[i &+ 2] == 0x22 { i &+= 3; return true }
            return false
        }
        if ptr[i] == 0x31 {
            let next = i &+ 1
            if next == count || ptr[next] == 0x2C || ptr[next] == 0x7D || ptr[next] == 0x20 || ptr[next] == 0x0A || ptr[next] == 0x0D || ptr[next] == 0x09 {
                i = next
                return true
            }
        }
        return false
    }

    @inline(__always)
    private static func parseStringOrIntText(_ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int) -> String? {
        guard i < count else { return nil }
        if ptr[i] == 0x22 {
            let sStart = i
            guard skipPlainString(ptr, count, &i) else { return nil }
            return decodeASCIIOrUTF8(ptr, sStart &+ 1, i &- 1)
        }
        let start = i
        if ptr[i] == 0x2D { i &+= 1 }
        while i < count, ptr[i] &- 0x30 <= 9 { i &+= 1 }
        guard i > start else { return nil }
        return decodeASCIIOrUTF8(ptr, start, i)
    }

    @inline(__always)
    private static func decodeASCIIOrUTF8(_ ptr: UnsafePointer<UInt8>, _ start: Int, _ end: Int) -> String? {
        let len = end &- start
        if len == 0 { return "" }
        var isASCII = true
        var k = start
        while k < end {
            if ptr[k] >= 0x80 { isASCII = false; break }
            k &+= 1
        }
        if isASCII {
            return String(decoding: UnsafeBufferPointer(start: ptr + start, count: len), as: UTF8.self)
        }
        return String(bytes: UnsafeBufferPointer(start: ptr + start, count: len), encoding: .utf8)
    }

    @inline(__always)
    private static func equalsLiteral(_ ptr: UnsafePointer<UInt8>, _ start: Int, _ end: Int, _ literal: StaticString) -> Bool {
        let len = end &- start
        guard len == literal.utf8CodeUnitCount else { return false }
        return memcmp(ptr + start, literal.utf8Start, len) == 0
    }

    private static func skipJSONValue(_ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int) -> Bool {
        skipWS(ptr, count, &i)
        guard i < count else { return false }
        switch ptr[i] {
        case 0x22:
            i &+= 1
            while i < count {
                let c = ptr[i]
                if c == 0x22 { i &+= 1; return true }
                if c == 0x5C { i &+= 2; continue }
                i &+= 1
            }
            return false
        case 0x7B, 0x5B:
            var depth = 0
            while i < count {
                let c = ptr[i]
                if c == 0x22 {
                    i &+= 1
                    while i < count {
                        let sc = ptr[i]
                        if sc == 0x22 { i &+= 1; break }
                        if sc == 0x5C { i &+= 2; continue }
                        i &+= 1
                    }
                    continue
                }
                if c == 0x7B || c == 0x5B { depth &+= 1 }
                else if c == 0x7D || c == 0x5D {
                    depth &-= 1
                    if depth == 0 { i &+= 1; return true }
                }
                i &+= 1
            }
            return false
        default:
            let start = i
            while i < count {
                let c = ptr[i]
                if c == 0x2C || c == 0x7D || c == 0x5D || c == 0x20 || c == 0x0A || c == 0x0D || c == 0x09 { break }
                i &+= 1
            }
            return i > start
        }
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
