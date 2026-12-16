#if DEBUG
import Foundation
import StationCore

extension PublicFixtureScene {
    var pullsLink: PublicLink {
        switch self {
        case .pullsUnlinked: PublicLink(root: .pulls, detent: .expanded)
        case .pullsImport: importing("valid")
        case .pullsImportFetching: importing("hold")
        case .pullsImportExpired: importing("expired")
        case .pullsImportBadLink: importing("bad")
        case .pullsImportEmpty: importing("empty")
        default: PublicLink(root: .pulls)
        }
    }

    private func importing(_ link: String) -> PublicLink {
        PublicLink(root: .pulls, sheet: .pulls(.importHistory), extras: ["paste": link])
    }

    func pullsSetup(_ setup: inout PublicFixture.Setup) {
        var pulls = PublicFixture.PullsSetup()
        let since = SignalSearchImporter.keptSince(now, on: PublicFixture.region)
        pulls.served = PublicFixture.pullHistory.filter { $0.time >= since }.sorted { $0.id > $1.id }
        pulls.uid = PublicFixture.role.uid.rawValue
        switch self {
        case .pullsColdStart:
            pulls.kept = .none
            pulls.planner = .empty
        case .pullsSoftPity:
            pulls.exclusive = GachaPity(pulls: 86, guaranteed: true)
        case .pullsHardPity:
            pulls.exclusive = GachaPity(pulls: 89, guaranteed: true)
        case .pullsShortfall:
            pulls.wallet = PullWallet(polychromes: 3840, encryptedMasterTapes: 6, masterTapes: 14, boopons: 28)!
        case .pullsShortfallClosed:
            pulls.wallet = PullWallet(polychromes: 3840, encryptedMasterTapes: 6, masterTapes: 14, boopons: 28)!
            pulls.income = .passAndCityFund
        case .pullsUnlinked:
            setup.linked = false
        case .pullsImport:
            pulls.kept = .allButNewest(64)
        case .pullsImportFetching:
            pulls.kept = .beforeHoYo
        case .pullsImportEmpty:
            pulls.kept = .none
            pulls.planner = .byHand
        default:
            break
        }
        setup.pulls = pulls
    }
}

extension PublicFixture {
    nonisolated struct PullsSetup: Sendable {
        nonisolated enum Kept: Sendable {
            case all
            case allButNewest(Int)
            case beforeHoYo
            case none
        }

        nonisolated enum Planner: Sendable {
            case imported
            case byHand
            case empty
        }

        var kept = Kept.all
        var planner = Planner.imported
        var wallet = PullWallet(polychromes: 12_480, encryptedMasterTapes: 6, masterTapes: 14, boopons: 28)!
        var exclusive: GachaPity?
        var income = PatchIncomeCalculator.Plan.f2p
        var served: [PullRecord] = []
        var uid = ""
    }

    static func pullsLink(named name: String) -> String? {
        let key: String
        switch name {
        case "bad": return "https://www.hoyolab.com/article/31884207"
        case "valid", "expired", "empty", "hold": key = "fixture-\(name)"
        default: return nil
        }
        let authkey = Data(key.utf8).base64EncodedString()
            .addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        return "https://public-operation-nap-sg.hoyoverse.com/common/gacha_record/api/getGachaLog?authkey_ver=1"
            + "&sign_type=2&auth_appid=webview_gacha&init_log_gacha_type=2001&init_log_gacha_base_type=2"
            + "&lang=en&device_type=mobile&region=\(region.rawValue)&authkey=\(authkey)&game_biz=nap_global"
            + "&gacha_type=2&real_gacha_type=2&page=1&size=5&end_id=0"
    }

    static func seed(_ pulls: PullsSetup, on archive: inout PublicArchive, now: Date) {
        let all = pullHistory
        let since = SignalSearchImporter.keptSince(now, on: region)
        let kept: [PullRecord]
        switch pulls.kept {
        case .all: kept = all
        case .allButNewest(let count):
            let newest = Set(all.filter { $0.channel == .exclusive }.sorted { $0.id > $1.id }.prefix(count).map(\.id))
            kept = all.filter { !newest.contains($0.id) }
        case .beforeHoYo: kept = all.filter { $0.time < since }
        case .none: kept = []
        }
        archive.pulls = PullHistoryStore()
        _ = archive.pulls.merge(kept, for: role.uid)
        let pool = PublicCatalog.bundled.standardPool.itemIDs
        let history = archive.pulls.history(of: role.uid)
        let read = wall(2026, 12, 2, 18, 40)
        if !kept.isEmpty { archive.pulls.recordSync(for: role.uid, at: read) }
        var planner = PullPlanner()
        switch pulls.planner {
        case .imported:
            planner.adoptImported(history, standardPool: pool, at: kept.map(\.time).max().map { max($0, read) } ?? read)
        case .byHand:
            planner.setPity(.fresh, on: .exclusive, at: wall(2026, 12, 3, 21, 5))
        case .empty:
            break
        }
        if let exclusive = pulls.exclusive {
            var pity = planner.pity
            pity[.exclusive] = PullPlanner.ChannelPity(pity: exclusive, source: .signalSearch, setAt: read)
            planner = PullPlanner(wallet: nil, pity: pity, queue: [], income: .f2p, horizon: nil)
        }
        if case .empty = pulls.planner {} else {
            planner.setWallet(pulls.wallet, at: wall(2026, 12, 3, 21, 5))
            planner.income = pulls.income
            planner.horizon = GameDay(year: 2026, month: 12, day: 31)
            for (agent, copy) in [(1161, PullTarget.Copy.mindscape(0)), (1161, .wEngine(refinement: 1)),
                                  (1601, .mindscape(0))] {
                if let target = PullTarget(agent: AgentID(agent), copy: copy) { planner.add(target) }
            }
        }
        archive.plans.update(for: role.uid) { $0 = planner }
    }

    private static func wall(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int) -> Date {
        EventTime.WallClock(year: year, month: month, day: day, hour: hour, minute: minute, second: 0)!
            .instant(atUTCOffset: region.utcOffsetSeconds)
    }

    private struct Run {
        let channel: SignalChannel
        let day: (Int, Int, Int)
        let count: Int
        let s: (id: Int, name: String)?
    }

    private static let runs: [Run] = [
        Run(channel: .stable, day: (2025, 6, 12), count: 72, s: (1021, "Nekomata")),
        Run(channel: .stable, day: (2025, 9, 8), count: 68, s: (1101, "Koleda")),
        Run(channel: .exclusive, day: (2025, 11, 30), count: 72, s: (1431, "Ye Shunguang")),
        Run(channel: .stable, day: (2025, 12, 20), count: 80, s: (1041, "Soldier 11")),
        Run(channel: .exclusive, day: (2026, 2, 9), count: 45, s: (1261, "\u{4a}ane")),
        Run(channel: .stable, day: (2026, 3, 15), count: 66, s: (1181, "Grace")),
        Run(channel: .exclusive, day: (2026, 5, 21), count: 71, s: (1091, "Miyabi")),
        Run(channel: .stable, day: (2026, 5, 30), count: 40, s: nil),
        Run(channel: .stable, day: (2026, 6, 10), count: 25, s: (1211, "Rina")),
        Run(channel: .wEngine, day: (2026, 6, 20), count: 56, s: (14109, "Hailstorm Shrine")),
        Run(channel: .exclusive, day: (2026, 7, 2), count: 74, s: (1211, "Rina")),
        Run(channel: .bangboo, day: (2026, 7, 15), count: 80, s: (54004, "Butler")),
        Run(channel: .exclusive, day: (2026, 8, 9), count: 76, s: (1371, "Yixuan")),
        Run(channel: .wEngine, day: (2026, 9, 1), count: 66, s: (14102, "Steel Cushion")),
        Run(channel: .stable, day: (2026, 9, 20), count: 41, s: nil),
        Run(channel: .exclusive, day: (2026, 10, 22), count: 67, s: (1201, "Harumasa")),
        Run(channel: .exclusive, day: (2026, 11, 14), count: 81, s: (1141, "Lycaon")),
        Run(channel: .wEngine, day: (2026, 11, 14), count: 78, s: (14138, "Severed Innocence")),
        Run(channel: .bangboo, day: (2026, 11, 20), count: 52, s: nil),
        Run(channel: .exclusive, day: (2026, 12, 2), count: 62, s: nil),
        Run(channel: .wEngine, day: (2026, 12, 2), count: 12, s: nil),
    ]

    /// Every pull, ids rising with time as HoYo's do.
    static let pullHistory: [PullRecord] = {
        var stamped: [(time: Date, channel: SignalChannel, item: Int, name: String, rarity: Rarity)] = []
        for run in runs {
            let start = wall(run.day.0, run.day.1, run.day.2, 12, 0)
            for index in 0..<run.count {
                let time = start.addingTimeInterval(Double(index) * 60)
                if index == run.count - 1, let s = run.s {
                    stamped.append((time, run.channel, s.id, s.name, .s))
                } else if index % 10 == 9 {
                    let a = run.channel == .bangboo ? (53_001, "A-rank Bangboo")
                        : run.channel == .wEngine ? (13_001, "A-rank W-Engine") : (1011, "Anby")
                    stamped.append((time, run.channel, a.0, a.1, .a))
                } else {
                    stamped.append((time, run.channel, 12_001, "B-rank W-Engine", .b))
                }
            }
        }
        return stamped.sorted { $0.time < $1.time }.enumerated().compactMap { index, pull in
            guard let kind = PullItemKind(itemID: pull.item) else { return nil }
            return PullRecord(id: PullID(rawValue: 1_733_000_000_000_000 + UInt64(index) * 7),
                              channel: pull.channel, itemID: pull.item, name: pull.name, kind: kind,
                              rarity: pull.rarity, time: pull.time)
        }
    }()
}

extension PublicFixture.PullsSetup {
    /// HoYo's getGachaLog as the fixture plays it: pages of twenty below `end_id`, by link.
    nonisolated func reply(to url: URL) -> FixtureReply? {
        let query = Dictionary(
            (URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []).map { ($0.name, $0.value ?? "") },
            uniquingKeysWith: { first, _ in first })
        guard let key = query["authkey"].flatMap({ Data(base64Encoded: $0) }).flatMap({ String(data: $0, encoding: .utf8) })
        else { return .data(Data(#"{"retcode":-100,"message":"authkey error","data":null}"#.utf8)) }
        if key == "fixture-expired" {
            return .data(Data(#"{"retcode":-101,"message":"authkey timeout","data":null}"#.utf8))
        }
        let channel = SignalChannel.allCases.first { String($0.rawValue / 1000) == query["real_gacha_type"] }
        let page = Int(query["page"] ?? "") ?? 1
        if key == "fixture-hold", channel == .exclusive, page >= 14 { return .hold }
        let size = Int(query["size"] ?? "") ?? 20
        let end = query["end_id"].flatMap(UInt64.init).flatMap { $0 == 0 ? nil : $0 }
        let rows = key == "fixture-empty" ? [] : served
            .filter { record in record.channel == channel && (end.map { record.id.rawValue < $0 } ?? true) }
            .prefix(size)
        return .data(PublicFixture.gachaLog(Array(rows), uid: uid, page: page, size: size))
    }
}

extension PublicFixture {
    /// America server rows, in its wall-clock time.
    nonisolated static func gachaLog(_ rows: [PullRecord], uid: String, page: Int, size: Int) -> Data {
        let zone = ServerRegion.america
        let locale = Locale(identifier: "en_US_POSIX")
        let list: [[String: String]] = rows.map { record in
            let rank = switch record.rarity {
            case .s: "4"
            case .a: "3"
            case .b: "2"
            case .unknown: record.rarity.rawValue
            }
            let time = CachedFormatters.shared.date(record.time, format: "yyyy-MM-dd HH:mm:ss", locale: locale,
                                                    timeZone: zone.timeZone)
            return ["uid": uid, "gacha_id": "fixture", "gacha_type": String(record.channel.rawValue),
                    "item_id": String(record.itemID), "count": "1", "time": time,
                    "name": record.name, "lang": "en-us", "item_type": record.kind == .agent ? "Agents" : "W-Engines",
                    "rank_type": rank, "id": record.id.description]
        }
        let wire: [String: Any] = [
            "retcode": 0, "message": "OK",
            "data": ["page": String(page), "size": String(size), "list": list, "region": zone.rawValue,
                     "region_time_zone": zone.utcOffsetSeconds / 3600] as [String: Any],
        ]
        return (try? JSONSerialization.data(withJSONObject: wire)) ?? Data()
    }
}
#endif
