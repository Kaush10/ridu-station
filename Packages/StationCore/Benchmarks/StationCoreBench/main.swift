import Foundation
import StationCore

// Standalone release-mode benchmark harness for StationCore hot paths.
// Build & run: `swift run -c release --package-path Packages/StationCore StationCoreBench`
// Options: `--runs <n>` `--warmup <n>` `--filter <substring>` `--json`

struct BenchResult: Codable {
    let name: String
    let medianMs: Double
    let p95Ms: Double
    let minMs: Double
    let maxMs: Double
    let samplesMs: [Double]
    let checksum: Int
    let work: String
}

struct CLIOptions {
    var runs = 7
    var warmup = 2
    var filter: String?
    var json = false

    static func parse() -> CLIOptions {
        var opts = CLIOptions()
        let args = Array(CommandLine.arguments.dropFirst())
        var i = 0
        while i < args.count {
            switch args[i] {
            case "--runs" where i + 1 < args.count:
                opts.runs = max(1, Int(args[i + 1]) ?? opts.runs)
                i += 2
            case "--warmup" where i + 1 < args.count:
                opts.warmup = max(0, Int(args[i + 1]) ?? opts.warmup)
                i += 2
            case "--filter" where i + 1 < args.count:
                opts.filter = args[i + 1]
                i += 2
            case "--json":
                opts.json = true
                i += 1
            default:
                i += 1
            }
        }
        return opts
    }
}

private func measure(_ name: String, work: String, opts: CLIOptions, _ body: () throws -> Int) rethrows -> BenchResult {
    for _ in 0..<opts.warmup {
        _ = try body()
    }
    let clock = ContinuousClock()
    var samples: [Double] = []
    samples.reserveCapacity(opts.runs)
    var lastCheck = 0
    for _ in 0..<opts.runs {
        let start = clock.now
        let check = try body()
        let elapsed = start.duration(to: clock.now)
        let ms = Double(elapsed.components.seconds) * 1_000 + Double(elapsed.components.attoseconds) / 1e15
        samples.append(ms)
        lastCheck = check
    }
    let sorted = samples.sorted()
    let median = sorted[sorted.count / 2]
    let p95 = sorted[min(sorted.count - 1, Int(Double(sorted.count - 1) * 0.95))]
    return BenchResult(
        name: name,
        medianMs: median,
        p95Ms: p95,
        minMs: sorted.first ?? 0,
        maxMs: sorted.last ?? 0,
        samplesMs: samples,
        checksum: lastCheck,
        work: work
    )
}

private func measureAsync(_ name: String, work: String, opts: CLIOptions, _ body: () async throws -> Int) async rethrows -> BenchResult {
    for _ in 0..<opts.warmup {
        _ = try await body()
    }
    let clock = ContinuousClock()
    var samples: [Double] = []
    samples.reserveCapacity(opts.runs)
    var lastCheck = 0
    for _ in 0..<opts.runs {
        let start = clock.now
        let check = try await body()
        let elapsed = start.duration(to: clock.now)
        let ms = Double(elapsed.components.seconds) * 1_000 + Double(elapsed.components.attoseconds) / 1e15
        samples.append(ms)
        lastCheck = check
    }
    let sorted = samples.sorted()
    let median = sorted[sorted.count / 2]
    let p95 = sorted[min(sorted.count - 1, Int(Double(sorted.count - 1) * 0.95))]
    return BenchResult(
        name: name,
        medianMs: median,
        p95Ms: p95,
        minMs: sorted.first ?? 0,
        maxMs: sorted.last ?? 0,
        samplesMs: samples,
        checksum: lastCheck,
        work: work
    )
}

final class StubURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var handler: (@Sendable (URLRequest) -> (Int, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.handler, let url = request.url else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        let (status, body) = handler(request)
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1",
                                       headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

private enum BenchFixtures {
    static let deepRosterIDs: [AgentID] = [
        1011, 1021, 1031, 1041, 1051, 1061, 1071, 1091, 1101, 1111, 1131, 1141, 1151, 1161, 1171, 1181,
        1191, 1201, 1211, 1221, 1241, 1251, 1261, 1271, 1291, 1301, 1311, 1321, 1331, 1351, 1361, 1371,
        1381, 1391, 1401, 1411, 1451, 1481,
    ].map(AgentID.init(_:))
    static let deepRosterSet = Set(deepRosterIDs)
    static let midRosterIDs: [AgentID] = Array(deepRosterIDs.prefix(24))
    static let midRosterSet = Set(midRosterIDs)
    static let uid = GameUID(rawValue: "1000000042")!
    static let otherUID = GameUID(rawValue: "1000000099")!
    static let now = Date(timeIntervalSince1970: 1_767_225_600) // 2026-01-01T00:00:00Z

    static func makePulls(count: Int, startID: UInt64 = 1_700_000_000_000_000_001, baseDate: Date = Date(timeIntervalSince1970: 1_735_689_600)) -> [PullRecord] {
        let channels: [SignalChannel] = [.exclusive, .wEngine, .stable, .bangboo]
        var records: [PullRecord] = []
        records.reserveCapacity(count)
        for i in 0..<count {
            let channel = channels[i % 4]
            let n = i + 1
            let isS = (n % 240) == 0
            let isA = !isS && (n % 10) == 0
            let rarity: Rarity = isS ? .s : (isA ? .a : .b)
            let itemID: Int
            let kind: PullItemKind
            switch channel {
            case .wEngine:
                kind = .wEngine
                itemID = isS ? 14109 : (isA ? 13101 : 12001)
            case .bangboo:
                kind = .bangboo
                itemID = isS ? 54001 : 53001
            case .exclusive, .stable:
                kind = .agent
                itemID = isS ? (n % 480 == 0 ? 1021 : 1091) : (isA ? 1011 : 12001)
            }
            records.append(PullRecord(
                id: PullID(rawValue: startID + UInt64(i)),
                channel: channel,
                itemID: itemID,
                name: isS ? "Miyabi" : (isA ? "Anby" : "Lunar - Pleniluna"),
                kind: kind,
                rarity: rarity,
                time: baseDate.addingTimeInterval(Double(i) * 60)
            ))
        }
        return records
    }

    static func makeBuilds(catalog: PublicCatalog, levelOffset: Int = 0) -> ([AgentBuild], [HoYoLABAgentSummary]) {
        let discSetIDs = catalog.discSets.map(\.id)
        let engineIDs = catalog.wEngines.map(\.id)
        var builds: [AgentBuild] = []
        var summaries: [HoYoLABAgentSummary] = []
        for (idx, agentID) in deepRosterIDs.enumerated() {
            let known = catalog.agent(agentID)
            let setA = discSetIDs[idx % discSetIDs.count]
            let setB = discSetIDs[(idx + 1) % discSetIDs.count]
            let discs: [DriveDisc] = DiscSlot.allCases.enumerated().compactMap { sIdx, slot in
                let mainStat: StatKind = switch slot {
                case .one: .flatHP
                case .two: .flatATK
                case .three: .flatDEF
                case .four: .critRate
                case .five: .iceDMG
                case .six: .atkPercent
                }
                let extraRoll = (sIdx == 3 && levelOffset > 0) ? 1 : 0
                let sub0Rolls = 2 + extraRoll
                let sub0: DiscSubstat = mainStat == .critRate
                    ? DiscSubstat(StatAmount(.flatATK, Double(sub0Rolls) * 19.0), rolls: .exact(sub0Rolls))
                    : DiscSubstat(StatAmount(.critRate, Double(sub0Rolls) * 2.4), rolls: .exact(sub0Rolls))
                let sub2: DiscSubstat = mainStat == .atkPercent
                    ? DiscSubstat(StatAmount(.flatHP, 224.0), rolls: .exact(2))
                    : DiscSubstat(StatAmount(.atkPercent, 6.0), rolls: .exact(2))
                let subs: [DiscSubstat] = [
                    sub0,
                    DiscSubstat(StatAmount(.critDMG, 14.4), rolls: .exact(3)),
                    sub2,
                    DiscSubstat(StatAmount(.anomalyProficiency, 9.0), rolls: .exact(1)),
                ]
                return DriveDisc(
                    slot: slot,
                    setID: sIdx < 4 ? setA : setB,
                    rarity: .s,
                    level: 15,
                    main: StatAmount(mainStat, 30),
                    subs: subs
                )
            }
            let engine = EquippedEngine(id: engineIDs[idx % engineIDs.count], rarity: .s, level: 60, modification: 5, refinement: 1)
            if let build = AgentBuild(
                agentID: agentID,
                source: .enka,
                level: 60,
                mindscape: idx % 3,
                engine: engine,
                discs: discs,
                skills: [.basic: 11, .special: 10, .dodge: 8, .chain: 11, .core: 7, .assist: 8],
                stats: [.hp: 11200, .atk: 3000, .def: 820, .critRate: 72.0 + Double(levelOffset), .critDMG: 145.0, .anomalyProficiency: 200.0]
            ) {
                builds.append(build)
            }
            summaries.append(HoYoLABAgentSummary(
                id: agentID,
                name: known?.name ?? "Agent \(agentID.rawValue)",
                level: 60,
                mindscape: idx % 3,
                rarity: known?.rarity ?? .s,
                attribute: known?.attribute ?? .ice,
                specialty: known?.specialty ?? .attack
            ))
        }
        return (builds, summaries)
    }

    static func makeLargeArchive(catalog: PublicCatalog, pullCount: Int) -> PublicArchive {
        var archive = PublicArchive()
        let role1 = GameRole(uid: uid, region: .america, nickname: "ProxyOne", level: 60)
        let role2 = GameRole(uid: otherUID, region: .europe, nickname: "ProxyTwo", level: 55)
        archive.profiles.upsert(role1, linkedAccount: HoYoLABAccountID(rawValue: "200000042"))
        archive.profiles.upsert(role2, linkedAccount: nil)
        try? archive.profiles.select(uid)
        let (builds, summaries) = makeBuilds(catalog: catalog)
        archive.roster.recordAgents(summaries, for: uid, readAt: now)
        archive.recordBuilds(builds, for: uid, readAt: now, catalog: catalog)
        archive.pulls.merge(makePulls(count: pullCount), for: uid)
        archive.pulls.merge(makePulls(count: 200, startID: 1_700_000_000_100_000_001), for: otherUID)
        return archive
    }

    static func makeUIGFData(count: Int) -> Data {
        var json = #"{"info":{"export_timestamp":1767225600,"export_app":"Bench","export_app_version":"1.0","version":"v4.0"},"nap":[{"uid":"1000000042","timezone":-5,"list":["#
        json.reserveCapacity(count * 165 + 256)
        let gachaTypes = ["2", "3", "1", "5"]
        let itemIDs = ["1091", "14109", "1011", "54001"]
        let names = ["Miyabi", "Hailstorm Shrine", "Anby", "Sharkboo"]
        let baseSec = 1_735_689_600
        for i in 0..<count {
            if i > 0 { json.append(",") }
            let ch = i & 3
            let isS = ((i + 1) % 240) == 0
            let isA = !isS && ((i + 1) % 10) == 0
            let rank = isS ? "4" : (isA ? "3" : "2")
            let dayOffset = i / 60
            let day = 1 + (dayOffset % 28)
            let month = 1 + ((dayOffset / 28) % 11)
            let minute = i % 60
            let id = 1_700_000_000_000_000_001 + UInt64(i)
            let monthStr = month < 10 ? "0\(month)" : "\(month)"
            let dayStr = day < 10 ? "0\(day)" : "\(day)"
            let minStr = minute < 10 ? "0\(minute)" : "\(minute)"
            _ = baseSec
            json.append(#"{"gacha_type":""#)
            json.append(gachaTypes[ch])
            json.append(#"","id":""#)
            json.append(String(id))
            json.append(#"","item_id":""#)
            json.append(itemIDs[ch])
            json.append(#"","name":""#)
            json.append(names[ch])
            json.append(#"","rank_type":""#)
            json.append(rank)
            json.append(#"","time":"2025-"#)
            json.append(monthStr)
            json.append("-")
            json.append(dayStr)
            json.append(" 12:")
            json.append(minStr)
            json.append(#":00","count":"1"}"#)
        }
        json.append("]}]}")
        return Data(json.utf8)
    }

    static func makeEnkaShowcaseData() -> Data {
        let sampleIDs = [1091, 1261, 1171, 1241, 1251, 1191]
        let weaponIDs = [14109, 14126, 14117, 14124, 14125, 14119]
        var avatarsJSON: [String] = []
        for (idx, agentID) in sampleIDs.enumerated() {
            let weaponID = weaponIDs[idx]
            var equips: [String] = []
            let discIDs = [31041, 31042, 31043, 31044, 31545, 31546]
            let mains = [(11103, 550), (12103, 79), (13103, 46), (20103, 600), (31703, 750), (12102, 750)]
            for slot in 1...6 {
                let dID = discIDs[slot - 1]
                let (mProp, mVal) = mains[slot - 1]
                equips.append("""
                {"Slot":\(slot),"Equipment":{"Id":\(dID),"Level":15,\
                "MainPropertyList":[{"PropertyId":\(mProp),"PropertyValue":\(mVal)}],\
                "RandomPropertyList":[\
                {"PropertyId":20103,"PropertyValue":240,"PropertyLevel":2},\
                {"PropertyId":21103,"PropertyValue":480,"PropertyLevel":3},\
                {"PropertyId":12102,"PropertyValue":300,"PropertyLevel":2},\
                {"PropertyId":31203,"PropertyValue":9,"PropertyLevel":2}]}}
                """)
            }
            avatarsJSON.append("""
            {"Id":\(agentID),"Level":60,"PromotionLevel":6,"TalentLevel":1,"CoreSkillEnhancement":6,\
            "SkillLevelList":[{"Index":0,"Level":12},{"Index":1,"Level":10},{"Index":2,"Level":8},\
            {"Index":3,"Level":12},{"Index":5,"Level":7},{"Index":6,"Level":8}],\
            "Weapon":{"Id":\(weaponID),"Level":60,"BreakLevel":5,"UpgradeLevel":1},\
            "EquippedList":[\(equips.joined(separator: ","))]}
            """)
        }
        let payload = """
        {"uid":"1000000042","ttl":60,"PlayerInfo":{"SocialDetail":{"ProfileDetail":{"Uid":1000000042,"Nickname":"Proxy","Level":60,"ProfileId":3200001,"CallingCardId":3130001,"AvatarId":2021},"Desc":"Bench"},"ShowcaseDetail":{"AvatarList":[\(avatarsJSON.joined(separator: ","))]}}}
        """
        return Data(payload.utf8)
    }

    static func makeHoYoLABBatchPayloads(agentIDs: [AgentID]) -> [Int: Data] {
        var byAgent: [Int: String] = [:]
        for id in agentIDs {
            var equips: [String] = []
            let mains = [(11103, "2,200"), (12103, "316"), (13103, "184"), (20103, "24.0%"), (31703, "30.0%"), (12102, "30.0%")]
            for slot in 1...6 {
                let (mProp, mVal) = mains[slot - 1]
                equips.append("""
                {"equipment_type":\(slot),"level":15,"rarity":"S","equip_suit":{"suit_id":\(slot <= 4 ? 32600 : 31000)},\
                "main_properties":[{"property_id":\(mProp),"base":"\(mVal)"}],\
                "properties":[\
                {"property_id":21103,"base":"9.6%","level":2},\
                {"property_id":31203,"base":"18","level":2},\
                {"property_id":12102,"base":"6.0%","level":2},\
                {"property_id":12103,"base":"38","level":2}]}
                """)
            }
            byAgent[id.rawValue] = """
            {"id":\(id.rawValue),"level":60,"rank":1,\
            "weapon":{"id":14126,"level":60,"star":2,"rarity":"S"},\
            "skills":[{"skill_type":0,"level":12},{"skill_type":1,"level":10},{"skill_type":2,"level":8},{"skill_type":3,"level":12},{"skill_type":5,"level":7},{"skill_type":6,"level":10}],\
            "properties":[{"property_id":1,"final":"10,324"},{"property_id":2,"final":"2,616"},{"property_id":3,"final":"780"},{"property_id":5,"final":"72.4%"},{"property_id":6,"final":"145.2%"},{"property_id":8,"final":"395"},{"property_id":11,"final":"1.20"},{"property_id":317,"final":"30.0%"}],\
            "equip":[\(equips.joined(separator: ","))]}
            """
        }
        var result: [Int: Data] = [:]
        for (id, body) in byAgent {
            result[id] = Data(body.utf8)
        }
        return result
    }

    static func makeWatchSnapshot() -> WatchStationSnapshot {
        let battery = WatchStationSnapshot.Battery(
            current: 165, max: 240,
            fullAt: now.addingTimeInterval(75 * 360),
            observedAt: now
        )
        let dailies = WatchStationSnapshot.Dailies(
            engagementCurrent: 300, engagementMax: 400,
            scratchCard: .scratched, videoStore: .running,
            checkInSignedToday: true, canClaimCheckIn: false,
            interKnotDaysLeft: 18, interKnotClaimedToday: true,
            resetsAt: now.addingTimeInterval(8 * 3600)
        )
        let weeklies = WatchStationSnapshot.Weeklies(
            riduWeekly: TodaySnapshot.Weekly(meter: TodaySnapshot.Meter(current: 900, max: 1300), resetsAt: now.addingTimeInterval(3 * 86_400)),
            lostVoidBounty: TodaySnapshot.Weekly(meter: TodaySnapshot.Meter(current: 8000, max: 8000), resetsAt: now.addingTimeInterval(3 * 86_400)),
            notoriousHuntClears: 2, weeklyResetsAt: now.addingTimeInterval(3 * 86_400)
        )
        let timers: [WatchStationSnapshot.Deadline] = [
            WatchStationSnapshot.Deadline(kind: .shiyuDefense(.reached(frontier: 5)), title: "Shiyu Defense", closesAt: now.addingTimeInterval(30 * 3600)),
            WatchStationSnapshot.Deadline(kind: .deadlyAssault(stars: 6, maxStars: 9), title: "Deadly Assault", closesAt: now.addingTimeInterval(72 * 3600)),
            WatchStationSnapshot.Deadline(kind: .doubleDrop, title: "Routine Cleanup", closesAt: now.addingTimeInterval(18 * 3600)),
            WatchStationSnapshot.Deadline(kind: .event, title: "Special Visitor", closesAt: now.addingTimeInterval(40 * 3600)),
        ]
        let snap = WatchStationSnapshot(
            syncedAt: now, proxyName: "ProxyOne", region: .america,
            battery: battery, dailies: dailies, weeklies: weeklies, timers: timers, uid: uid, revision: 7
        )
        return snap
    }

    static func makeMatureArchive(catalog: PublicCatalog) -> PublicArchive {
        var archive = makeLargeArchive(catalog: catalog, pullCount: 6_000)
        let base = now.addingTimeInterval(-365 * 86_400)
        var assaults: [AssaultCycle] = []
        var shiyus: [ShiyuCycle] = []
        for idx in 0..<24 {
            let opens = base.addingTimeInterval(Double(idx) * 14 * 86_400)
            let closes = opens.addingTimeInterval(14 * 86_400)
            assaults.append(AssaultCycle(
                id: 1_000 + idx, opens: opens, closes: closes, stars: 9, score: 62_000 + idx * 100,
                runs: [
                    .init(boss: "Dead End Butcher", stars: 3, score: 21_500, buffs: []),
                    .init(boss: "Notorious - Pompey", stars: 3, score: 20_400, buffs: []),
                    .init(boss: "Unknown Corruption Complex", stars: 3, score: 20_100 + idx * 100, buffs: []),
                ]
            ))
            shiyus.append(ShiyuCycle(
                id: 62_000 + idx, opens: opens, closes: closes,
                outcome: .cleared(rating: .s, frontier: 7, score: 24_000 + idx * 50)
            ))
        }
        archive.endgame.recordAssaultRead(assaults, for: uid, readAt: now)
        archive.endgame.recordShiyuRead(shiyus, for: uid, readAt: now)
        for dayOffset in 0..<365 {
            let instant = base.addingTimeInterval(Double(dayOffset) * 86_400 + 3600)
            let snap = TodaySnapshot(
                uid: uid,
                readAt: instant,
                battery: BatteryReading(current: 160, max: 240, fullAt: instant.addingTimeInterval(80 * 360), provenance: .live(readAt: instant)),
                engagement: TodaySnapshot.Meter(current: dayOffset % 5 == 0 ? 200 : 400, max: 400),
                scratchCard: .scratched,
                videoStore: .running,
                interKnotPass: .active(expiresAt: instant.addingTimeInterval(20 * 86_400)),
                riduWeekly: nil,
                lostVoidBounty: nil,
                memberCardClaimedToday: true
            )
            try? archive.recordToday(snap)
        }
        for i in 0..<50 {
            archive.claims.setClaimed(true, eventID: "evt-\(i)@2026-01-01", for: uid)
        }
        return archive
    }

    static func makeSyntheticTicketPNG() -> Data {
        let width = 680
        let height = 472
        let ticket = InterKnotTicketCatalog.tickets[0]
        let geometry = ticket.geometry
        var rgba = [UInt8](repeating: 0, count: width * height * 4)
        let bodyRow = Array(repeating: [80, 110, 150, 255] as [UInt8], count: 495).flatMap { $0 }
        for y in 100...395 {
            let start = (y * width + 75) * 4
            rgba.replaceSubrange(start..<(start + bodyRow.count), with: bodyRow)
        }
        func paint(_ value: [UInt8], x: Int, y: Int) {
            let start = (y * width + x) * 4
            rgba.replaceSubrange(start..<(start + 4), with: value)
        }
        let cropTop = 100 - Int(geometry.bodyRect.minY)
        paint([23, 23, 23, 64], x: 76, y: cropTop + 1)
        paint([24, 23, 23, 64], x: 76, y: cropTop + 2)
        paint([0, 0, 0, 65], x: 77, y: cropTop + 2)
        paint([160, 50, 50, 128], x: 72 + Int(geometry.imageSize.width) - 3, y: cropTop + 18)
        paint([160, 50, 50, 128], x: 74, y: 300)
        paint([160, 50, 50, 128], x: 200, y: cropTop + Int(geometry.imageSize.height) - 3)
        paint([0, 0, 0, 64], x: 600, y: 420)
        return encodeStoredPNG(width: width, height: height, rgba: rgba)
    }

    private static func encodeStoredPNG(width: Int, height: Int, rgba: [UInt8]) -> Data {
        var raw = [UInt8]()
        let rowBytes = width * 4
        raw.reserveCapacity(height * (1 + rowBytes))
        for y in 0..<height {
            raw.append(0)
            let start = y * rowBytes
            raw.append(contentsOf: rgba[start..<(start + rowBytes)])
        }

        var zlib = [UInt8]()
        zlib.reserveCapacity(raw.count + (raw.count / 65_535 + 1) * 5 + 6)
        zlib.append(0x78)
        zlib.append(0x01)
        var offset = 0
        while offset < raw.count {
            let len = min(65_535, raw.count - offset)
            let isLast: UInt8 = (offset + len == raw.count) ? 1 : 0
            zlib.append(isLast)
            let lo = UInt8(len & 0xFF)
            let hi = UInt8((len >> 8) & 0xFF)
            zlib.append(lo); zlib.append(hi)
            zlib.append(~lo); zlib.append(~hi)
            zlib.append(contentsOf: raw[offset..<(offset + len)])
            offset += len
        }
        var s1: UInt32 = 1
        var s2: UInt32 = 0
        for b in raw {
            s1 = (s1 + UInt32(b)) % 65_521
            s2 = (s2 + s1) % 65_521
        }
        let adler = (s2 << 16) | s1
        zlib.append(UInt8((adler >> 24) & 0xFF))
        zlib.append(UInt8((adler >> 16) & 0xFF))
        zlib.append(UInt8((adler >> 8) & 0xFF))
        zlib.append(UInt8(adler & 0xFF))

        func crc32(_ bytes: [UInt8]) -> UInt32 {
            var crc: UInt32 = 0xFFFF_FFFF
            for b in bytes {
                crc ^= UInt32(b)
                for _ in 0..<8 {
                    crc = (crc & 1) != 0 ? ((crc >> 1) ^ 0xEDB8_8320) : (crc >> 1)
                }
            }
            return ~crc
        }

        func appendBE32(_ out: inout [UInt8], _ value: UInt32) {
            out.append(UInt8((value >> 24) & 0xFF))
            out.append(UInt8((value >> 16) & 0xFF))
            out.append(UInt8((value >> 8) & 0xFF))
            out.append(UInt8(value & 0xFF))
        }

        func appendChunk(_ out: inout [UInt8], _ type: [UInt8], _ payload: [UInt8]) {
            appendBE32(&out, UInt32(payload.count))
            var body = type
            body.append(contentsOf: payload)
            out.append(contentsOf: body)
            appendBE32(&out, crc32(body))
        }

        var png: [UInt8] = [137, 80, 78, 71, 13, 10, 26, 10]
        var ihdr: [UInt8] = []
        appendBE32(&ihdr, UInt32(width))
        appendBE32(&ihdr, UInt32(height))
        ihdr.append(contentsOf: [8, 6, 0, 0, 0])
        appendChunk(&png, Array("IHDR".utf8), ihdr)
        appendChunk(&png, Array("IDAT".utf8), zlib)
        appendChunk(&png, Array("IEND".utf8), [])
        return Data(png)
    }
}

private struct FNV64 {
    private(set) var value: UInt64 = 0xcbf29ce484222325

    mutating func mix(_ byte: UInt8) {
        value ^= UInt64(byte)
        value &*= 0x100000001b3
    }

    mutating func mix(_ int: Int) {
        var x = UInt64(bitPattern: Int64(int))
        for _ in 0..<8 {
            mix(UInt8(truncatingIfNeeded: x))
            x >>= 8
        }
    }

    mutating func mix(_ string: String) {
        mix(string.utf8.count)
        for byte in string.utf8 { mix(byte) }
    }

    mutating func mix(_ result: EndgameTeamAllocator.Result) {
        mix(result.source.rawValue)
        mix(result.unknownRosterAgents.count)
        for id in result.unknownRosterAgents { mix(id.rawValue) }
        mix(result.options.count)
        for option in result.options {
            mix(option.rank)
            mix(option.score)
            mix(option.teams.count)
            for team in option.teams {
                mix(team.encounterID)
                mix(team.agents.count)
                for agent in team.agents { mix(agent.rawValue) }
                let bd = team.breakdown
                mix(bd.score)
                mix(bd.grade.rawValue)
                mix(bd.legality.rawValue)
                mix(bd.primaryCarry?.rawValue ?? -1)
                mix(bd.archetype?.rawValue ?? "")
                mix(bd.reasons.count)
                for reason in bd.reasons {
                    mix(reason.kind.rawValue)
                    mix(reason.points)
                    mix(reason.supplier?.rawValue ?? -1)
                    mix(reason.consumer?.rawValue ?? -1)
                    mix(reason.effects.count)
                    for eff in reason.effects { mix(eff.rawValue) }
                    mix(reason.text)
                }
            }
        }
    }

    mutating func mix(_ record: EndgameScanRecord) {
        mix(record.cycle.kind.rawValue)
        mix(record.cycle.id)
        mix(record.mode.rawValue)
        mix(record.rooms.count)
        for room in record.rooms {
            mix(room.id)
            mix(room.bossID)
            mix(room.bossName)
        }
        mix(record.options.count)
        for opt in record.options {
            mix(opt.rank)
            mix(opt.grade.rawValue)
            mix(opt.reasonSummary ?? "")
            mix(opt.teams.count)
            for t in opt.teams {
                mix(t.encounterID)
                for a in t.agents { mix(a.rawValue) }
            }
        }
    }

    mutating func mix(_ picks: [PullRecommendation]) {
        mix(picks.count)
        for pick in picks {
            mix(pick.agentID.rawValue)
            mix(pick.hasCombatProfile ? 1 : 0)
            mix(pick.gapsFilled.count)
            for gap in pick.gapsFilled {
                switch gap {
                case let .carryAttribute(attr):
                    mix(1); mix(attr.rawValue)
                case let .archetype(arch):
                    mix(2); mix(arch.rawValue)
                case let .role(role):
                    mix(3); mix(role.rawValue)
                }
            }
            mix(pick.openedMatchups.count)
            for name in pick.openedMatchups { mix(name) }
            mix(pick.improvedMatchups.count)
            for name in pick.improvedMatchups { mix(name) }
        }
    }

    var checksum: Int {
        let folded = Int(bitPattern: UInt(truncatingIfNeeded: value))
        return folded == 0 ? 1 : folded
    }
}

let opts = CLIOptions.parse()
let catalog = PublicCatalog.bundled
let tables = EnkaTables.bundled
let calculator = StatCalculator(tables: tables)
var results: [BenchResult] = []

func shouldRun(_ name: String) -> Bool {
    guard let filter = opts.filter else { return true }
    return name.localizedCaseInsensitiveContains(filter)
}

@MainActor func record(_ result: BenchResult) {
    precondition(result.checksum != 0, "Benchmark \(result.name) produced zero checksum")
    results.append(result)
    if !opts.json {
        let line = String(
            format: "BENCH %-30s median=%8.3f ms  p95=%8.3f ms  range=[%7.3f..%7.3f] ms  n=%d  chk=%lld  (%@)",
            (result.name as NSString).utf8String!, result.medianMs, result.p95Ms, result.minMs, result.maxMs,
            result.samplesMs.count, Int64(result.checksum), result.work
        )
        print(line)
    }
}

do {
    // 1. Backup export, decode, and merge (6k pulls + 38 builds + 2 profiles)
    if shouldRun("BackupExport_6kPulls") || shouldRun("BackupDecode_6kPulls") || shouldRun("BackupMerge_6kPulls") {
        let archive = BenchFixtures.makeLargeArchive(catalog: catalog, pullCount: 6_000)
        var exported = try PublicBackupCodec.export(archive, exportedAt: BenchFixtures.now, timeZone: .gmt)
        if shouldRun("BackupExport_6kPulls") {
            record(try measure("BackupExport_6kPulls", work: "\(exported.data.count) B, 6.2k pulls, 38 builds", opts: opts) {
                exported = try PublicBackupCodec.export(archive, exportedAt: BenchFixtures.now, timeZone: .gmt)
                return exported.data.count
            })
        }
        var decoded = try PublicBackupCodec.decode(exported.data)
        if shouldRun("BackupDecode_6kPulls") {
            record(try measure("BackupDecode_6kPulls", work: "\(exported.data.count) B", opts: opts) {
                decoded = try PublicBackupCodec.decode(exported.data)
                return decoded.archive.pulls.history(of: BenchFixtures.uid).records.count
                    &+ decoded.archive.roster[BenchFixtures.uid].builtAgents.count
            })
        }
        if shouldRun("BackupMerge_6kPulls") {
            let phone = BenchFixtures.makeLargeArchive(catalog: catalog, pullCount: 3_000)
            record(measure("BackupMerge_6kPulls", work: "merge 6k onto 3k pulls + 38 builds", opts: opts) {
                let merged = PublicBackupCodec.applying(decoded, to: phone, mode: .merge)
                return merged.pulls.history(of: BenchFixtures.uid).records.count
                    &+ merged.roster[BenchFixtures.uid].builtAgents.count
            })
        }
    }

    // 2. UIGF v4 import (5,000 pulls) & PullPlanner.adoptImported
    if shouldRun("UIGFImport_5kPulls") || shouldRun("PullPlannerAdopt_6kPulls") {
        let uigfData = BenchFixtures.makeUIGFData(count: 5_000)
        let empty = PullHistory()
        if shouldRun("UIGFImport_5kPulls") {
            record(try measure("UIGFImport_5kPulls", work: "\(uigfData.count) B, 5000 pulls", opts: opts) {
                let summary = try UIGFPullImport.read(uigfData, selected: BenchFixtures.uid, archive: empty, now: BenchFixtures.now)
                return summary.addedCount &+ summary.history.records.count
            })
        }
        if shouldRun("PullPlannerAdopt_6kPulls") {
            let history = PullHistory(records: BenchFixtures.makePulls(count: 6_000))
            let pool = catalog.standardPool.itemIDs
            record(measure("PullPlannerAdopt_6kPulls", work: "6k pulls x 20 reps", opts: opts) {
                var acc = 0
                for _ in 0..<20 {
                    var planner = PullPlanner()
                    planner.adoptImported(history, standardPool: pool, at: BenchFixtures.now)
                    acc &+= planner.pity(on: .exclusive).pulls &+ planner.pity(on: .wEngine).pulls
                        &+ planner.pity(on: .stable).pulls &+ planner.pity(on: .bangboo).pulls &+ 1
                }
                return acc
            })
        }
    }

    // 3. PullHistory 10k summary/log & PullLuck cold walk
    if shouldRun("PullHistory_10k_SummaryLog") {
        let history = PullHistory(records: BenchFixtures.makePulls(count: 10_000))
        let pool = catalog.standardPool.itemIDs
        let channels: [SignalChannel] = [.exclusive, .wEngine, .stable, .bangboo]
        record(measure("PullHistory_10k_SummaryLog", work: "10k pulls x 4 channels", opts: opts) {
            var acc = 0
            for ch in channels {
                let sum = history.summary(of: ch, standardPool: pool)
                let log = history.log(of: ch, standardPool: pool)
                acc &+= sum.totalPulls &+ sum.sRanks.count &+ log.count
            }
            return acc
        })
    }

    if shouldRun("PullLuck_Walk_1500") {
        // Construct histories whose scored segment has varying pull counts so each run misses the cache.
        let pool = catalog.standardPool.itemIDs
        var extra = 0
        record(measure("PullLuck_Walk_1500", work: "1500 pulls, 18 S-ranks, cold DP", opts: opts) {
            extra += 1
            let count = 1520 + extra
            var recs: [PullRecord] = []
            recs.reserveCapacity(count)
            for i in 1...count {
                let isS = i == 20 || (i > 20 && (i - 20) % 80 == 0 && (i - 20) / 80 <= 18)
                recs.append(PullRecord(
                    id: PullID(rawValue: UInt64(i)),
                    channel: .exclusive,
                    itemID: isS ? 1091 : 12001,
                    name: isS ? "Miyabi" : "B",
                    kind: .agent,
                    rarity: isS ? .s : .b,
                    time: BenchFixtures.now.addingTimeInterval(Double(i))
                ))
            }
            let luck = PullLuck(history: PullHistory(records: recs), channel: .exclusive, standardPool: pool)
            let p = luck.percentile ?? 0
            return Int((p * 1000).rounded()) &+ 1
        })
    }

    // 4. Enka Showcase decode, HoYoLAB 38-agent builds decode, PublicArchive.recordBuilds
    if shouldRun("EnkaShowcase_6Agents_x20") {
        let enkaData = BenchFixtures.makeEnkaShowcaseData()
        record(try measure("EnkaShowcase_6Agents_x20", work: "6 agents x 20 reps", opts: opts) {
            var acc = 0
            for _ in 0..<20 {
                let showcase = try EnkaShowcase(response: enkaData, uid: BenchFixtures.uid, calculator: calculator, fetchedAt: BenchFixtures.now)
                acc &+= showcase.builds.count &+ showcase.builds.reduce(0) { $0 &+ $1.discs.count &+ Int($1.stats[.atk] ?? 0) }
            }
            return acc
        })
    }

    if shouldRun("HoYoLABBuilds_38Agents") {
        let perAgent = BenchFixtures.makeHoYoLABBatchPayloads(agentIDs: BenchFixtures.deepRosterIDs)
        StubURLProtocol.handler = { @Sendable req in
            let ids = URLComponents(url: req.url!, resolvingAgainstBaseURL: false)?.queryItems?
                .filter { $0.name == "id_list[]" }
                .compactMap { $0.value.flatMap(Int.init) } ?? []
            var body = #"{"retcode":0,"message":"OK","data":{"avatar_list":["#
            for (idx, id) in ids.enumerated() {
                if idx > 0 { body.append(",") }
                if let fragment = perAgent[id] {
                    body.append(String(decoding: fragment, as: UTF8.self))
                }
            }
            body.append("]}}")
            return (200, Data(body.utf8))
        }
        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [StubURLProtocol.self]
        let session = URLSession(configuration: cfg)
        let jar = HoYoLABCookieJar(cookieHeader: "ltoken_v2=bench-ltoken-value; ltuid_v2=200000042; cookie_token_v2=bench-cookie-token; account_mid_v2=bench-mid")!
        let client = HoYoLABPublicClient(session: session, jar: jar, now: { BenchFixtures.now }, buildRequestPause: .zero)
        let role = GameRole(uid: BenchFixtures.uid, region: .america, nickname: "Proxy", level: 60)
        record(try await measureAsync("HoYoLABBuilds_38Agents", work: "38 agents, 228 discs, 4 batches", opts: opts) {
            let builds = try await client.agentBuilds(BenchFixtures.deepRosterIDs, for: role)
            return builds.count &+ builds.reduce(0) { $0 &+ $1.discs.count }
        })
    }

    if shouldRun("PublicArchiveRecordBuilds_38") {
        let (builds, summaries) = BenchFixtures.makeBuilds(catalog: catalog)
        var baseArchive = PublicArchive()
        let role = GameRole(uid: BenchFixtures.uid, region: .america, nickname: "Proxy", level: 60)
        baseArchive.profiles.upsert(role, linkedAccount: nil)
        baseArchive.roster.recordAgents(summaries, for: BenchFixtures.uid, readAt: BenchFixtures.now)
        record(measure("PublicArchiveRecordBuilds_38", work: "38 builds x 5 reps (fresh + unchanged)", opts: opts) {
            var acc = 0
            for _ in 0..<5 {
                var archive = baseArchive
                archive.recordBuilds(builds, for: BenchFixtures.uid, readAt: BenchFixtures.now, catalog: catalog)
                archive.recordBuilds(builds, for: BenchFixtures.uid, readAt: BenchFixtures.now.addingTimeInterval(60), catalog: catalog)
                acc &+= archive.builds.agents(for: BenchFixtures.uid).count
            }
            return acc
        })
    }

    // 5. Disc Grading (38 builds x 20), 540-disc inventory grading, BuildDiff + contentHash
    if shouldRun("DiscGrading_38Builds_x20") || shouldRun("DiscInventory_540Discs") || shouldRun("BuildDiffSlots_38x10") {
        let (builds, _) = BenchFixtures.makeBuilds(catalog: catalog)
        let (upgradedBuilds, _) = BenchFixtures.makeBuilds(catalog: catalog, levelOffset: 1)
        let profiles = catalog.buildProfiles
        let agentProfiles: [(AgentBuild, AgentBuildProfile?)] = builds.map { build in
            let known = catalog.agent(build.agentID)
            return (build, profiles.profile(for: build.agentID, specialty: known?.specialty, attribute: known?.attribute))
        }
        if shouldRun("DiscGrading_38Builds_x20") {
            record(measure("DiscGrading_38Builds_x20", work: "38 builds x 20 = 760 grades", opts: opts) {
                var acc = 0
                for _ in 0..<20 {
                    for (build, profile) in agentProfiles {
                        if case .graded(let report) = DiscGradingEngine.grade(build, profile: profile) {
                            acc &+= Int((report.score * 1000).rounded())
                        }
                    }
                }
                return acc
            })
        }
        if shouldRun("DiscInventory_540Discs") {
            var inventory: [(DriveDisc, AgentBuildProfile)] = []
            inventory.reserveCapacity(540)
            while inventory.count < 540 {
                for (build, profile) in agentProfiles {
                    guard let profile else { continue }
                    for disc in build.discs {
                        inventory.append((disc, profile))
                        if inventory.count == 540 { break }
                    }
                    if inventory.count == 540 { break }
                }
            }
            record(measure("DiscInventory_540Discs", work: "540 discs x 5 reps = 2700 disc grades", opts: opts) {
                var acc = 0
                for _ in 0..<5 {
                    for (disc, profile) in inventory {
                        if let slot = DiscGradingEngine.gradeDisc(disc, from: .enka, profile: profile) {
                            acc &+= Int((slot.effectiveRolls * 100).rounded())
                        }
                    }
                }
                return acc
            })
        }
        if shouldRun("BuildDiffSlots_38x10") {
            let pairs: [(AgentBuild, AgentBuild, AgentBuildProfile?)] = zip(builds, upgradedBuilds).enumerated().map { idx, pair in
                (pair.0, pair.1, agentProfiles[idx].1)
            }
            record(measure("BuildDiffSlots_38x10", work: "38 snapshots+diffs x 10 reps", opts: opts) {
                var acc = 0
                for _ in 0..<10 {
                    for (before, after, profile) in pairs {
                        let s1 = BuildSnapshot(build: before, grade: .noProfile, takenAt: BenchFixtures.now)
                        let s2 = BuildSnapshot(build: after, grade: .noProfile, takenAt: BenchFixtures.now.addingTimeInterval(60))
                        if let diff = BuildDiff(baseline: s1, current: s2) {
                            acc &+= diff.slotChanges(profile: profile).count &+ s1.contentHash.utf8.count
                        }
                    }
                }
                return acc
            })
        }
    }

    // 6. Endgame Scoring, RosterPullAdvisor, Allocator
    if shouldRun("TeamScoringInit_x20") {
        record(measure("TeamScoringInit_x20", work: "20 engine inits", opts: opts) {
            var acc = 0
            for _ in 0..<20 {
                let scorer = TeamScoringEngine(catalog: catalog)
                acc &+= scorer.boss(named: "Sacrifice Bringer") == nil ? 0 : 1
            }
            return acc
        })
    }

    if shouldRun("RosterPullAdvisor_38") || shouldRun("RosterPullAdvisor_Mid24")
        || shouldRun("EndgameAlloc_Ranked_38") || shouldRun("EndgameAlloc_Creative_38")
        || shouldRun("EndgameAlloc_Ranked_Full65") || shouldRun("EndgameAlloc_Creative_Full65")
        || shouldRun("EndgameAlloc_Pinned_Full65") || shouldRun("SquadScan_MultiCycle_Full65") {
        let scorer = TeamScoringEngine(catalog: catalog)
        if shouldRun("RosterPullAdvisor_38") || shouldRun("RosterPullAdvisor_Mid24") {
            let advisor = RosterPullAdvisor(scorer: scorer)
            if shouldRun("RosterPullAdvisor_38") {
                record(measure("RosterPullAdvisor_38", work: "38 owned -> unowned candidates", opts: opts) {
                    let picks = advisor.recommendations(for: BenchFixtures.deepRosterSet)
                    var hash = FNV64()
                    hash.mix(picks)
                    return hash.checksum
                })
            }
            if shouldRun("RosterPullAdvisor_Mid24") {
                record(measure("RosterPullAdvisor_Mid24", work: "24 owned -> unowned candidates", opts: opts) {
                    let picks = advisor.recommendations(for: BenchFixtures.midRosterSet)
                    var hash = FNV64()
                    hash.mix(picks)
                    return hash.checksum
                })
            }
        }
        let allocator = EndgameTeamAllocator(scorer: scorer)
        if shouldRun("EndgameAlloc_Ranked_38") || shouldRun("EndgameAlloc_Creative_38") {
            let names = ["Sacrifice Bringer", "Miasma Priest", "Typhon Destroyer"]
            let rooms = names.compactMap { name in
                scorer.boss(named: name).map { EndgameTeamAllocator.Encounter(id: name, profile: $0) }
            }
            if shouldRun("EndgameAlloc_Ranked_38") {
                record(try measure("EndgameAlloc_Ranked_38", work: "3 rooms, 38 agents, top 10", opts: opts) {
                    let res = try allocator.allocate(roster: BenchFixtures.deepRosterSet, encounters: rooms, limit: 10, mode: .ranked)
                    var hash = FNV64()
                    hash.mix(res)
                    return hash.checksum
                })
            }
            if shouldRun("EndgameAlloc_Creative_38") {
                record(try measure("EndgameAlloc_Creative_38", work: "3 rooms, 38 agents, top 10", opts: opts) {
                    let res = try allocator.allocate(roster: BenchFixtures.deepRosterSet, encounters: rooms, limit: 10, mode: .creative())
                    var hash = FNV64()
                    hash.mix(res)
                    return hash.checksum
                })
            }
        }
        if shouldRun("EndgameAlloc_Ranked_Full65") || shouldRun("EndgameAlloc_Creative_Full65")
            || shouldRun("EndgameAlloc_Pinned_Full65") || shouldRun("SquadScan_MultiCycle_Full65") {
            let fullRoster = Set(catalog.agents.map(\.id))
            let fullLevels = Dictionary(catalog.agents.enumerated().map { idx, agent in
                (agent.id, idx % 5 == 0 ? 50 : 60)
            }, uniquingKeysWith: { _, last in last })
            let modernNames = ["Newborn Chain - Nameless Kelim", "Ye Shiyuan the Thrall", "Girtablullu"]
            let modernRooms = modernNames.compactMap { name in
                scorer.boss(named: name).map { EndgameTeamAllocator.Encounter(id: name, profile: $0) }
            }
            if shouldRun("EndgameAlloc_Ranked_Full65") {
                record(try measure("EndgameAlloc_Ranked_Full65", work: "3 rooms, \(fullRoster.count) agents, top 10", opts: opts) {
                    let res = try allocator.allocate(roster: fullRoster, encounters: modernRooms, limit: 10, mode: .ranked)
                    var hash = FNV64()
                    hash.mix(res)
                    return hash.checksum
                })
            }
            if shouldRun("EndgameAlloc_Creative_Full65") {
                record(try measure("EndgameAlloc_Creative_Full65", work: "3 rooms, \(fullRoster.count) agents, top 10", opts: opts) {
                    let res = try allocator.allocate(roster: fullRoster, encounters: modernRooms, limit: 10, mode: .creative())
                    var hash = FNV64()
                    hash.mix(res)
                    return hash.checksum
                })
            }
            if shouldRun("EndgameAlloc_Pinned_Full65") {
                let pinnedRooms: [EndgameTeamAllocator.Encounter] = [
                    scorer.boss(named: "Newborn Chain - Nameless Kelim").map {
                        .init(id: "Newborn Chain", profile: $0, pins: [AgentID(1601)])
                    },
                    scorer.boss(named: "Phaethon of the Scorched Horizon").map {
                        .init(id: "Scorched Horizon", profile: $0, pins: [AgentID(1581)])
                    },
                    scorer.boss(named: "Girtablullu").map {
                        .init(id: "Girtablullu", profile: $0)
                    },
                ].compactMap { $0 }
                record(try measure("EndgameAlloc_Pinned_Full65", work: "3 rooms, \(fullRoster.count) agents, 2 pins + levels", opts: opts) {
                    let res = try allocator.allocate(roster: fullRoster, levels: fullLevels, encounters: pinnedRooms, limit: 10, mode: .ranked)
                    var hash = FNV64()
                    hash.mix(res)
                    return hash.checksum
                })
            }
            if shouldRun("SquadScan_MultiCycle_Full65") {
                var tempArchive = PublicArchive()
                let summaries = catalog.agents.prefix(55).enumerated().map { idx, a in
                    HoYoLABAgentSummary(id: a.id, name: a.name, level: idx % 6 == 0 ? 50 : 60, mindscape: 0,
                                        rarity: a.rarity, attribute: a.attribute, specialty: a.specialty)
                }
                tempArchive.roster.recordAgents(summaries, for: BenchFixtures.uid, readAt: BenchFixtures.now)
                let agentRoster = tempArchive.roster[BenchFixtures.uid]
                let cycleA: [(bossName: String, profile: BossMatchupProfile)] = [
                    "Sacrifice Bringer", "Miasma Priest", "Typhon Destroyer",
                ].compactMap { name in scorer.boss(named: name).map { (name, $0) } }
                let cycleB: [(bossName: String, profile: BossMatchupProfile)] = [
                    "Newborn Chain - Nameless Kelim", "Ye Shiyuan the Thrall", "Girtablullu",
                ].compactMap { name in scorer.boss(named: name).map { (name, $0) } }
                record(try measure("SquadScan_MultiCycle_Full65", work: "2 cycles (ranked+creative), 55 agents", opts: opts) {
                    var hash = FNV64()
                    let r1 = try allocator.scan(assaultLineup: cycleA, cycleID: "bench-a", roster: agentRoster, mode: .ranked, scannedAt: BenchFixtures.now)
                    let r2 = try allocator.scan(assaultLineup: cycleB, cycleID: "bench-b", roster: agentRoster, mode: .creative(), scannedAt: BenchFixtures.now)
                    hash.mix(r1)
                    hash.mix(r2)
                    return hash.checksum
                })
            }
        }
    }

    // 7. Search & CodexBoardFacts
    if shouldRun("AgentSearch_100Queries") {
        let agentQueries: [AgentSearchQuery] = [
            AgentSearchQuery(text: "mi"),
            AgentSearchQuery(text: "miyabi"),
            AgentSearchQuery(text: "fire", tokens: [.rank(.s)]),
            AgentSearchQuery(text: "", tokens: [.specialty(.anomaly), .built]),
            AgentSearchQuery(text: "zzz_nomatch", tokens: [.attribute(.ice)]),
        ]
        record(measure("AgentSearch_100Queries", work: "5 queries x 20 reps", opts: opts) {
            var total = 0
            for _ in 0..<20 {
                for q in agentQueries {
                    let res = AgentSearchEngine.search(q, in: catalog.agents, builtAgentIDs: BenchFixtures.deepRosterSet)
                    total &+= res.matches.count &+ res.filterSuggestions.count
                }
            }
            return total
        })
    }

    if shouldRun("CodexSearch_140Queries") {
        let engine = CodexSearchEngine(catalog: catalog)
        let queries: [CodexSearchQuery] = [
            CodexSearchQuery(category: .agents, text: "mi"),
            CodexSearchQuery(category: .agents, text: "miy"),
            CodexSearchQuery(category: .agents, text: "miyabi"),
            CodexSearchQuery(category: .agents, text: "ice", tokens: [.rank(.s)]),
            CodexSearchQuery(category: .agents, text: "", tokens: [.specialty(.anomaly), .attribute(.ice)]),
            CodexSearchQuery(category: .wEngines, text: "deep"),
            CodexSearchQuery(category: .wEngines, text: "visitor", tokens: [.rank(.s)]),
            CodexSearchQuery(category: .wEngines, text: "", tokens: [.specialty(.attack)]),
            CodexSearchQuery(category: .driveDiscs, text: "wood"),
            CodexSearchQuery(category: .driveDiscs, text: "astral"),
            CodexSearchQuery(category: .bosses, text: "butcher"),
            CodexSearchQuery(category: .bosses, text: "ice", tokens: [.weakness(.ice)]),
            CodexSearchQuery(category: .bangboos, text: "shark"),
            CodexSearchQuery(category: .bangboos, text: "", tokens: [.attribute(.ice)]),
        ]
        record(measure("CodexSearch_140Queries", work: "14 queries x 10 reps", opts: opts) {
            var total = 0
            for _ in 0..<10 {
                for q in queries {
                    let res = engine.search(q)
                    total &+= res.matches.count &+ res.filterSuggestions.count
                }
            }
            return total
        })
    }

    if shouldRun("CodexBoardFacts_38x20") {
        let archive = BenchFixtures.makeLargeArchive(catalog: catalog, pullCount: 100)
        let roster = archive.roster[BenchFixtures.uid]
        record(measure("CodexBoardFacts_38x20", work: "38 builds x 20 reps", opts: opts) {
            var acc = 0
            for _ in 0..<20 {
                let facts = CodexBoardFacts(catalog: catalog, roster: roster, uid: BenchFixtures.uid)
                acc &+= facts.wEngines.count &+ facts.driveDiscs.count &+ facts.bosses.count
            }
            return acc
        })
    }

    // 8. Watch & Widget snapshots
    if shouldRun("WatchWire_Codec_200") {
        let snap = BenchFixtures.makeWatchSnapshot()
        record(try measure("WatchWire_Codec_200", work: "200 encode+decode round trips", opts: opts) {
            var acc = 0
            for _ in 0..<200 {
                let ctx = try WatchWire.applicationContext(snap)
                let decoded = try WatchWire.snapshot(in: ctx)
                acc &+= decoded.timers.count &+ (decoded.battery?.current ?? 0)
            }
            return acc
        })
    }

    if shouldRun("WatchTimeline_SmartStack_100") {
        let snap = BenchFixtures.makeWatchSnapshot()
        record(measure("WatchTimeline_SmartStack_100", work: "100 smartStack plans", opts: opts) {
            var acc = 0
            for _ in 0..<100 {
                let plan = WatchTimeline.smartStack(snap, from: BenchFixtures.now)
                acc &+= plan.dates.count
            }
            return acc
        })
    }

    if shouldRun("WidgetSnapshot_Build_100") {
        let archive = BenchFixtures.makeLargeArchive(catalog: catalog, pullCount: 200)
        let facts = PublicWidgetFacts(feed: nil, checkIn: nil, gate: .open, authenticatedUIDs: [BenchFixtures.uid])
        record(measure("WidgetSnapshot_Build_100", work: "100 builds", opts: opts) {
            var acc = 0
            for _ in 0..<100 {
                let snap = PublicWidgetSnapshot(archive: archive, facts: facts)
                acc &+= snap.profiles.count &+ (snap.selected == nil ? 0 : 1)
            }
            return acc
        })
    }

    // 9. PullSimulation, StationRedactor, WikiTemplateParser, TodaySnapshot
    if shouldRun("PullSimulation_4Goals_x5") {
        let simEngine = PullSimulationEngine()
        let goals: [PullGoal] = [
            .named(PullTarget(agent: AgentID(1091), copy: .mindscape(0))!),
            .named(PullTarget(agent: AgentID(1091), copy: .wEngine(refinement: 1))!),
            .named(PullTarget(agent: AgentID(1311), copy: .mindscape(0))!),
            .named(PullTarget(agent: AgentID(1321), copy: .mindscape(0))!),
        ]
        let pity: [SignalChannel: GachaPity] = [
            .exclusive: GachaPity(pulls: 27, guaranteed: false),
            .wEngine: GachaPity(pulls: 14, guaranteed: false),
        ]
        record(try measure("PullSimulation_4Goals_x5", work: "4 goals, budget 380, cashback x 5 reps", opts: opts) {
            var acc = 0
            for i in 0..<5 {
                let report = try simEngine.solve(
                    goals: goals,
                    pity: pity,
                    budget: 380 + i,
                    startingResidualSignal: 120,
                    cashbackProfile: .mixed
                )
                acc &+= Int((report.summary.cashbackProbability * 100_000).rounded())
                    &+ report.refundDistribution.medianRefundedPulls
                    &+ report.summary.cashbackMilestones.p50
            }
            return acc
        })
    }

    if shouldRun("StationRedactor_500Mixed") {
        let samples: [String] = [
            "catalogRequestFailed",
            "HoYoLAB note failed (offline)",
            "Ridu Station diagnostics (v1)\nMetrics: CPU seconds 1.42, scroll hitch ratio 0.003",
            "https://enka.network/api/zzz/uid/1000000042?info=1",
            #"{"retcode":0,"uid":"1000000042","ltoken_v2":"secret-token-value-12345","nickname":"ProxyOne","note":"ok"}"#,
            "Cookie: ltoken_v2=abc123def456; ltuid_v2=200000042; cookie_token_v2=xyz789\nDS: 1700000000,ab12CD,0123456789abcdef0123456789abcdef",
            "GET https://sg-public-api.hoyolab.com/event/game_record_zzz/api/zzz/note?role_id=1000000042&server=prod_gf_us&authkey=deadbeef12345",
            "Authorization: Bearer eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.payload.sig",
            "Agent Miyabi level 60 CRIT Rate 72.4% CRIT DMG 145.2% ATK 3000",
            "Profile 1000000042 synced 240 battery charges at 12:30:00 UTC",
        ]
        let urls: [URL] = [
            URL(string: "https://enka.network/api/zzz/uid/1000000042")!,
            URL(string: "https://sg-public-api.hoyolab.com/event/game_record_zzz/api/zzz/note?role_id=1000000042&server=prod_gf_us")!,
            URL(string: "https://raw.githubusercontent.com/Kaush10/ridu-station/catalog-data/catalog-v1.json")!,
            URL(string: "https://user:pass@example.com/path?ltoken_v2=secret&tab=builds")!,
        ]
        record(measure("StationRedactor_500Mixed", work: "500 texts + 200 URLs", opts: opts) {
            var hash = FNV64()
            for _ in 0..<50 {
                for s in samples {
                    hash.mix(StationRedactor.redact(s))
                }
                for u in urls {
                    hash.mix(StationRedactor.redact(url: u))
                }
            }
            return hash.checksum
        })
    }

    if shouldRun("WikiTemplateParser_100Docs") {
        let skillMarkup = """
        <!-- skill description -->
        When the equipper triggers {{Color|Ice|Frostburn}} or [[Disorder]], their '''CRIT DMG''' increases by {{Color|Keyword|(var1)}}% for 15s, stacking up to 3 times.<br/>
        Additionally, triggering {{Special Effect|Shimmering Frost}} restores '''20''' Energy &amp; deals {{Color|Ice|(var2)}}% of ATK as Ice DMG.<ref>Game tooltip</ref>
        <span class="mw-collapsible-content zzw-extra-effect">Hidden extra effect explanation with <span>nested</span> tags.</span>
        """
        let articleMarkup = """
        {{Agent Infobox
        |name = Hoshimi Miyabi
        |faction = Hollow Special Operations Section 6
        |attribute = Frost
        |specialty = Anomaly
        |rarity = S
        |image = Agent_Miyabi_Portrait.png
        }}
        {{Mindscape
        |mindscapeTitle1 = Blade of Frost
        |mindscapeEffect1 = While in '''Fallen Frost''' stance, {{Color|Ice|Ice DMG}} ignores 36% of enemy DEF.<br/>Triggers once every 12s.
        |mindscapeDesc1 = {{Description|A quiet vow kept since the fall of Eridu.}}
        |mindscapeTitle2 = Crescent Slash
        |mindscapeEffect2 = Basic Attack DMG increases by 30% &mdash; CRIT Rate increases by 15%.
        |mindscapeDesc2 = {{Description|Swift as winter wind.}}
        }}
        """
        record(measure("WikiTemplateParser_100Docs", work: "100 structured + 50 template parses", opts: opts) {
            var hash = FNV64()
            for _ in 0..<100 {
                let mech = WikiTemplateParser.structured(skillMarkup)
                hash.mix(mech.text)
                hash.mix(mech.spans.count)
            }
            for _ in 0..<50 {
                let boxes = WikiTemplateParser.templates(in: articleMarkup, named: "Agent Infobox")
                let mindscapes = WikiTemplateParser.templates(in: articleMarkup, named: "Mindscape")
                hash.mix(boxes.first?["name"] ?? "")
                hash.mix(mindscapes.first?["mindscapeTitle1"] ?? "")
            }
            return hash.checksum
        })
    }

    if shouldRun("TodaySnapshot_Decode_200") {
        let noteBody = Data("""
        {"retcode":0,"message":"OK","data":{\
        "energy":{"progress":{"max":240,"current":168},"restore":25920},\
        "vitality":{"max":400,"current":300},\
        "vhs_sale":{"sale_state":"SaleStateDoing"},\
        "card_sign":"CardSignDone",\
        "weekly_task":{"cur_point":900,"max_point":1300,"refresh_time":259200},\
        "bounty_commission":{"num":4,"total":4,"refresh_time":259200},\
        "member_card":{"is_open":true,"exp_time":"1555200","member_card_state":"MemberCardStateACK"}}}
        """.utf8)
        StubURLProtocol.handler = { @Sendable _ in (200, noteBody) }
        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [StubURLProtocol.self]
        let session = URLSession(configuration: cfg)
        let jar = HoYoLABCookieJar(cookieHeader: "ltoken_v2=bench-ltoken-value; ltuid_v2=200000042; cookie_token_v2=bench-cookie-token; account_mid_v2=bench-mid")!
        let client = HoYoLABPublicClient(session: session, jar: jar, now: { BenchFixtures.now })
        let role = GameRole(uid: BenchFixtures.uid, region: .america, nickname: "Proxy", level: 60)
        record(try await measureAsync("TodaySnapshot_Decode_200", work: "200 HoYoLAB today reads", opts: opts) {
            var acc = 0
            for _ in 0..<200 {
                let snap = try await client.today(for: role)
                acc &+= snap.battery.current &+ snap.engagement.current
            }
            return acc
        })
    }

    if shouldRun("CatalogDecode_Bundled_x20") {
        let catalogURL = URL(filePath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Sources/StationCore/Bundled/Catalog/catalog.json")
        let catalogBytes = try Data(contentsOf: catalogURL)
        record(try measure("CatalogDecode_Bundled_x20", work: "\(catalogBytes.count) B x 20 decodes", opts: opts) {
            var hash = FNV64()
            for _ in 0..<20 {
                let decoded = try PublicCatalog.decode(catalogBytes)
                hash.mix(decoded.agents.count)
                hash.mix(decoded.wEngines.count)
                hash.mix(decoded.bangboos.count)
                hash.mix(decoded.discSets.count)
                hash.mix(decoded.codes.count)
                hash.mix(decoded.coming.count)
                hash.mix(decoded.endgame.bosses.count)
                hash.mix(decoded.endgame.assaultLineups.count)
                hash.mix(decoded.endgame.shiyuWindows.count)
                hash.mix(decoded.standardPool.agents.count)
                hash.mix(decoded.standardPool.wEngines.count)
                if let first = decoded.agents.first {
                    hash.mix(first.id.rawValue)
                    hash.mix(first.name)
                    hash.mix(first.portrait.absoluteString)
                }
                if let last = decoded.discSets.last {
                    hash.mix(last.id)
                    hash.mix(last.name)
                }
            }
            return hash.checksum
        })
    }

    if shouldRun("PublicArchiveEq_Mature_x5000") {
        let archiveA = BenchFixtures.makeMatureArchive(catalog: catalog)
        let archiveB = archiveA
        record(measure("PublicArchiveEq_Mature_x5000", work: "365d+6k pulls+24cyc+50claims == x5000", opts: opts) {
            var acc = 0
            for _ in 0..<5_000 {
                if archiveA == archiveB { acc &+= 1 }
            }
            return acc
        })
    }

    if shouldRun("InterKnotCutout_Synthetic_x5") {
        let sourcePNG = BenchFixtures.makeSyntheticTicketPNG()
        record(measure("InterKnotCutout_Synthetic_x5", work: "680x472 straight PNG cutout x 5", opts: opts) {
            var hash = FNV64()
            for _ in 0..<5 {
                if let out = InterKnotTicketCutoutProcessor.cutout(from: sourcePNG) {
                    hash.mix(Int(out.geometry.imageSize.width))
                    hash.mix(Int(out.geometry.imageSize.height))
                    hash.mix(Int(out.geometry.bodyRect.minX))
                    hash.mix(Int(out.geometry.bodyRect.minY))
                    hash.mix(out.png.count)
                    for byte in out.png.prefix(256) { hash.mix(byte) }
                }
            }
            return hash.checksum
        })
    }

    if opts.json {
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        let data = try enc.encode(results)
        print(String(decoding: data, as: UTF8.self))
    }
} catch {
    fputs("Benchmark error: \(error)\n", stderr)
    exit(1)
}
