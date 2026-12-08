import Foundation
import Testing
@testable import StationCore

struct EndgameScanHistoryTests {
    private let uid = StoreFixtures.uid
    private let otherUID = StoreFixtures.otherUID

    @Test func archiveKeepsReadableScansAlongsideDamagedEntries() throws {
        let archive = try StoreFixtures.fullArchive()
        var json = try object(StoreFiles.encoder().encode(archive))
        let scan = try object(Data("""
        {
          "cycle": {"kind": "deadlyAssault", "id": "2026-11-20"},
          "rooms": [{"id": "1", "bossID": "clockworksentinel", "bossName": "Clockwork Sentinel", "pins": [1091]}],
          "scannedAt": 800000000,
          "mode": "ranked",
          "options": [{
            "rank": 1,
            "teams": [{"encounterID": "1", "agents": [1091, 1191, 1251]}],
            "grade": "good",
            "reasonSummary": "The team hits an elemental weakness."
          }]
        }
        """.utf8))
        var future = scan
        future["mode"] = "futureMode"
        future["scannedAt"] = 800_000_001
        var invalid = scan
        invalid["rooms"] = []
        invalid["scannedAt"] = 800_000_002
        json["scanHistory"] = [
            StoreFixtures.uid.rawValue: [future, invalid, 42, scan],
            StoreFixtures.otherUID.rawValue: "damaged account history",
            "invalid-uid": [scan],
        ] as [String: Any]

        let restored = try StoreFiles.decoder().decode(PublicArchive.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(restored.plans == archive.plans)
        #expect(restored.pulls == archive.pulls)
        #expect(restored.activity == archive.activity)
        let kept = try #require(restored.scanHistory?.records(for: uid).first)
        #expect(kept.grade == .good)
        #expect(kept.reasonSummary == "The team hits an elemental weakness.")
        let reencoded = try object(StoreFiles.encoder().encode(restored))
        let history = reencoded["scanHistory"] as? [String: [[String: Any]]]
        #expect(history?[StoreFixtures.uid.rawValue]?.compactMap { $0["scannedAt"] as? Int } == [800_000_000])
        #expect(history?.keys.sorted() == [uid.rawValue])
    }

    @Test func legacyAndUnreadableHistoryKeepTheFullArchive() throws {
        let archive = try StoreFixtures.fullArchive()
        let legacy = try StoreFiles.encoder().encode(archive)
        var json = try object(legacy)
        #expect(json["scanHistory"] == nil)
        #expect(try StoreFiles.decoder().decode(PublicArchive.self, from: legacy) == archive)

        json["scanHistory"] = "malformed scan history"
        let damaged = try JSONSerialization.data(withJSONObject: json)
        #expect(try StoreFiles.decoder().decode(PublicArchive.self, from: damaged) == archive)
    }

    @Test func newerScansReplaceTheSameLineupAndKeepOtherLineupsAndUIDs() throws {
        let oldest = try scan(at: 1)
        let reordered = try scan(bosses: ["Ballet Twin", "Clockwork Sentinel"], at: 2)
        let anotherCycle = try scan(cycleID: "previous", at: 3)
        let anotherPatch = try scan(patch: "3.5", at: 4)
        let newer = try scan(at: 5, mode: .creative())
        let sameTimestamp = try scan(at: 5)

        var history = EndgameScanHistory()
        history.record(newer, for: uid)
        history.record(reordered, for: uid)
        history.record(anotherPatch, for: uid)
        history.record(anotherCycle, for: uid)
        history.record(oldest, for: uid)
        history.record(sameTimestamp, for: uid)
        history.record(newer, for: uid)
        history.record(oldest, for: otherUID)

        #expect(history.records(for: uid) == [newer, anotherPatch, anotherCycle, reordered])
        #expect(history.records(for: otherUID) == [oldest])
        #expect(history.records(for: uid).first?.mode == .creative)
        let data = try JSONEncoder().encode(history)
        #expect(try JSONDecoder().decode(EndgameScanHistory.self, from: data) == history)
    }

    @Test func historyEvictsTheOldestScansPerUID() throws {
        var history = EndgameScanHistory()
        let earliest = try scan(cycleID: "1", at: 1)
        history.record(earliest, for: otherUID)
        for cycle in (1...27).reversed() {
            history.record(try scan(cycleID: String(cycle), at: cycle), for: uid)
        }
        #expect(history.records(for: uid).map(\.cycle.id) == (4...27).reversed().map(String.init))
        #expect(history.records(for: otherUID) == [earliest])
    }

    @Test func backupMergeKeepsLocalDataAndTheNewestScanForEachLineup() throws {
        var phone = try StoreFixtures.fullArchive()
        let earlier = try scan(at: 1)
        let localOnly = try scan(cycleID: "phone", at: 2)
        let imported = try scan(at: 3, mode: .creative())
        phone.recordScan(earlier, for: uid)
        phone.recordScan(localOnly, for: uid)

        var exported = PublicArchive()
        exported.recordScan(imported, for: uid)
        exported.recordScan(earlier, for: otherUID)
        let file = try PublicBackupCodec.export(exported, exportedAt: StoreFixtures.now, timeZone: StoreFixtures.eastern)
        let backup = try PublicBackupCodec.decode(file.data)
        let merged = PublicBackupCodec.applying(backup, to: phone, mode: .merge)

        #expect(merged.scanHistory?.records(for: uid) == [imported, localOnly])
        #expect(merged.scanHistory?.records(for: otherUID) == [earlier])
        #expect(merged.plans == phone.plans)
        #expect(merged.pulls == phone.pulls)
        #expect(merged.activity == phone.activity)
        #expect(PublicBackupCodec.applying(backup, to: merged, mode: .merge) == merged)
        #expect(try StoreFiles.decoder().decode(PublicArchive.self, from: StoreFiles.encoder().encode(merged)) == merged)
    }

    @Test func shiyuUsesTheSelectedFrontiersTwoHalves() throws {
        let first = ShiyuHalfBrief(enemyNames: ["Clockwork Sentinel"], enemyLevel: 70, recommendedAttributes: [],
                                   weaknesses: [.ice], resistances: [.physical])
        let second = ShiyuHalfBrief(enemyNames: ["Ballet Twin"], enemyLevel: 70, recommendedAttributes: [],
                                    weaknesses: [.fire], resistances: [])
        let stage = ShiyuFrontierStage(number: 7, firstHalf: first, secondHalf: second, targetSRankCondition: nil)
        let now = StoreFixtures.now
        let cycle = ShiyuCycleBrief(cycleId: "2026-11-27", startsAt: now, endsAt: now.addingTimeInterval(86_400),
                                    buff: nil, stages: [stage], savedAt: now)
        let allocator = EndgameTeamAllocator()
        let scan = try allocator.scan(shiyu: cycle, frontier: 7, roster: AgentRoster(), scannedAt: now)

        #expect(scan.cycle.kind == .shiyu)
        #expect(scan.cycle.frontier == 7)
        #expect(scan.rooms.map(\.bossName) == ["Clockwork Sentinel", "Ballet Twin"])
        #expect(scan.options.first?.teams.map(\.encounterID) == ["1", "2"])
        #expect(scan.grade == .weak)
        #expect(throws: EndgameTeamAllocator.InputError.missingShiyuHalves(frontier: 6)) {
            try allocator.scan(shiyu: cycle, frontier: 6, roster: AgentRoster())
        }
    }

    @Test func shiyuTopThreeSurviveAnEmptyRescanAndStoreReopen() async throws {
        let now = StoreFixtures.now
        let owned = [1091, 1131, 1141, 1151, 1161, 1191, 1251, 1311, 1321, 1371, 1391, 1451].map(AgentID.init(_:))
        var roster = AgentRoster()
        roster.recordAgents(try owned.map { id in
            let agent = try #require(PublicCatalog.bundled.agent(id))
            return HoYoLABAgentSummary(id: id, name: agent.name, level: 60, mindscape: 0,
                                       rarity: agent.rarity, attribute: agent.attribute, specialty: agent.specialty)
        }, readAt: now)
        let half = ShiyuHalfBrief(enemyNames: ["Training Trial"], enemyLevel: 70, recommendedAttributes: [],
                                  weaknesses: [], resistances: [])
        let stages = [6, 7].map { ShiyuFrontierStage(number: $0, firstHalf: half, secondHalf: half, targetSRankCondition: nil) }
        let cycle = ShiyuCycleBrief(cycleId: "current", startsAt: now, endsAt: now.addingTimeInterval(3600),
                                    buff: nil, stages: stages, savedAt: now)
        let allocator = EndgameTeamAllocator()
        let earlier = try allocator.scan(shiyu: cycle, frontier: 6, roster: roster, patch: "3.4", scannedAt: now)
        let saved = try allocator.scan(shiyu: cycle, frontier: 7, roster: roster, patch: "3.4", scannedAt: now.addingTimeInterval(1))
        let empty = try allocator.scan(shiyu: cycle, frontier: 7, roster: roster, patch: "3.4",
                                       mode: .creative(scoreFloor: .max), scannedAt: now.addingTimeInterval(2))
        #expect(empty.options.isEmpty)
        let folder = TemporaryFolder()
        let store = try StationPublicStore(folder: folder.url)
        try await store.update { archive in
            for record in [earlier, saved, empty] { archive.recordScan(record, for: uid) }
        }
        let reopened = try StationPublicStore(folder: folder.url)
        let records = await reopened.archive.scanHistory?.records(for: uid)
        #expect(records == [saved, earlier])
        for record in try #require(records) {
            #expect(record.options.map(\.rank) == [1, 2, 3])
            #expect(Set(record.options.map(\.teams)).count == 3)
        }
    }

    @Test func cycleBuilderRejectsPinsOutsideTheSelectedLineup() throws {
        #expect(throws: EndgameTeamAllocator.InputError.unknownPinRoom(2)) {
            try EndgameTeamAllocator().scan(assaultStages: [stage(named: "Clockwork Sentinel")],
                                            cycleID: "current", roster: AgentRoster(), pins: [2: [AgentID(1091)]])
        }
    }

    private func scan(cycleID: String = "current", patch: String? = nil,
                      bosses: [String] = ["Clockwork Sentinel", "Ballet Twin"], at seconds: Int,
                      mode: EndgameTeamAllocator.Mode = .ranked) throws -> EndgameScanRecord {
        try EndgameTeamAllocator().scan(assaultStages: bosses.map(stage(named:)), cycleID: cycleID, roster: AgentRoster(),
                                        patch: patch, mode: mode, scannedAt: Date(timeIntervalSinceReferenceDate: Double(seconds)))
    }

    private func stage(named boss: String) -> DeadlyAssaultStageBrief {
        DeadlyAssaultStageBrief(mode: .trial, bossName: boss, enemyLevel: 70, weaknesses: [], resistances: [],
                                suggestedSpecialty: nil, stageMechanic: .init(paragraphs: []),
                                performanceRule: .init(paragraphs: []), targetScores: [])
    }

    private func object(_ data: Data) throws -> [String: Any] {
        try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }
}
