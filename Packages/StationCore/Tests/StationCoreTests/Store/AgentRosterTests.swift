import Foundation
import Testing
@testable import StationCore

struct AgentRosterTests {
    let uid = StoreFixtures.uid
    let yixuanID = AgentID(1371)
    let monday = StoreFixtures.time("2026-11-30T10:00:00-05:00")
    let wednesday = StoreFixtures.time("2026-12-02T10:00:00-05:00")
    let friday = StoreFixtures.now

    @Test(arguments: [("1371", "enka"), ("1261", "hoyolab")])
    func archivedBuildMustBelongToItsAgentAndSource(key: String, source: String) throws {
        let record = AgentRoster.Read(try GradingFixtures.build(1261), readAt: monday)
        let encoded = String(decoding: try JSONEncoder().encode(record), as: UTF8.self)
        let json = #"{"builds":{"\#(key)":{"\#(source)":\#(encoded)}}}"#
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(AgentRoster.self, from: Data(json.utf8)) }
    }

    @Test func keepsTheNewestReadOfEachList() {
        var roster = RosterArchive()
        let ratThiren = HoYoLABAgentSummary(id: AgentID(1261), name: "\u{4a}ane", level: 60, mindscape: 1, rarity: .s,
                                       attribute: .physical, specialty: .anomaly)
        let anby = HoYoLABAgentSummary(id: AgentID(1011), name: "Anby", level: 20, mindscape: 0, rarity: .a,
                                       attribute: .electric, specialty: .stun)
        roster.recordAgents([ratThiren, anby], for: uid, readAt: wednesday)
        roster.recordAgents([ratThiren], for: uid, readAt: monday)
        roster.recordBangboos([HoYoLABBangboo(id: 53001, name: "Penguinboo", rarity: .a, level: 60, rank: 5)], for: uid,
                              readAt: friday)

        #expect(roster[uid].agents?.value.map(\.name) == ["\u{4a}ane", "Anby"])
        #expect(roster[uid].agents?.readAt == wednesday)
        #expect(roster[uid].bangboos?.value.map(\.rank) == [5])
        #expect(roster[StoreFixtures.otherUID].agents == nil)
    }

    @Test func gradesEnkaUntilHoYoLABReadsDifferentDiscs() throws {
        let enka = try GradingFixtures.build(1371)
        let sameFromHoYoLAB = try #require(GradingFixtures.withoutRollCounts(enka))
        var archive = StoreFixtures.archiveWithProfile()

        archive.recordBuilds([enka], for: uid, readAt: monday)
        archive.recordBuilds([sameFromHoYoLAB], for: uid, readAt: wednesday)
        #expect(archive.roster[uid].build(of: yixuanID)?.value.source == .enka)
        #expect(archive.builds.snapshots(of: yixuanID, for: uid).map(\.takenAt) == [monday])

        #expect(archive.roster[uid].supportBuild(of: yixuanID)?.value.source == .hoyolab)
        let weaker = try #require(GradingFixtures.withoutRollCounts(try StoreFixtures.weakerYixuan()))
        archive.recordBuilds([weaker], for: uid, readAt: friday)
        #expect(archive.roster[uid].build(of: yixuanID)?.value.source == .hoyolab)
        #expect(archive.builds.snapshots(of: yixuanID, for: uid).map(\.takenAt) == [monday, friday])
        #expect(archive.builds.snapshots(of: yixuanID, for: uid).map { $0.numbers?.tier } == [.sss, .ss])
    }

    @Test(arguments: [(50, 1, 7), (60, 0, 7), (60, 1, 6)])
    func anAgentRaisedSinceTheShowcaseIsGradedFromHoYoLAB(level: Int, mindscape: Int, core: Int) throws {
        let worn = try GradingFixtures.build(1371)
        func yixuan(_ source: BuildSource, level: Int, mindscape: Int, core: Int) throws -> AgentBuild {
            try #require(AgentBuild(agentID: yixuanID, source: source, level: level, mindscape: mindscape,
                                    engine: worn.engine, discs: worn.discs,
                                    skills: worn.skills.merging([.core: core]) { _, new in new }, stats: worn.stats))
        }
        let showcased = try yixuan(.enka, level: level, mindscape: mindscape, core: core)
        let current = try yixuan(.hoyolab, level: 60, mindscape: 1, core: 7)
        var archive = StoreFixtures.archiveWithProfile()

        archive.recordBuilds([showcased], for: uid, readAt: monday)
        archive.recordBuilds([current], for: uid, readAt: wednesday)
        #expect(archive.roster[uid].build(of: yixuanID)?.value == current)
        #expect(archive.builds.snapshots(of: yixuanID, for: uid).map(\.takenAt) == [monday])
    }

    @Test func aShowcaseKeepsItsPlayerOrderAndRefreshTime() async throws {
        let showcase = try await EnkaFixtures.showcase("showcase-oracle.json")
        var archive = StoreFixtures.archiveWithProfile()
        archive.recordShowcase(showcase, for: uid, readAt: friday)

        let stored = try #require(archive.roster[uid].showcase)
        #expect(stored.agents == [1091, 1261, 1371, 1561, 1581, 1611].map { AgentID($0) })
        #expect(stored.player.nickname == "Proxy")
        #expect(stored.refreshesAt == showcase.refreshesAt)
        #expect(archive.roster[uid].builtAgents.count == 6)
        #expect(archive.builds.agents(for: uid).count == 6)
        #expect(archive.builds.snapshots(of: yixuanID, for: uid).last?.numbers?.tier == .sss)
    }

    @Test func supportGoalsRoundTripPerAccountAndCanBeRemoved() throws {
        let agent = AgentID(1311)
        var archive = RosterArchive()
        archive.setSupportSkills([.core, .special], agent: agent, for: uid)
        let saved = try JSONEncoder().encode(archive)
        var restored = try JSONDecoder().decode(RosterArchive.self, from: saved)
        #expect(restored[uid].supportSkills[agent] == [.core, .special])
        #expect(restored[StoreFixtures.otherUID].supportSkills.isEmpty)
        restored.setSupportSkills([], agent: agent, for: uid)
        #expect(restored == archive)
        restored.setSupportSkills(nil, agent: agent, for: uid)
        #expect(restored[uid].supportSkills.isEmpty)
    }

    @Test func starsKeepTheirOrderAndMergeAsAUnion() {
        var local = RosterArchive()
        local.setStarred(true, agent: AgentID(1371), for: uid)
        local.setStarred(true, agent: AgentID(1091), for: uid)
        local.setStarred(true, agent: AgentID(1261), for: uid)
        local.setStarred(false, agent: AgentID(1091), for: uid)
        local.setStarred(true, agent: AgentID(1091), for: uid)
        var other = RosterArchive()
        other.setStarred(true, agent: AgentID(1581), for: uid)
        other.setStarred(true, agent: AgentID(1371), for: uid)

        #expect(local[uid].starred == [1371, 1261, 1091].map { AgentID($0) })
        let merged = local.merging(other)
        #expect(merged[uid].starred == [1371, 1261, 1091, 1581].map { AgentID($0) })
        #expect(merged.merging(other) == merged)
        #expect(merged.merging(merged) == merged)
    }

    @Test func mergingKeepsTheNewerBuildFromEachSource() throws {
        let enka = try GradingFixtures.build(1371)
        let weaker = try #require(GradingFixtures.withoutRollCounts(try StoreFixtures.weakerYixuan()))
        var phone = StoreFixtures.archiveWithProfile()
        phone.recordBuilds([enka], for: uid, readAt: monday)
        var backup = StoreFixtures.archiveWithProfile()
        backup.recordBuilds([weaker], for: uid, readAt: friday)
        backup.recordHoYoLABBuildsRead(for: uid, at: friday)

        let merged = phone.merging(backup)
        #expect(merged.roster[uid].build(of: yixuanID)?.value.source == .hoyolab)
        #expect(merged.roster[uid].buildsReadAt == friday)
        #expect(merged.merging(backup) == merged)
        #expect(backup.merging(phone).roster == merged.roster)
    }

    @Test func accountStatsKeepTheNewestReadAndMergeOnce() throws {
        let older = HoYoLABAccountStats(activeDays: 344, agentsOwned: 35, bangboosOwned: 14, achievements: 350,
                                        shiyuFrontiers: 7, reputation: "Lv. 60")
        let newer = HoYoLABAccountStats(activeDays: 345, agentsOwned: 36, bangboosOwned: 14, achievements: 355,
                                        shiyuFrontiers: 7, reputation: "Lv. 60")
        var phone = RosterArchive()
        phone.recordStats(newer, for: uid, readAt: friday)
        phone.recordStats(older, for: uid, readAt: monday)
        var backup = RosterArchive()
        backup.recordStats(older, for: uid, readAt: wednesday)

        #expect(phone[uid].stats?.value.activeDays == 345)
        #expect(phone[uid].stats?.readAt == friday)
        #expect(backup.merging(phone)[uid].stats?.value.achievements == 355)
        #expect(phone.merging(backup) == phone)

        let json = Data(#"{"byUID":{"1000000042":{"starred":[],"builds":{}}}}"#.utf8)
        let wave3 = try StoreFiles.decoder().decode(RosterArchive.self, from: json)
        #expect(wave3[uid].stats == nil)
    }

    @Test func archivesWrittenBeforeTheRosterStillOpen() throws {
        var archive = StoreFixtures.archiveWithProfile()
        archive.builds.record(StoreFixtures.snapshot(try GradingFixtures.build(1371), at: monday), for: uid)
        var json = try #require(try JSONSerialization.jsonObject(with: StoreFiles.encoder().encode(archive)) as? [String: Any])
        json.removeValue(forKey: "roster")
        var builds = try #require(json["builds"] as? [String: Any])
        var tracks = try #require(builds["tracks"] as? [String: Any])
        var track = try #require((tracks["1000000042"] as? [String: Any])?["1371"] as? [String: Any])
        var snapshots = try #require(track["snapshots"] as? [[String: Any]])
        snapshots[0].removeValue(forKey: "build")
        track["snapshots"] = snapshots
        tracks["1000000042"] = ["1371": track]
        builds["tracks"] = tracks
        json["builds"] = builds

        let decoded = try StoreFiles.decoder().decode(PublicArchive.self,
                                                      from: JSONSerialization.data(withJSONObject: json))
        #expect(decoded.roster == RosterArchive())
        #expect(decoded.builds.snapshots(of: yixuanID, for: uid).first?.build == nil)
        #expect(decoded.builds.snapshots(of: yixuanID, for: uid).first?.numbers?.tier == .sss)
    }
}
