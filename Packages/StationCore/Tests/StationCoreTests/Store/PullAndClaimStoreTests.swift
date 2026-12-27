import Foundation
import Testing
@testable import StationCore

struct PullStoreTests {
    let uid = StoreFixtures.uid

    @Test func simultaneousSyncsKeepVerifiedGuaranteesOnSeparateChannels() {
        func sync(_ record: PullRecord) -> PullHistoryStore {
            var store = PullHistoryStore()
            store.merge([record], for: uid)
            store.recordImport(for: uid, at: StoreFixtures.now, pityEvidence: [
                record.channel: .init(newest: record.id, sRank: record.id, sRankItemID: record.itemID, pullsSinceS: 0),
            ])
            return store
        }
        let exclusive = sync(StoreFixtures.pull(1, 1021, .s))
        let engine = sync(StoreFixtures.pull(2, 14102, .s, on: .wEngine))
        let merged = exclusive.merging(engine)
        let pool = StandardPool(agents: [AgentID(1021)], wEngines: [14102])
        #expect(merged == engine.merging(exclusive))
        #expect(merged.verifiedPity(on: .wEngine, for: uid, standardPool: pool) == GachaPity(pulls: 0, guaranteed: true))
    }

    @Test func aBackupCannotVerifyAnImpossibleOpenStreak() throws {
        var archive = PublicArchive()
        let pulls = PullHistoryTests.pulls(.wEngine, from: 1, [(14102, .s)] + PullHistoryTests.filler(80))
        archive.pulls.merge(pulls, for: uid)
        archive.pulls.recordImport(for: uid, at: StoreFixtures.now, pityEvidence: [
            .wEngine: .init(newest: pulls[80].id, sRank: pulls[0].id, sRankItemID: 14102, pullsSinceS: 80),
        ])
        let file = try PublicBackupCodec.export(archive, exportedAt: StoreFixtures.now, timeZone: .gmt)
        let restored = try PublicBackupCodec.decode(file.data).archive.pulls
        #expect(restored.verifiedPity(on: .wEngine, for: uid, standardPool: .init(agents: [], wEngines: [14102])) == nil)
    }

    @Test func importsMergeByPullIDAndRepeatingAnImportAddsNothing() {
        var store = PullHistoryStore()
        let first = [StoreFixtures.pull(1_700_000_001), StoreFixtures.pull(1_700_000_002)]
        let second = [StoreFixtures.pull(1_700_000_002), StoreFixtures.pull(1_700_000_003, 1091, .s)]

        let added = [store.merge(first, for: uid), store.merge(second, for: uid)]
        let settled = store
        let repeated = store.merge(first + second, for: uid)
        #expect(added == [2, 1])
        #expect(repeated == 0)
        #expect(store == settled)

        let history = store.history(of: uid)
        #expect(history.records.map(\.id.rawValue) == [1_700_000_001, 1_700_000_002, 1_700_000_003])
        #expect(history.summary(of: .exclusive, standardPool: []).pullsPerS == [3])
        #expect(store.history(of: StoreFixtures.otherUID).isEmpty)
    }

    @Test func eachUIDKeepsItsOwnPlannerAndMergingKeepsTheLocalOne() throws {
        let wallet = try #require(PullWallet(polychromes: 12_480, encryptedMasterTapes: 6))
        var phone = PullPlanStore()
        phone.update(for: uid) { $0.setWallet(wallet, at: StoreFixtures.now) }
        var backup = PullPlanStore()
        backup.update(for: uid) { $0.setWallet(.empty, at: StoreFixtures.now) }
        backup.update(for: StoreFixtures.otherUID) { $0.income = .interKnotPass }

        let merged = phone.merging(backup)
        #expect(merged.planner(of: uid).wallet?.limitedPulls == 84)
        #expect(merged.planner(of: StoreFixtures.otherUID).income == .interKnotPass)
        #expect(merged.planner(of: GameUID(rawValue: "1500000001")!) == PullPlanner())
        #expect(merged.merging(backup) == merged)
    }

    /// Merge keeps current data and adds what's new: a balance this phone never set comes from the other copy.
    @Test func mergingAddsABalancePityAndHorizonThisPhoneNeverSet() throws {
        let wallet = try #require(PullWallet(polychromes: 12_480, encryptedMasterTapes: 6))
        let saved = GachaPity(pulls: 62, guaranteed: true)
        let current = GachaPity(pulls: 9, guaranteed: false)
        var backup = PullPlanStore()
        backup.update(for: uid) {
            $0.setWallet(wallet, at: StoreFixtures.now)
            $0.setPity(saved, on: .exclusive, at: StoreFixtures.now)
            $0.setPity(saved, on: .wEngine, at: StoreFixtures.now)
            $0.horizon = StoreFixtures.day("2026-12-31")
        }
        var phone = PullPlanStore()
        phone.update(for: uid) {
            $0.createPlan(name: "New phone", at: StoreFixtures.now)
            $0.setPity(current, on: .wEngine, at: StoreFixtures.now)
        }

        let merged = phone.merging(backup)
        let planner = merged.planner(of: uid)
        #expect(planner.wallet == wallet)
        #expect(planner.walletSetAt == StoreFixtures.now)
        #expect(planner.pity(on: .exclusive) == saved)
        #expect(planner.pity(on: .wEngine) == current)
        #expect(planner.horizon == GameDay("2026-12-31"))
        #expect(planner.plans.map(\.name) == ["New phone"])
        #expect(merged.planner(of: StoreFixtures.otherUID) == PullPlanner())
        #expect(merged.merging(backup) == merged)
    }

    @Test func guestPlannerPersistsAndHandsOffWithoutOverwritingExistingUID() throws {
        let guestWallet = try #require(PullWallet(polychromes: 9_600, encryptedMasterTapes: 10))
        let existingWallet = try #require(PullWallet(polychromes: 3_200, encryptedMasterTapes: 2))
        var store = PullPlanStore()
        store.update(for: nil) {
            $0.setWallet(guestWallet, at: StoreFixtures.now)
            $0.income = .interKnotPass
        }

        let encoded = try StoreFiles.encoder().encode(store)
        var decoded = try StoreFiles.decoder().decode(PullPlanStore.self, from: encoded)
        #expect(decoded.planner(of: nil).wallet?.limitedPulls == 70)
        #expect(decoded.planner(of: nil).income == .interKnotPass)

        decoded.absorbGuest(into: uid)
        #expect(decoded.planner(of: uid).wallet?.limitedPulls == 70)
        #expect(decoded.planner(of: uid).income == .interKnotPass)
        #expect(decoded.planner(of: nil) == PullPlanner())

        var guarded = PullPlanStore()
        guarded.update(for: uid) { $0.setWallet(existingWallet, at: StoreFixtures.now) }
        guarded.update(for: nil) { $0.setWallet(guestWallet, at: StoreFixtures.now) }
        guarded.absorbGuest(into: uid)
        #expect(guarded.planner(of: uid).wallet?.limitedPulls == 22)
        #expect(guarded.planner(of: nil) == PullPlanner())

        let legacy = try StoreFiles.decoder().decode(PullPlanStore.self, from: Data(#"{"plans":{}}"#.utf8))
        #expect(legacy.planner(of: nil) == PullPlanner())
    }
}

struct EventClaimStoreTests {
    let uid = StoreFixtures.uid
    let clock = ServerRegion.america.clock
    let visitor = "Special Visitor@2026-12-02T11:00:00"

    @Test func claimsAreSetsPerUID() {
        var claims = EventClaimStore()
        claims.setClaimed(true, eventID: visitor, for: uid)
        claims.setClaimed(true, eventID: visitor, for: uid)
        claims.setClaimed(true, eventID: "Lost in a Theatrical Dream@2026-12-02T11:00:00", for: uid)
        claims.setClaimed(false, eventID: "Lost in a Theatrical Dream@2026-12-02T11:00:00", for: uid)
        claims.setClaimed(false, eventID: visitor, for: StoreFixtures.otherUID)

        #expect(claims.claimedEventIDs(of: uid) == [visitor])
        #expect(claims.claimedEventIDs(of: StoreFixtures.otherUID).isEmpty)
        let event = StoreFixtures.event(visitor, kind: .login, start: "2026-12-02T11:00:00-05:00",
                                        end: "2027-02-24T05:59:59-05:00")
        #expect(claims.isClaimed(event, by: uid))
        #expect(!claims.isClaimed(event, by: StoreFixtures.otherUID))
    }

    @Test func notoriousHuntClearsAreSetForTheWeekAndRollOverAtTheReset() throws {
        var claims = EventClaimStore()
        #expect(claims.notoriousHunt(of: uid, at: StoreFixtures.now, clock: clock).clears == 0)
        try claims.setNotoriousHuntClears(3, for: uid, at: StoreFixtures.now, clock: clock)
        try claims.setNotoriousHuntClears(3, for: uid, at: StoreFixtures.now, clock: clock)

        #expect(claims.notoriousHunt(of: uid, at: StoreFixtures.now, clock: clock).clears == 3)
        let sundayNight = StoreFixtures.time("2026-12-07T03:59:00-05:00")
        let mondayReset = StoreFixtures.time("2026-12-07T04:00:00-05:00")
        #expect(claims.notoriousHunt(of: uid, at: sundayNight, clock: clock).clears == 3)
        #expect(claims.notoriousHunt(of: uid, at: mondayReset, clock: clock).clears == 0)
        #expect(throws: PublicArchiveError.huntClearsOutOfRange(4)) {
            try claims.setNotoriousHuntClears(4, for: uid, at: StoreFixtures.now, clock: clock)
        }
    }

    @Test func theCodesLogKeepsOnlySettledAnswersOnce() {
        var claims = EventClaimStore()
        let gift = StoreFixtures.code("ZZZ34GIFT")
        let late = StoreFixtures.code("OLDCODE1")
        let logged = [
            claims.logRedemption(of: gift, answer: .redeemed, at: StoreFixtures.now, for: uid),
            claims.logRedemption(of: gift, answer: .redeemed, at: StoreFixtures.now, for: uid),
            claims.logRedemption(of: late, answer: .rateLimited(until: StoreFixtures.now), at: StoreFixtures.now, for: uid),
            claims.logRedemption(of: late, answer: .failed(.offline), at: StoreFixtures.now, for: uid),
            claims.logRedemption(of: late, answer: .expired, at: StoreFixtures.now.addingTimeInterval(5), for: uid),
        ]
        #expect(logged == [true, true, false, false, true])

        #expect(claims.redemptions(of: uid).map(\.outcome) == [.redeemed, .expired])
        #expect(claims.settledCodes(of: uid) == [gift, late])
        #expect(claims.redemptions(of: StoreFixtures.otherUID).isEmpty)
    }

    @Test func mergingUnionsClaimsAndCodesAndKeepsTheFurthestHunt() throws {
        var phone = EventClaimStore()
        phone.setClaimed(true, eventID: visitor, for: uid)
        try phone.setNotoriousHuntClears(1, for: uid, at: StoreFixtures.now, clock: clock)
        var backup = EventClaimStore()
        backup.setClaimed(true, eventID: "Lost in a Theatrical Dream@2026-12-02T11:00:00", for: uid)
        try backup.setNotoriousHuntClears(2, for: uid, at: StoreFixtures.now, clock: clock)
        backup.logRedemption(of: StoreFixtures.code("ZZZ34GIFT"), answer: .alreadyRedeemed, at: StoreFixtures.now, for: uid)

        let merged = phone.merging(backup)
        #expect(merged.claimedEventIDs(of: uid).count == 2)
        #expect(merged.notoriousHunt(of: uid, at: StoreFixtures.now, clock: clock).clears == 2)
        #expect(merged.redemptions(of: uid).map(\.outcome) == [.alreadyRedeemed])
        #expect(merged.merging(backup) == merged)

        var lastWeek = EventClaimStore()
        try lastWeek.setNotoriousHuntClears(3, for: uid, at: StoreFixtures.time("2026-11-27T12:00:00-05:00"), clock: clock)
        #expect(phone.merging(lastWeek).notoriousHunt(of: uid, at: StoreFixtures.now, clock: clock).clears == 1)
    }

    @Test func guestClaimsPersistAndMergeIntoFirstUID() throws {
        var claims = EventClaimStore()
        let second = "Lost in a Theatrical Dream@2026-12-02T11:00:00"
        claims.setClaimed(true, eventID: visitor, for: nil)
        claims.setClaimed(true, eventID: second, for: nil)
        claims.setClaimed(false, eventID: second, for: nil)

        let data = try StoreFiles.encoder().encode(claims)
        var decoded = try StoreFiles.decoder().decode(EventClaimStore.self, from: data)
        #expect(decoded.claimedEventIDs(of: nil) == [visitor])

        decoded.setClaimed(true, eventID: second, for: uid)
        decoded.absorbGuest(into: uid)
        #expect(decoded.claimedEventIDs(of: uid) == [visitor, second])
        #expect(decoded.claimedEventIDs(of: nil).isEmpty)

        let legacy = try StoreFiles.decoder().decode(EventClaimStore.self, from: Data(#"{"byUID":{}}"#.utf8))
        #expect(legacy.claimedEventIDs(of: nil).isEmpty)
    }
}
