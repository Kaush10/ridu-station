import Foundation
@testable import StationCore

enum StoreFixtures {
    static let uid = GameUID(rawValue: "1000000042")!
    static let otherUID = GameUID(rawValue: "1500000077")!
    static let role = HoYoLABFixtures.america
    static let otherRole = GameRole(uid: otherUID, region: .europe, nickname: "Proxy EU", level: 41)
    static let account = HoYoLABAccountID(rawValue: "200000042")!
    static let now = HoYoLABFixtures.fixtureNow
    static let eastern = TimeZone(secondsFromGMT: -5 * 3600)!

    static func time(_ text: String) -> Date { HoYoLABFixtures.time(text) }

    static func day(_ text: String) -> GameDay { GameDay(text)! }

    static func today(_ uid: GameUID = uid, engagement: Int, of max: Int = 400, at readAt: Date = now,
                      battery: Int = 182) -> TodaySnapshot {
        TodaySnapshot(uid: uid, readAt: readAt,
                      battery: BatteryReading(current: battery, max: 240, fullAt: time("2026-12-04T15:29:00-05:00"),
                                              provenance: .live(readAt: readAt)),
                      engagement: .init(current: engagement, max: max), scratchCard: .available,
                      videoStore: .running, interKnotPass: .active(expiresAt: time("2026-12-22T20:00:00-05:00")),
                      riduWeekly: .init(meter: .init(current: 700, max: 1300), resetsAt: time("2026-12-07T04:00:00-05:00")),
                      lostVoidBounty: .init(meter: .init(current: 2, max: 4), resetsAt: time("2026-12-07T04:00:00-05:00")))
    }

    static func shiyu(_ id: Int, opens: String, closes: String, outcome: ShiyuCycle.Outcome) -> ShiyuCycle {
        ShiyuCycle(id: id, opens: time(opens), closes: time(closes), outcome: outcome)
    }

    static let currentShiyu = shiyu(62031, opens: "2026-11-27T04:00:00-05:00", closes: "2026-12-11T03:59:59-05:00",
                                    outcome: .cleared(rating: .s, frontier: 7, score: 21_300))
    static let previousShiyu = shiyu(62030, opens: "2026-11-13T04:00:00-05:00", closes: "2026-11-27T03:59:59-05:00",
                                     outcome: .cleared(rating: .a, frontier: 6, score: nil))

    static let currentAssault = AssaultCycle(id: 1023, opens: time("2026-11-21T04:00:00-05:00"),
                                             closes: time("2026-12-05T04:00:00-05:00"), stars: 6, score: 14_920,
                                             runs: [.init(boss: "Fixture Boss A", stars: 3, score: 6050)])

    static func pull(_ id: UInt64, _ item: Int = 1081, _ rarity: Rarity = .b,
                     on channel: SignalChannel = .exclusive) -> PullRecord {
        PullRecord(id: PullID(rawValue: id), channel: channel, itemID: item, name: "Item \(item)",
                   kind: PullItemKind(itemID: item)!, rarity: rarity,
                   time: time("2026-11-01T12:00:00-05:00").addingTimeInterval(Double(id % 10_000) * 60))
    }

    static func snapshot(_ build: AgentBuild, at date: Date) -> BuildSnapshot {
        BuildSnapshot(build: build, grade: DiscGradingEngine.grade(build, profile: AgentBuildProfiles.standard[build.agentID]),
                      takenAt: date)
    }

    static func weakerYixuan() throws -> AgentBuild {
        let yixuan = try GradingFixtures.build(1371)
        let weaker = GradingFixtures.disc(.one, set: 33100, main: .flatHP, mainValue: 2200, [
            (.critRate, 2.4, .exact(1)), (.atkPercent, 3, .exact(1)), (.flatATK, 76, .exact(4)), (.pen, 18, .exact(2)),
        ])!
        return GradingFixtures.replacing(yixuan, with: [weaker])!
    }

    static func event(_ id: String, kind: EventKind, start: String, end: String) -> GameEvent {
        GameEvent(id: id, name: id, kind: kind,
                  window: EventWindow(start: .instant(time(start)), end: .instant(time(end)))!,
                  rewards: [], summary: "", cover: nil)
    }

    static func code(_ text: String) -> CodeRedemption.Code { CodeRedemption.Code(rawValue: text)! }

    static func archiveWithProfile() -> PublicArchive {
        var archive = PublicArchive()
        archive.profiles.upsert(role, linkedAccount: account)
        return archive
    }

    static func fullArchive() throws -> PublicArchive {
        var archive = archiveWithProfile()
        archive.profiles.upsert(otherRole, linkedAccount: nil)
        try archive.recordToday(today(engagement: 400))
        try archive.recordToday(today(engagement: 120, at: time("2026-12-03T21:00:00-05:00")))
        archive.endgame.recordShiyuRead([currentShiyu, previousShiyu], for: uid, readAt: now)
        archive.endgame.recordAssaultRead([currentAssault], for: uid, readAt: now)
        archive.builds.record(snapshot(try weakerYixuan(), at: time("2026-11-20T10:00:00-05:00")), for: uid)
        archive.builds.record(snapshot(try GradingFixtures.build(1371), at: now), for: uid)
        archive.pulls.merge([pull(1_700_000_001), pull(1_700_000_002, 1091, .s)], for: uid)
        archive.plans.update(for: uid) { planner in
            planner.setWallet(PullWallet(polychromes: 12_480, encryptedMasterTapes: 6, masterTapes: 14, boopons: 28)!,
                              at: now)
            planner.setPity(GachaPity(pulls: 62, guaranteed: true), on: .exclusive, at: now)
            planner.add(PullTarget(agent: AgentID(1371), copy: .mindscape(1))!, at: now)
        }
        archive.claims.setClaimed(true, eventID: "Special Visitor@2026-12-02T11:00:00", for: uid)
        try archive.setNotoriousHuntClears(3, for: uid, at: now)
        archive.claims.logRedemption(of: code("ZZZ34GIFT"), answer: .redeemed, at: now, for: uid)
        return archive
    }
}

final class TemporaryFolder: Sendable {
    let url: URL

    init() {
        url = FileManager.default.temporaryDirectory.appending(path: "StationPublicStoreTests-\(UUID().uuidString)",
                                                               directoryHint: .isDirectory)
    }

    deinit {
        try? FileManager.default.removeItem(at: url)
    }

    func file(_ name: String) -> URL { url.appending(path: name) }

    func bytes(_ name: String) -> Data? { try? Data(contentsOf: file(name)) }

    func names(in subfolder: String? = nil) -> [String] {
        let folder = subfolder.map { url.appending(path: $0) } ?? url
        return ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted()
    }
}
