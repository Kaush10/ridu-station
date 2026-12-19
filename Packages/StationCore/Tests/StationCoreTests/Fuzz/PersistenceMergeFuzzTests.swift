import Foundation
import Testing
@testable import StationCore

@Suite("Persistence, Backup & CloudKit Merge Fuzz")
struct PersistenceMergeFuzzTests {
    private static let now = StoreFixtures.now
    private static let uids: [GameUID] = [
        GameUID(rawValue: "1000000042")!,
        GameUID(rawValue: "1500000077")!,
        GameUID(rawValue: "1300000088")!,
    ]
    private static let roles: [GameRole] = [
        GameRole(uid: uids[0], region: .america, nickname: "Proxy US", level: 60),
        GameRole(uid: uids[1], region: .europe, nickname: "Proxy EU", level: 52),
        GameRole(uid: uids[2], region: .asia, nickname: "Proxy JP", level: 45),
    ]

    private static func randomArchive(rng: inout SplitMix64, sharedTimestamp: Date) throws -> PublicArchive {
        var archive = PublicArchive()
        let profileCount = 1 + rng.index(roles.count)
        for i in 0..<profileCount {
            let role = roles[i]
            let account: HoYoLABAccountID? = rng.index(2) == 0 ? StoreFixtures.account : nil
            archive.profiles.upsert(role, linkedAccount: account)
            let uid = role.uid

            // Today snapshots (some sharing timestamps, some distinct, active/inactive pass).
            let readCount = 1 + rng.index(4)
            for _ in 0..<readCount {
                let readAt = rng.index(3) == 0
                    ? sharedTimestamp
                    : now.addingTimeInterval(Double(rng.index(10 * 86_400)) - 5 * 86_400)
                let expiry: TodaySnapshot.InterKnotPass = rng.index(3) == 0
                    ? .inactive
                    : .active(expiresAt: readAt.addingTimeInterval(Double((1 + rng.index(60)) * 86_400)))
                let claimed: Bool? = [true, false, nil][rng.index(3)]
                let snap = TodaySnapshot(
                    uid: uid, readAt: readAt,
                    battery: BatteryReading(current: rng.index(241), max: 240,
                                            fullAt: readAt.addingTimeInterval(Double(rng.index(86_400))),
                                            provenance: .live(readAt: readAt)),
                    engagement: .init(current: rng.index(401), max: 400),
                    scratchCard: rng.index(2) == 0 ? .available : .scratched,
                    videoStore: [.closed, .running, .revenueReady, nil][rng.index(4)],
                    interKnotPass: expiry, riduWeekly: nil, lostVoidBounty: nil, memberCardClaimedToday: claimed
                )
                try archive.recordToday(snap)
            }

            // PlayActivity backfill.
            if rng.index(2) == 0 {
                var backfillDays: [GameDay: PlayActivityBackfill.Day] = [:]
                let baseDay = StoreFixtures.day("2026-11-01")
                for offset in 0..<10 where rng.index(2) == 0 {
                    backfillDays[baseDay.adding(days: offset)] = rng.index(2) == 0 ? .full : .partial
                }
                archive.activity.mergeBackfill(PlayActivityBackfill(days: backfillDays,
                                                                    completedVersion: rng.index(2) == 0 ? 4 : nil),
                                               for: uid)
            }

            // Endgame cycles (intentionally generating equal-readAt collisions across trials).
            let shiyuTime = rng.index(2) == 0 ? sharedTimestamp : now.addingTimeInterval(Double(rng.index(3600)))
            let shiyuScore = 15_000 + rng.index(15_000)
            let shiyu = ShiyuCycle(id: 62030 + rng.index(3), opens: StoreFixtures.currentShiyu.opens,
                                   closes: StoreFixtures.currentShiyu.closes,
                                   outcome: .cleared(rating: .s, frontier: 7, score: shiyuScore))
            archive.endgame.recordShiyuRead([shiyu], for: uid, readAt: shiyuTime)

            let assault = AssaultCycle(id: 1022 + rng.index(3), opens: StoreFixtures.currentAssault.opens,
                                       closes: StoreFixtures.currentAssault.closes,
                                       stars: rng.index(10), score: rng.index(30_000),
                                       runs: [.init(boss: "Boss \(rng.index(3))", stars: rng.index(4),
                                                    score: rng.index(10_000))])
            archive.endgame.recordAssaultRead([assault], for: uid, readAt: shiyuTime)
            if rng.index(2) == 0 {
                archive.endgame.acknowledgeAssaultBeat(boss: "Boss 0", stars: 1 + rng.index(3),
                                                       score: 1000 + rng.index(9000), isNewBest: true,
                                                       deltaScore: 500 + rng.index(1000), cycleID: assault.id, for: uid)
            }

            // Roster reads (with intentional equal-readAt collisions).
            let rosterTime = rng.index(2) == 0 ? sharedTimestamp : now.addingTimeInterval(Double(rng.index(3600)))
            let agentSummary = HoYoLABAgentSummary(id: AgentID(1091 + rng.index(3) * 10), name: "Agent-\(rng.index(10))",
                                                   level: 1 + rng.index(60), mindscape: rng.index(7), rarity: .s,
                                                   attribute: .ice, specialty: .anomaly)
            archive.roster.recordAgents([agentSummary], for: uid, readAt: rosterTime)
            archive.roster.recordBangboos([HoYoLABBangboo(id: 53001, name: "Boo-\(rng.index(5))", rarity: .a,
                                                          level: 60, rank: 1 + rng.index(5))],
                                          for: uid, readAt: rosterTime)
            archive.roster.recordStats(HoYoLABAccountStats(activeDays: 10 + rng.index(500), agentsOwned: 5 + rng.index(30),
                                                           bangboosOwned: 5 + rng.index(15), achievements: 100 + rng.index(500),
                                                           shiyuFrontiers: 7, reputation: "Lv. 60"),
                                       for: uid, readAt: rosterTime)
            archive.roster.setStarred(true, agent: AgentID(1091), for: uid)

            // Pulls and pity evidence (with equal-timestamp sync collisions).
            let basePullID: UInt64 = 1_760_000_000_000_000_000 + UInt64(i * 10_000)
            var pulls: [PullRecord] = []
            for _ in 0..<(1 + rng.index(12)) {
                let id = basePullID + UInt64(rng.index(30))
                let rarity: Rarity = rng.index(5) == 0 ? .s : .b
                pulls.append(StoreFixtures.pull(id, rarity == .s ? 1091 : 12001, rarity))
            }
            archive.pulls.merge(pulls, for: uid)
            let syncTime = rng.index(2) == 0 ? sharedTimestamp : now.addingTimeInterval(Double(rng.index(3600)))
            if let newest = archive.pulls.history(of: uid).records.last {
                let evidence = SignalSearchImporter.PityEvidence(newest: newest.id, sRank: newest.id,
                                                                 sRankItemID: newest.itemID, pullsSinceS: rng.index(5))
                archive.pulls.recordImport(for: uid, at: syncTime, pityEvidence: [.exclusive: evidence])
            }

            // Claims, hunt, redemptions, and presented engagement.
            archive.claims.setClaimed(true, eventID: "evt-\(rng.index(8))", for: uid)
            try archive.setNotoriousHuntClears(rng.index(4), for: uid, at: now)
            archive.claims.logRedemption(of: StoreFixtures.code("GIFT\(1000 + rng.index(5))"),
                                         answer: .redeemed, at: now, for: uid)
            try archive.recordEngagementPresented(rng.index(401), for: uid, at: now)
        }
        return archive
    }

    @Test func publicArchiveMergeSatisfiesIdempotencyAbsorptionAndZeroDataLoss() throws {
        var rng = SplitMix64(seed: 0xAE46_E001)

        for _ in 0..<30 {
            let sharedTS = Self.now.addingTimeInterval(Double(rng.index(10_000)))
            let a = try Self.randomArchive(rng: &rng, sharedTimestamp: sharedTS)
            let b = try Self.randomArchive(rng: &rng, sharedTimestamp: sharedTS)

            // Idempotency.
            #expect(a.merging(a) == a)
            #expect(b.merging(b) == b)

            let merged = a.merging(b)

            // Left and right absorption (required by PublicStoreMigration and CloudKit convergence).
            #expect(merged.merging(b) == merged)
            #expect(merged.merging(a) == merged)

            // Zero data loss across profiles, pulls, claims, redemptions, and endgame cycle IDs.
            let expectedUIDs = Set(a.profiles.all.map(\.uid)).union(b.profiles.all.map(\.uid))
            #expect(Set(merged.profiles.all.map(\.uid)) == expectedUIDs)
            for uid in expectedUIDs {
                let expectedPulls = Set(a.pulls.history(of: uid).records.map(\.id))
                    .union(b.pulls.history(of: uid).records.map(\.id))
                #expect(Set(merged.pulls.history(of: uid).records.map(\.id)) == expectedPulls)

                let expectedClaims = a.claims.claimedEventIDs(of: uid).union(b.claims.claimedEventIDs(of: uid))
                #expect(merged.claims.claimedEventIDs(of: uid) == expectedClaims)

                let expectedCodes = a.claims.settledCodes(of: uid).union(b.claims.settledCodes(of: uid))
                #expect(merged.claims.settledCodes(of: uid) == expectedCodes)

                let expectedShiyu = Set(a.endgame.shiyuCycles(of: uid).map(\.cycle.id))
                    .union(b.endgame.shiyuCycles(of: uid).map(\.cycle.id))
                #expect(Set(merged.endgame.shiyuCycles(of: uid).map(\.cycle.id)) == expectedShiyu)

                let expectedAssault = Set(a.endgame.assaultCycles(of: uid).map(\.cycle.id))
                    .union(b.endgame.assaultCycles(of: uid).map(\.cycle.id))
                #expect(Set(merged.endgame.assaultCycles(of: uid).map(\.cycle.id)) == expectedAssault)
            }

            // Round-trip through StoreFiles encoder/decoder.
            let encoded = try StoreFiles.encoder().encode(merged)
            #expect(try StoreFiles.decodeArchive(encoded) == merged)
        }
    }

    @Test func fastPathArchiveAndBackupCodecMatchJSONDecoderExactly() throws {
        var rng = SplitMix64(seed: 0xFA57_BA00)
        var archive = try StoreFixtures.fullArchive()

        // Create >4096 bytes of pull history including Unicode, JSON escape characters, and multiple UIDs.
        let specialNames = ["Miyabi", "星見雅", #"Quote"And\Slash"#, "Line1\nLine2", "Tab\tName", ""]
        var records: [PullRecord] = []
        for i in 0..<80 {
            let id = PullID(rawValue: 1_780_000_000_000_000_000 + UInt64(i))
            let name = specialNames[rng.index(specialNames.count)]
            records.append(PullRecord(id: id, channel: SignalChannel.allCases[i % 4],
                                      itemID: 1091, name: name, kind: .agent, rarity: .s,
                                      time: Self.now.addingTimeInterval(Double(i * 60))))
        }
        archive.pulls.merge(records, for: StoreFixtures.uid)
        archive.pulls.merge(Array(records.prefix(15)), for: StoreFixtures.otherUID)

        let archiveBytes = try StoreFiles.encoder().encode(archive)
        #expect(archiveBytes.count >= 4096)
        let fastArchive = try #require(try StoreFiles.decodeArchive(archiveBytes))
        let slowArchive = try StoreFiles.decoder().decode(PublicArchive.self, from: archiveBytes)
        #expect(fastArchive == archive && fastArchive == slowArchive)

        let backupFile = try PublicBackupCodec.export(archive, exportedAt: Self.now, timeZone: .gmt)
        #expect(backupFile.data.count >= 4096)
        let decodedBackup = try PublicBackupCodec.decode(backupFile.data)
        #expect(decodedBackup.archive == archive)

        // Adversarial corruptions on >= 4096-byte JSON must NOT be accepted by FastPullHistoriesParser.
        let backupText = String(decoding: backupFile.data, as: UTF8.self)
        let leadingZeroItem = backupText.replacingOccurrences(of: #""itemID" : 1091"#, with: #""itemID" : 01091"#)
        #expect(leadingZeroItem != backupText)
        #expect(throws: PublicBackupError.unreadable) {
            _ = try PublicBackupCodec.decode(Data(leadingZeroItem.utf8))
        }

        let doubleComma = backupText.replacingOccurrences(of: #""rarity" : "S""#, with: #""rarity" : "S","#)
        #expect(doubleComma != backupText)
        #expect(throws: PublicBackupError.unreadable) {
            _ = try PublicBackupCodec.decode(Data(doubleComma.utf8))
        }

        let unquotedKey = backupText.replacingOccurrences(of: #""itemID" : 1091"#, with: #"itemID : 1091"#)
        #expect(unquotedKey != backupText)
        #expect(throws: PublicBackupError.unreadable) {
            _ = try PublicBackupCodec.decode(Data(unquotedKey.utf8))
        }

        let extraField = backupText.replacingOccurrences(of: #""itemID" : 1091"#, with: #""itemID" : 1091,"extra":1"#)
        // Extra unknown field inside PullRecord falls back to JSONDecoder and succeeds cleanly.
        #expect(try PublicBackupCodec.decode(Data(extraField.utf8)).archive == archive)

        // Newer schema at envelope and nested archive level, plus schema 0 / -1.
        for newer in [2, 99, Int.max] {
            let env = Data(#"{"format":"com.kaush.stationpublic.archive","schemaVersion":\#(newer)}"#.utf8)
            #expect(throws: PublicBackupError.newerSchema(found: newer, supported: PublicArchive.schemaVersion)) {
                _ = try PublicBackupCodec.decode(env)
            }
            let nested = Data(#"{"format":"com.kaush.stationpublic.archive","schemaVersion":1,"exportedAt":0,"archive":{"schemaVersion":\#(newer)}}"#.utf8)
            #expect(throws: PublicBackupError.newerSchema(found: newer, supported: PublicArchive.schemaVersion)) {
                _ = try PublicBackupCodec.decode(nested)
            }
        }
        for badVersion in [0, -1, Int.min] {
            let data = Data(#"{"format":"com.kaush.stationpublic.archive","schemaVersion":\#(badVersion)}"#.utf8)
            #expect(throws: PublicBackupError.unreadable) {
                _ = try PublicBackupCodec.decode(data)
            }
        }
    }

    @Test func migrationSurvivesPreWave3LegacyArchivesEqualTimestampMergesAndCorruptSidecars() async throws {
        // 1. Pre-Wave-3 archive (EndgameArchive entries without firstReadAt) must migrate cleanly.
        let legacyV0 = TemporaryFolder()
        let sharedV0 = TemporaryFolder()
        var preWave3 = try StoreFixtures.fullArchive()
        preWave3.endgame.recordShiyuRead([StoreFixtures.currentShiyu], for: StoreFixtures.uid, readAt: Self.now)
        let encoded = try StoreFiles.encoder().encode(preWave3)
        let rawObj = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        var stripped = rawObj
        if let endgame = rawObj["endgame"] {
            stripped["endgame"] = EndgameArchiveTests.removingFirstReads(endgame)
        }
        let strippedData = try JSONSerialization.data(withJSONObject: stripped, options: .sortedKeys)
        try FileManager.default.createDirectory(at: legacyV0.url, withIntermediateDirectories: true)
        try strippedData.write(to: legacyV0.file(StationPublicStore.archiveFileName))
        // Corrupt widget & export ledger sidecars in legacy folder should be safely ignored.
        try Data("corrupt-widget".utf8).write(to: legacyV0.file(PublicWidgetSnapshot.fileName))
        try Data("{corrupt-ledger".utf8).write(to: legacyV0.file(DocumentExportBackupAdapter.ledgerFileName))

        let migratedV0 = try StationPublicStore(folder: sharedV0.url, migratingFrom: [legacyV0.url], now: { Self.now })
        #expect(migratedV0.opening == .loaded)
        #expect(await migratedV0.archive.endgame.shiyuCycles(of: StoreFixtures.uid).map(\.cycle.id).contains(62031))
        #expect(legacyV0.bytes(StationPublicStore.archiveFileName) == nil)

        // 2. Two legacy folders + existing shared folder with equal-readAt collisions across Endgame, Roster, Pulls.
        let legacyA = TemporaryFolder()
        let legacyB = TemporaryFolder()
        let shared = TemporaryFolder()
        var archA = StoreFixtures.archiveWithProfile()
        var archB = StoreFixtures.archiveWithProfile()
        var archShared = StoreFixtures.archiveWithProfile()

        archA.endgame.recordShiyuRead([StoreFixtures.shiyu(62031, opens: "2026-11-27T04:00:00-05:00",
                                                           closes: "2026-12-11T03:59:59-05:00",
                                                           outcome: .cleared(rating: .a, frontier: 7, score: 18_000))],
                                      for: StoreFixtures.uid, readAt: Self.now)
        archB.endgame.recordShiyuRead([StoreFixtures.shiyu(62031, opens: "2026-11-27T04:00:00-05:00",
                                                           closes: "2026-12-11T03:59:59-05:00",
                                                           outcome: .cleared(rating: .s, frontier: 7, score: 25_000))],
                                      for: StoreFixtures.uid, readAt: Self.now)
        archA.roster.recordStats(HoYoLABAccountStats(activeDays: 100, agentsOwned: 20, bangboosOwned: 10,
                                                     achievements: 200, shiyuFrontiers: 7, reputation: "Lv. 55"),
                                 for: StoreFixtures.uid, readAt: Self.now)
        archB.roster.recordStats(HoYoLABAccountStats(activeDays: 101, agentsOwned: 21, bangboosOwned: 10,
                                                     achievements: 205, shiyuFrontiers: 7, reputation: "Lv. 56"),
                                 for: StoreFixtures.uid, readAt: Self.now)
        archA.pulls.merge([StoreFixtures.pull(1_700_000_010)], for: StoreFixtures.uid)
        archB.pulls.merge([StoreFixtures.pull(1_700_000_020)], for: StoreFixtures.uid)
        archShared.pulls.merge([StoreFixtures.pull(1_700_000_030)], for: StoreFixtures.uid)

        let evA = SignalSearchImporter.PityEvidence(newest: PullID(rawValue: 1_700_000_010),
                                                    sRank: PullID(rawValue: 1_700_000_010),
                                                    sRankItemID: 1091, pullsSinceS: 0)
        let evB = SignalSearchImporter.PityEvidence(newest: PullID(rawValue: 1_700_000_020),
                                                    sRank: PullID(rawValue: 1_700_000_020),
                                                    sRankItemID: 1021, pullsSinceS: 1)
        archA.pulls.recordImport(for: StoreFixtures.uid, at: Self.now, pityEvidence: [.exclusive: evA])
        archB.pulls.recordImport(for: StoreFixtures.uid, at: Self.now, pityEvidence: [.exclusive: evB])

        try await StationPublicStore(folder: legacyA.url, now: { Self.now }).update { [archA] in $0 = archA }
        try await StationPublicStore(folder: legacyB.url, now: { Self.now }).update { [archB] in $0 = archB }
        try await StationPublicStore(folder: shared.url, now: { Self.now }).update { [archShared] in $0 = archShared }

        let combined = try StationPublicStore(folder: shared.url, migratingFrom: [legacyA.url, legacyB.url],
                                              now: { Self.now })
        let pulls = await combined.archive.pulls.history(of: StoreFixtures.uid).records.map(\.id.rawValue)
        #expect(pulls == [1_700_000_010, 1_700_000_020, 1_700_000_030])
        #expect(legacyA.bytes(StationPublicStore.archiveFileName) == nil)
        #expect(legacyB.bytes(StationPublicStore.archiveFileName) == nil)
    }

    @Test func cloudKitChaosSyncAccountSwitchingAndCorruptPayloadRecovery() async throws {
        var rng = SplitMix64(seed: 0xC10D_C4A0)
        let cloud = MemoryCloudRecords()
        let folderA = TemporaryFolder()
        let folderB = TemporaryFolder()
        let storeA = try StationPublicStore(folder: folderA.url, now: { Self.now })
        let storeB = try StationPublicStore(folder: folderB.url, now: { Self.now })
        let syncA = CloudKitAutoSyncCoordinator(store: storeA, cloud: CloudKitBackupAdapter(records: cloud),
                                                debounce: .zero, now: { Self.now })
        let syncB = CloudKitAutoSyncCoordinator(store: storeB, cloud: CloudKitBackupAdapter(records: cloud),
                                                debounce: .zero, now: { Self.now })

        // Seed initial state on account .first and sync both devices.
        try await storeA.update { archive in
            archive.profiles.upsert(StoreFixtures.role, linkedAccount: StoreFixtures.account)
            archive.pulls.merge([StoreFixtures.pull(1_710_000_001)], for: StoreFixtures.uid)
        }
        #expect(try await syncA.sync() == .uploaded)
        #expect(try await syncB.sync() == .downloaded)

        var expectedFirstPulls: Set<UInt64> = [1_710_000_001]
        var nextPullID: UInt64 = 1_710_000_002

        // 24 deterministic chaos steps: alternating edits on A & B, conflicts, transient faults,
        // unconfirmed Apple ID switches (must never leak!), and baseline corruption.
        for _ in 0..<24 {
            let action = rng.index(6)
            switch action {
            case 0: // Edit A and sync
                let id = nextPullID
                nextPullID += 1
                expectedFirstPulls.insert(id)
                try await storeA.update { _ = $0.pulls.merge([StoreFixtures.pull(id)], for: StoreFixtures.uid) }
                _ = try await syncA.sync()
            case 1: // Edit B and sync
                let id = nextPullID
                nextPullID += 1
                expectedFirstPulls.insert(id)
                try await storeB.update { _ = $0.pulls.merge([StoreFixtures.pull(id)], for: StoreFixtures.uid) }
                _ = try await syncB.sync()
            case 2: // Concurrent edits on both A and B, then both sync (triggers merge + conflict retry)
                let idA = nextPullID
                let idB = nextPullID + 1
                nextPullID += 2
                expectedFirstPulls.insert(idA)
                expectedFirstPulls.insert(idB)
                try await storeA.update { _ = $0.pulls.merge([StoreFixtures.pull(idA)], for: StoreFixtures.uid) }
                try await storeB.update { _ = $0.pulls.merge([StoreFixtures.pull(idB)], for: StoreFixtures.uid) }
                _ = try await syncA.sync()
                _ = try await syncB.sync()
            case 3: // Unconfirmed switch to .second: MUST reject and leave .second empty!
                await cloud.signIn(as: .second)
                await #expect(throws: BackupSyncError.accountChanged(to: .second)) {
                    _ = try await syncA.sync()
                }
                #expect(await cloud.stored(for: .second) == nil)
                await cloud.signIn(as: .first)
            case 4: // Transient network failure -> next sync recovers cleanly
                await cloud.failNext(.cloud(.networkUnavailable))
                await #expect(throws: BackupSyncError.cloud(.networkUnavailable)) {
                    _ = try await syncA.sync()
                }
                _ = try await syncA.sync()
            default: // Corrupt local baseline on B (preserving accountID) -> B safely merges without overwriting
                let badBaseline = Data(#"{"accountID":"_first-person","archive":{"schemaVersion":99}}"#.utf8)
                try badBaseline.write(to: folderB.file(CloudKitAutoSyncCoordinator.baselineFileName))
                _ = try await syncB.sync()
            }
        }

        // Final convergence: both devices sync and match expectedFirstPulls with zero loss.
        _ = try await syncA.sync()
        _ = try await syncB.sync()
        _ = try await syncA.sync()
        let pullsA = Set(await storeA.archive.pulls.history(of: StoreFixtures.uid).records.map(\.id.rawValue))
        let pullsB = Set(await storeB.archive.pulls.history(of: StoreFixtures.uid).records.map(\.id.rawValue))
        #expect(pullsA == expectedFirstPulls)
        #expect(pullsB == expectedFirstPulls)
        #expect(await cloud.stored(for: .second) == nil)

        // Corrupt remote LZFSE payload or digest mismatch throws .unreadableBackup(.unreadable).
        let stored = try #require(await cloud.stored(for: .first))
        let badPayload = CloudBackupRecord(header: stored.value.header, payload: Data([0x00, 0xFF, 0xAA, 0x55]))
        #expect(throws: BackupSyncError.unreadableBackup(.unreadable)) {
            _ = try badPayload.backup()
        }
        let badDigest = CloudBackupRecord(
            header: CloudBackupHeader(fileName: stored.value.header.fileName, exportedAt: Self.now,
                                      digest: CloudBackupDigest(rawValue: String(repeating: "0", count: 64))),
            payload: stored.value.payload
        )
        #expect(throws: BackupSyncError.unreadableBackup(.unreadable)) {
            _ = try badDigest.backup()
        }
    }

    @Test func playActivityMembershipAndWidgetSnapshotEdgeFuzz() throws {
        var rng = SplitMix64(seed: 0x01D6_E700)
        let uid = StoreFixtures.uid
        let clock = ServerRegion.america.clock
        let startDay = StoreFixtures.day("2026-10-01")

        // PlayActivityMatrix edge meters, inverted range, and summary invariants.
        var matrixA = PlayActivityMatrix()
        var matrixB = PlayActivityMatrix()
        for _ in 0..<150 {
            let day = startDay.adding(days: rng.index(90))
            let instant = clock.start(of: day).addingTimeInterval(Double(rng.index(86_400)))
            let current = [-10, 0, 1, 200, 400, 999][rng.index(6)]
            let maxVal = [0, 400][rng.index(2)]
            let snap = StoreFixtures.today(uid, engagement: current, of: maxVal, at: instant)
            if rng.index(2) == 0 {
                matrixA.record(snap, clock: clock)
            } else {
                matrixB.record(snap, clock: clock)
            }
        }
        #expect(matrixA.cells(of: uid, from: startDay.adding(days: 5), through: startDay).isEmpty)
        let mergedMatrix = matrixA.merging(matrixB)
        #expect(mergedMatrix == matrixB.merging(matrixA))
        #expect(mergedMatrix.merging(matrixB) == mergedMatrix)
        let summary = mergedMatrix.summary(of: uid, from: startDay, through: startDay.adding(days: 89))
        #expect(summary.days == 90)
        #expect(summary.observedDays + summary.unobservedDays == summary.days)
        #expect(summary.dailiesCompleteDays <= summary.activeDays)
        #expect(summary.activeDays <= summary.observedDays)
        #expect(summary.currentStreak <= summary.longestStreak)
        #expect(summary.longestStreak <= summary.activeDays)

        // PublicWidgetSnapshot edge cases: long emoji/CJK boss names, "???", auth/pause matrix, corrupt decode.
        let longBoss = String(repeating: "🔥Boss", count: 20)
        let mysteryRun = AssaultCycle.Run(boss: "??? Unknown", stars: 3, score: 5000)
        let longRun = AssaultCycle.Run(boss: longBoss, stars: 3, score: 8000)
        let emptyRun = AssaultCycle.Run(boss: "", stars: 0, score: 0)
        #expect(PublicWidgetSnapshot.Trial(mysteryRun).name == nil)
        #expect(PublicWidgetSnapshot.Trial(emptyRun).name == nil)
        #expect(PublicWidgetSnapshot.Trial(longRun).name?.count == 48)

        let archive = try StoreFixtures.fullArchive()
        let unauthed = PublicWidgetSnapshot(archive: archive, facts: PublicWidgetFacts(
            feed: nil, checkIn: .init(uid: uid, gameDay: StoreFixtures.day("2026-12-04"), signed: true),
            gate: .open, authenticatedUIDs: []
        ))
        #expect(unauthed.selected?.linked == false)
        #expect(unauthed.checkIn == nil) // unlinked profile cannot keep check-in lamp
        #expect(unauthed.readStatus(of: try #require(unauthed.selected)) == .estimate(lastRead: Self.now))

        let pausedOther = PublicWidgetSnapshot(archive: archive, facts: PublicWidgetFacts(
            feed: nil, checkIn: nil, gate: .open, pausedUIDs: [uid]
        ))
        #expect(pausedOther.readStatus(of: try #require(pausedOther.selected)) == .estimate(lastRead: Self.now))

        // Corrupt widget snapshot bytes fail decode cleanly.
        let encodedWidget = try unauthed.encoded()
        for damaged in rng.truncated(encodedWidget) + [Data([0xFF]), Data("[]".utf8)] {
            #expect(throws: (any Error).self) {
                _ = try PublicWidgetSnapshot.decode(damaged)
            }
        }
    }
}
