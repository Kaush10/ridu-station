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

    public static let maximumBytes = 16 * 1024 * 1024
    static let maximumPullsPerAccount = 50_000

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
        guard file.version?.wholeMatch(of: /v4\.[0-9]+/) != nil else { throw ImportError.unsupportedVersion }
        let accounts = file.accounts.filter { !$0.pulls.isEmpty }
        guard !accounts.isEmpty else { throw ImportError.noPulls }
        let (uid, region) = try account(in: accounts, selected: selected)
        let (records, skipped) = try records(of: accounts.filter { $0.uid == uid.rawValue }, region: region, now: now)
        guard !records.isEmpty else { throw ImportError.unsupportedChannel }
        for saved in archive.records {
            if let record = records[saved.id], !record.isSamePull(as: saved) { throw ImportError.conflictsWithSavedPulls }
        }

        let newRecords = records.values.filter { !archive.contains($0.id) }.sorted { $0.id < $1.id }
        let added = SignalChannel.allCases.reduce(into: [SignalChannel: Int]()) { added, channel in
            added[channel] = newRecords.count { $0.channel == channel }
        }
        var progress = SignalSearchImporter.Progress()
        progress.count(Array(records.values))
        return SignalSearchImporter.Summary(uid: uid, importedAt: now, history: archive.merging(newRecords),
                                            added: added, newRecords: newRecords, progress: progress,
                                            pityEvidence: [:], skippedReruns: skipped)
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
                                now: Date) throws(ImportError) -> ([PullID: PullRecord], Int) {
        var skipped = 0
        var records: [PullID: PullRecord] = [:]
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
        // Pity counts pulls in ID order, so IDs that run against the clock aren't HoYo's.
        for pulls in Dictionary(grouping: records.values, by: \.channel).values {
            let times = pulls.sorted { $0.id < $1.id }.map(\.time)
            guard zip(times, times.dropFirst()).allSatisfy({ $0 <= $1 }) else { throw .contradictoryPulls }
        }
        return (records, skipped)
    }
}

private extension PullRecord {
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
        id = try? c.decode(String.self, forKey: .id)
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
        guard let channel = SignalChannel.allCases.first(where: {
            gachaType == $0.baseGachaType || gachaType == $0.rawValue
        }) else { throw .unsupportedChannel }
        guard let id, id.wholeMatch(of: /[1-9][0-9]{18}/) != nil, let pullID = PullID(id),
              let item = itemID.flatMap({ Int($0) }), let kind = PullItemKind(itemID: item),
              let rarity = rankType.flatMap({ Rarity(signalRankType: $0) }),
              let name = name?.trimmingCharacters(in: .whitespacesAndNewlines), (1...100).contains(name.count),
              let wall = time.flatMap({ EventTime.WallClock($0) }), wall >= Self.earliest,
              // Some apps write an empty count for a single pull.
              count == nil || count == "" || count == "1"
        else { throw .damagedPulls }
        let instant = wall.instant(atUTCOffset: utcOffset)
        guard instant <= now.addingTimeInterval(Self.clockTolerance) else { throw .damagedPulls }
        return PullRecord(id: pullID, channel: channel, itemID: item, name: name, kind: kind, rarity: rarity,
                          time: instant)
    }
}

private extension KeyedDecodingContainer {
    /// Exporters disagree on which fields are numbers and which are text.
    func text(_ key: Key) -> String? {
        if let text = try? decodeIfPresent(String.self, forKey: key) { return text }
        return (try? decodeIfPresent(Int.self, forKey: key)).map(String.init)
    }
}
