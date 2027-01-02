import Foundation
import Testing
@testable import StationCore

struct PublicBackupCodecTests {
    let now = StoreFixtures.now

    @Test func rejectsMisfiledTodayAndEndgameRecords() throws {
        var archive = StoreFixtures.archiveWithProfile()
        archive.profiles.upsert(StoreFixtures.otherRole, linkedAccount: nil)
        try archive.recordToday(StoreFixtures.today(engagement: 320))
        archive.endgame.recordShiyuRead([StoreFixtures.currentShiyu], for: StoreFixtures.uid, readAt: now)
        let file = try PublicBackupCodec.export(archive, exportedAt: now, timeZone: .gmt)
        let text = String(decoding: file.data, as: UTF8.self)
        let today = try #require(text.range(of: #""today" :"#))
        let misplaced = text.replacingOccurrences(of: #""uid" : "\#(StoreFixtures.uid)""#,
                                                  with: #""uid" : "\#(StoreFixtures.otherUID)""#,
                                                  range: today.lowerBound..<text.endIndex)
        let wrongCycle = text.replacingOccurrences(of: #""62031" :"#, with: #""62030" :"#)
        #expect(throws: PublicBackupError.unreadable) { try PublicBackupCodec.decode(Data(misplaced.utf8)) }
        #expect(throws: PublicBackupError.unreadable) { try PublicBackupCodec.decode(Data(wrongCycle.utf8)) }
    }

    @Test func rejectsInvalidWeeklyResetInBackup() throws {
        var archive = StoreFixtures.archiveWithProfile()
        try archive.setNotoriousHuntClears(2, for: StoreFixtures.uid, at: now)
        let file = try PublicBackupCodec.export(archive, exportedAt: now, timeZone: .gmt)
        let text = String(decoding: file.data, as: UTF8.self)
        let wrongDay = text.replacingOccurrences(of: "2026-11-30", with: "2026-12-01")
        try #require(wrongDay != text)
        #expect(throws: PublicBackupError.unreadable) { try PublicBackupCodec.decode(Data(wrongDay.utf8)) }
    }

    @Test(arguments: [2, 30])
    func conflictingPullIDsCannotSilentlyDropHistory(count: Int) throws {
        var archive = PublicArchive()
        archive.pulls.merge(PullHistoryTests.pulls(.exclusive, from: 1, PullHistoryTests.filler(count)), for: StoreFixtures.uid)
        let file = try PublicBackupCodec.export(archive, exportedAt: now, timeZone: .gmt)
        let text = String(decoding: file.data, as: UTF8.self)
        let conflict = text.replacingOccurrences(of: #""id" : "2""#, with: #""id" : "1""#)
        #expect(throws: PublicBackupError.unreadable) { try PublicBackupCodec.decode(Data(conflict.utf8)) }
    }

    @Test func largeBackupsDecodeFromSlicesAndRespectTheStandardDecoderForRepeatedFields() throws {
        var archive = PublicArchive()
        archive.pulls.merge(PullHistoryTests.pulls(.exclusive, from: 1, PullHistoryTests.filler(30)), for: StoreFixtures.uid)
        let file = try PublicBackupCodec.export(archive, exportedAt: now, timeZone: .gmt)
        let prefix = Data(repeating: 0, count: file.data.count)
        let slice = (prefix + file.data).dropFirst(prefix.count)
        #expect(try PublicBackupCodec.decode(slice).archive == archive)

        let text = String(decoding: file.data, as: UTF8.self)
        let repeated = text.replacingOccurrences(of: #""itemID" : 12001"#, with: #""itemID" : 12001, "itemID" : 12002"#)
        try #require(repeated != text)
        struct Envelope: Decodable { let archive: PublicArchive }
        let data = Data(repeated.utf8)
        let expected = try StoreFiles.decoder().decode(Envelope.self, from: data)
        #expect(try PublicBackupCodec.decode(data).archive == expected.archive)
    }

    @Test func repeatedImportsRepairPlanAndGoalIDsWithoutDuplicatingPlans() throws {
        let uid = StoreFixtures.uid
        let goals = [PullGoal.generic(channel: .exclusive), .generic(channel: .wEngine)]
        let firstPlan = SavedPullPlan(name: "First", goals: goals, updatedAt: now)
        let secondPlan = SavedPullPlan(name: "Second", updatedAt: now)
        var archive = PublicArchive()
        archive.plans.update(for: uid) { $0 = PullPlanner(plans: [firstPlan, secondPlan]) }
        let file = try PublicBackupCodec.export(archive, exportedAt: now, timeZone: .gmt)
        let text = String(decoding: file.data, as: UTF8.self)
        let corrupted = text.replacingOccurrences(of: goals[1].id.uuidString, with: goals[0].id.uuidString)
            .replacingOccurrences(of: secondPlan.id.uuidString, with: firstPlan.id.uuidString)
        let data = Data(corrupted.utf8)
        let first = try PublicBackupCodec.decode(data)
        let plans = first.archive.plans.planner(of: uid).plans
        #expect(plans.map(\.name) == ["First", "Second"])
        #expect(Set(plans.map(\.id)).count == 2)
        #expect(plans.first?.goals.map(\.channel) == [.exclusive, .wEngine])
        #expect(Set(plans.first?.goals.map(\.id) ?? []).count == 2)
        let again = try PublicBackupCodec.decode(data)
        #expect(PublicBackupCodec.applying(again, to: first.archive, mode: .merge) == first.archive)
    }

    @Test func anExportNamesItselfAndRoundTrips() throws {
        let archive = try StoreFixtures.fullArchive()
        let file = try PublicBackupCodec.export(archive, exportedAt: now, timeZone: StoreFixtures.eastern)

        #expect(file.fileName == "StationPublic-2026-12-04.stationpublic.json")
        #expect(file.contentTypeIdentifier == "com.kaush.stationpublic.archive")
        #expect(PublicBackupCodec.conformsToTypeIdentifier == "public.json")
        let text = String(decoding: file.data, as: UTF8.self)
        #expect(text.contains(#""format" : "com.kaush.stationpublic.archive""#))
        #expect(text.contains(#""schemaVersion" : 1"#))

        let backup = try PublicBackupCodec.decode(file.data)
        #expect(backup.exportedAt == now)
        #expect(backup.archive == archive)
        #expect(PublicBackupCodec.fileName(exportedAt: StoreFixtures.time("2026-12-04T23:30:00-05:00"), timeZone: .gmt)
            == "StationPublic-2026-12-05.stationpublic.json")
    }

    @Test func everyUserOwnedDomainSurvivesTheBackup() throws {
        let uid = StoreFixtures.uid
        var archive = try StoreFixtures.fullArchive()
        archive.roster.setStarred(true, agent: AgentID(1371), for: uid)
        archive.roster.setStarred(true, agent: AgentID(1091), for: uid)
        try archive.recordEngagementPresented(320, for: uid, at: now)
        let scan = try StoreFiles.decoder().decode(EndgameScanRecord.self, from: Data("""
        {"cycle": {"kind": "shiyu", "id": "62031", "frontier": 7}, "scannedAt": 800000000, "mode": "ranked",
         "rooms": [{"id": "1", "bossID": "clockworksentinel", "bossName": "Clockwork Sentinel", "pins": [1091, 1371]}],
         "options": [{"rank": 1, "grade": "good", "teams": [{"encounterID": "1", "agents": [1091, 1371, 1251]}]}]}
        """.utf8))
        archive.recordScan(scan, for: uid)

        let restored = try PublicBackupCodec.decode(
            PublicBackupCodec.export(archive, exportedAt: now, timeZone: .gmt).data).archive

        #expect(restored == archive)
        #expect(restored.profiles.all.map(\.uid) == [uid, StoreFixtures.otherUID])
        #expect(restored.profiles[uid]?.linkedAccount == StoreFixtures.account)
        #expect(restored.plans.planner(of: uid).queue == [try #require(PullTarget(agent: AgentID(1371), copy: .mindscape(1)))])
        #expect(restored.pulls.history(of: uid).records.count == 2)
        #expect(restored.claims.claimedEventIDs(of: uid) == ["Special Visitor@2026-12-02T11:00:00"])
        #expect(restored.scanHistory?.records(for: uid) == [scan])
        #expect(restored.roster[uid].starred == [AgentID(1371), AgentID(1091)])
        #expect(restored.builds.snapshots(of: AgentID(1371), for: uid).count == 2)
        #expect(restored.engagementLastPresented(for: uid, at: now) == 320)
        #expect(restored.membership == archive.membership)
        #expect(restored.membership != InterKnotMembershipHistory())
    }

    @Test func importRejectsForeignNewerAndBrokenFiles() throws {
        #expect(throws: PublicBackupError.notAStationPublicBackup) {
            try PublicBackupCodec.decode(Data(#"{"schemaVersion": 1, "archive": {}}"#.utf8))
        }
        #expect(throws: PublicBackupError.notAStationPublicBackup) {
            try PublicBackupCodec.decode(Data(#"{"format": "com.example.other", "schemaVersion": 1}"#.utf8))
        }
        #expect(throws: PublicBackupError.newerSchema(found: 2, supported: 1)) {
            try PublicBackupCodec.decode(Data(#"{"format": "com.kaush.stationpublic.archive", "schemaVersion": 2, "exportedAt": 0, "archive": {"schemaVersion": 2}}"#.utf8))
        }
        #expect(throws: PublicBackupError.unreadable) {
            try PublicBackupCodec.decode(Data(#"{"format": "com.kaush.stationpublic.archive", "schemaVersion": 1, "exportedAt": 0, "archive": {"schemaVersion": 1}}"#.utf8))
        }
        #expect(throws: PublicBackupError.unreadable) { try PublicBackupCodec.decode(Data("not json".utf8)) }
    }

    @Test func replaceTakesTheBackupAndMergeUnionsItWithThePhone() throws {
        let backup = try PublicBackupCodec.decode(
            PublicBackupCodec.export(try StoreFixtures.fullArchive(), exportedAt: now, timeZone: StoreFixtures.eastern).data)
        var phone = PublicArchive()
        phone.profiles.upsert(StoreFixtures.otherRole, linkedAccount: nil)
        phone.pulls.merge([StoreFixtures.pull(1_500_000_001, on: .stable)], for: StoreFixtures.otherUID)

        #expect(PublicBackupCodec.applying(backup, to: phone, mode: .replace) == backup.archive)

        let merged = PublicBackupCodec.applying(backup, to: phone, mode: .merge)
        #expect(merged.profiles.selectedUID == StoreFixtures.otherUID)
        #expect(merged.profiles.all.count == 2)
        #expect(merged.pulls.history(of: StoreFixtures.otherUID).records.count == 1)
        #expect(merged.pulls.history(of: StoreFixtures.uid).records.count == 2)
        #expect(merged.today[StoreFixtures.uid]?.readAt == now)
        #expect(merged.builds.snapshots(of: AgentID(1371), for: StoreFixtures.uid).count == 2)
        #expect(merged.claims.settledCodes(of: StoreFixtures.uid) == [StoreFixtures.code("ZZZ34GIFT")])
        #expect(PublicBackupCodec.applying(backup, to: merged, mode: .merge) == merged)
    }

    @Test func mergingABackupKeepsDistinctLegacyPlansAndArchivedReceipts() throws {
        let uid = StoreFixtures.uid
        let localTarget = try #require(PullTarget(agent: AgentID(1371), copy: .mindscape(0)))
        let incomingTarget = try #require(PullTarget(agent: AgentID(1091), copy: .mindscape(0)))
        var phone = PublicArchive()
        phone.plans.update(for: uid) { $0 = PullPlanner(queue: [localTarget]) }
        var other = PublicArchive()
        let receipt = ArchivedPlanReceipt(completedAt: now, pullsSpent: 42, landedPity: 42,
                                          completedGoalsSummary: "Finished", finalCashbackProbability: 1)
        var incoming = PullPlanner(queue: [incomingTarget])
        let archivedID = incoming.createPlan(name: "Finished", select: false, at: now).id
        let didArchive = incoming.archivePlan(id: archivedID, at: now, receipt: receipt)
        try #require(didArchive)
        other.plans.update(for: uid) { $0 = incoming }
        let file = try PublicBackupCodec.export(other, exportedAt: now, timeZone: .gmt)
        let backup = try PublicBackupCodec.decode(file.data)

        let merged = PublicBackupCodec.applying(backup, to: phone, mode: .merge)
        let planner = merged.plans.planner(of: uid)
        #expect(planner.activePlanID == PullPlanner.defaultPlanID)
        #expect(planner.activePlans.map(\.namedTargets) == [[localTarget], [incomingTarget]])
        #expect(Set(planner.plans.map(\.id)).count == 3)
        #expect(planner.archivedPlans.first?.id == archivedID)
        #expect(planner.archivedPlans.first?.archiveReceipt == receipt)
        let restored = try JSONDecoder().decode(PublicArchive.self, from: JSONEncoder().encode(merged))
        #expect(PublicBackupCodec.applying(backup, to: restored, mode: .merge) == restored)
        #expect(PublicBackupCodec.applying(backup, to: phone, mode: .merge) == merged)
    }

    @Test func twoDevicesExchangingMergedDefaultPlansConverge() throws {
        let first = try #require(PullTarget(agent: AgentID(1371), copy: .mindscape(0)))
        let second = try #require(PullTarget(agent: AgentID(1091), copy: .mindscape(0)))
        let a = PullPlanner(queue: [first])
        let b = PullPlanner(queue: [second])
        let ab = a.merging(b)
        let ba = b.merging(a)
        #expect(b.merging(ab).plans.map(\.namedTargets) == [[second], [first]])
        #expect(ab.merging(ba) == ab)
        #expect(ba.merging(ab) == ba)
    }

    enum PlanEdit: CaseIterable {
        case rename, addTarget, removeTarget, reorder, finish
    }

    @Test(arguments: PlanEdit.allCases)
    func mergingAnOlderBackupKeepsAPlansLastEdit(_ edit: PlanEdit) throws {
        let uid = StoreFixtures.uid
        let targets = try [1371, 1091].map { try #require(PullTarget(agent: AgentID($0), copy: .mindscape(0))) }
        let signature = try #require(PullTarget(agent: AgentID(1371), copy: .wEngine(refinement: 1)))
        let receipt = ArchivedPlanReceipt(completedAt: now, pullsSpent: 42, landedPity: 42,
                                          completedGoalsSummary: "Finished", finalCashbackProbability: 1)
        var planner = PullPlanner()
        let id = planner.createPlan(name: "Winter", goals: targets.map { .named($0) },
                                    at: Date(timeIntervalSince1970: 0)).id
        var phone = PublicArchive()
        phone.plans.update(for: uid) { $0 = planner }
        let backup = try PublicBackupCodec.decode(PublicBackupCodec.export(phone, exportedAt: now, timeZone: .gmt).data)
        switch edit {
        case .rename: planner.renamePlan(id, to: "Spring", at: now)
        case .addTarget: planner.add(signature)
        case .removeTarget: planner.remove(targets[0])
        case .reorder: planner.move(fromOffsets: [1], toOffset: 0)
        case .finish: planner.archivePlan(id: id, at: now, receipt: receipt)
        }
        phone.plans.update(for: uid) { $0 = planner }

        #expect(PublicBackupCodec.applying(backup, to: phone, mode: .merge).plans.planner(of: uid) == planner)
    }

    @Test func mergingABackupOfAFinishedPlanSelectsTheNextOne() throws {
        let uid = StoreFixtures.uid
        let receipt = ArchivedPlanReceipt(completedAt: now, pullsSpent: 42, landedPity: 42,
                                          completedGoalsSummary: "Finished", finalCashbackProbability: 1)
        var planner = PullPlanner()
        let finished = planner.createPlan(name: "Winter", at: now.addingTimeInterval(-60)).id
        let next = planner.createPlan(name: "Spring", select: false, at: now.addingTimeInterval(-60)).id
        var other = PublicArchive()
        other.plans.update(for: uid) { $0 = planner }
        let backup = try PublicBackupCodec.decode(PublicBackupCodec.export(other, exportedAt: now, timeZone: .gmt).data)
        planner.archivePlan(id: finished, at: now, receipt: receipt)
        planner.deletePlan(next)
        var phone = PublicArchive()
        phone.plans.update(for: uid) { $0 = planner }

        let merged = PublicBackupCodec.applying(backup, to: phone, mode: .merge).plans.planner(of: uid)
        #expect(merged.plans.map(\.id) == [finished, next])
        #expect(merged.archivedPlans.map(\.id) == [finished])
        #expect(merged.activePlan?.id == next)
    }

    @Test func aBackupNeverHoldsACookieEvenWithAFullVault() async throws {
        let storage = MemorySecretStorage()
        let vault = PublicKeychainVault(storage: storage)
        let markers = ["MARKER-LTOKEN-7F3A", "MARKER-LTMID-0B21", "MARKER-COOKIE-TOKEN-91C2", "MARKER-MID-55D1",
                       "MARKER-NAP-E4A0"]
        let jar = try #require(HoYoLABCookieJar(cookieHeader:
            "ltoken_v2=\(markers[0]); ltuid_v2=200000042; ltmid_v2=\(markers[1]); cookie_token_v2=\(markers[2]); "
            + "account_mid_v2=\(markers[3]); account_id_v2=200000042; e_nap_token=\(markers[4])"))
        let folder = TemporaryFolder()
        let store = try StationPublicStore(folder: folder.url)
        let full = try StoreFixtures.fullArchive()
        try await store.update { $0 = full }
        try await store.linkHoYoLAB(jar, roles: [StoreFixtures.role], selecting: StoreFixtures.uid, in: vault)
        let stored = String(decoding: storage.everything, as: UTF8.self)
        #expect(markers.allSatisfy(stored.contains))

        let file = try PublicBackupCodec.export(await store.archive, exportedAt: now, timeZone: StoreFixtures.eastern)
        #expect(String(decoding: file.data, as: UTF8.self).contains(#""linkedAccount" : "200000042""#))
        let cloud = MemoryCloudRecords()
        let sync = CloudKitAutoSyncCoordinator(store: store, cloud: CloudKitBackupAdapter(records: cloud))
        #expect(try await sync.sync() == .uploaded)
        let compressed = try #require(await cloud.stored?.value.payload)
        let payload = try (compressed as NSData).decompressed(using: .lzfse) as Data
        let files = [StationPublicStore.archiveFileName, PublicWidgetSnapshot.fileName, CloudKitAutoSyncCoordinator.baselineFileName]
        let persisted = try files.map { name in try #require(folder.bytes(name)) }
        for data in persisted + [file.data, payload] {
            let text = String(decoding: data, as: UTF8.self)
            #expect(markers.filter(text.contains).isEmpty)
            #expect(HoYoLABCookieJar.allowlist.filter(text.contains).isEmpty)
        }
        #expect((HoYoLABCookieJar.self as Any.Type) as? any Encodable.Type == nil)
        #expect((PublicProfile.self as Any.Type) as? any Encodable.Type != nil)
    }

    @Test func fastBuildsRosterCodecMatchesStandardEncoderByteForByteAndRoundTrips() throws {
        let uid = StoreFixtures.uid
        var archive = try StoreFixtures.fullArchive()
        let firstBuild = try StoreFixtures.weakerYixuan()
        let secondBuild = try GradingFixtures.build(1371)
        archive.roster.recordBuilds([firstBuild, secondBuild], for: uid, readAt: now, now: .distantFuture)
        if let hoyoBuild = AgentBuild(
            agentID: AgentID(1371), source: .hoyolab, level: 60, mindscape: 2,
            engine: secondBuild.engine, discs: secondBuild.discs,
            skills: secondBuild.skills, stats: secondBuild.stats
        ) {
            archive.roster.recordBuilds([hoyoBuild], for: uid, readAt: now.addingTimeInterval(60), now: .distantFuture)
        }
        archive.roster.setStarred(true, agent: AgentID(1371), for: uid)
        if let oldest = archive.builds.snapshots(of: AgentID(1371), for: uid).first {
            try archive.builds.pinBaseline(oldest, for: uid)
        }
        archive.pulls.merge(PullHistoryTests.pulls(.exclusive, from: 1, PullHistoryTests.filler(40)), for: uid)

        let fastArchiveBytes = try StoreFiles.encodeArchive(archive)
        let standardArchiveBytes = try StoreFiles.encoder().encode(archive)
        #expect(fastArchiveBytes == standardArchiveBytes)

        let decodedArchive = try #require(try StoreFiles.decodeArchive(fastArchiveBytes))
        #expect(decodedArchive == archive)

        struct ExpectedBackupEnvelope: Encodable {
            let format: String
            let schemaVersion: Int
            let exportedAt: Date
            let archive: PublicArchive
        }
        let backupFile = try PublicBackupCodec.export(archive, exportedAt: now, timeZone: .gmt)
        let standardBackupBytes = try StoreFiles.encoder().encode(
            ExpectedBackupEnvelope(format: PublicBackupCodec.contentTypeIdentifier,
                                   schemaVersion: PublicArchive.schemaVersion,
                                   exportedAt: now, archive: archive)
        )
        #expect(backupFile.data == standardBackupBytes)
        let decodedBackup = try PublicBackupCodec.decode(backupFile.data)
        #expect(decodedBackup.exportedAt == now)
        #expect(decodedBackup.archive == archive)

        let text = String(decoding: backupFile.data, as: UTF8.self)
        let duplicateKey = text.replacingOccurrences(of: #""level" : 60"#, with: #""level" : 60, "level" : 60"#)
        try #require(duplicateKey != text)
        #expect(try PublicBackupCodec.decode(Data(duplicateKey.utf8)).archive == archive)
    }
}
