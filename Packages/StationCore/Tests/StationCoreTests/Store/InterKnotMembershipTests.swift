import Foundation
import Testing
@testable import StationCore

struct InterKnotMembershipTests {
    private let uid = StoreFixtures.uid
    private let clock = ServerRegion.america.clock

    @Test(arguments: [
        (ServerRegion.america, "2026-12-01T09:00:00Z"),
        (.europe, "2026-12-01T03:00:00Z"),
        (.asia, "2026-11-30T20:00:00Z"),
        (.twHKMO, "2026-11-30T20:00:00Z"),
    ])
    func claimsAndEngagementUseTheProfileReset(region: ServerRegion, resetUTC: String) throws {
        let reset = StoreFixtures.time(resetUTC)
        let before = reset.addingTimeInterval(-60)
        let expiry = reset.addingTimeInterval(86_400)
        let role = GameRole(uid: uid, region: region, nickname: "Proxy", level: 60)
        var archive = PublicArchive()
        archive.profiles.upsert(role, linkedAccount: nil)
        let claimed = snapshot(at: before, expiresAt: expiry, claimed: true)
        try archive.recordToday(claimed)
        try archive.recordEngagementPresented(400, for: uid, at: before)

        #expect(archive.interKnotPassProjection(for: uid, at: before)?.polychromesToCome == 90)
        #expect(archive.engagementLastPresented(for: uid, at: before) == 400)
        #expect(archive.engagementLastPresented(for: uid, at: reset) == 0)
        let waiting = try #require(archive.interKnotPassProjection(for: uid, at: reset))
        #expect(waiting.today == GameDay("2026-12-01"))
        #expect(waiting.claimToday == .unverified)
        #expect(waiting.polychromesToCome == 90)
        #expect(waiting.isLastDay)
        #expect(waiting.barStrip.last?.state == .waiting)
        #expect(!waiting.showsWaitingClock)
        #expect(waiting.lifetimeCounts.waiting == 1)
        #expect(waiting.lifetimeCounts.unverified == 1)

        try archive.recordToday(snapshot(at: reset, expiresAt: expiry, claimed: false))
        let unclaimed = try #require(archive.interKnotPassProjection(for: uid, at: reset))
        #expect(unclaimed.claimToday == .unclaimed)
        #expect(unclaimed.showsWaitingClock)
        #expect(unclaimed.lifetimeCounts.missed == 0)
        #expect(unclaimed.lifetimeCounts.unverified == 0)
        #expect(archive.membership.claim(for: uid, on: StoreFixtures.day("2026-11-30")) == .claimed)
        #expect(archive.membership.claim(for: uid, on: StoreFixtures.day("2026-12-01")) == .unclaimed)
        #expect(archive.membership.firstObservedDay(for: uid, clock: region.clock) == GameDay("2026-11-30"))
    }

    @Test(arguments: [
        ("2026-03-08T17:59:59+09:00", "2026-03-08T05:00:00-04:00", "2026-03-07", "2026-03-08"),
        ("2026-11-01T17:59:59+09:00", "2026-11-01T04:00:00-05:00", "2026-10-31", "2026-11-01"),
    ])
    func claimDaysSurviveDSTAndTimeZoneChanges(
        beforeTime: String, resetTime: String, previousDay: String, newDay: String
    ) async throws {
        let before = StoreFixtures.time(beforeTime)
        let reset = StoreFixtures.time(resetTime)
        let expiry = reset.addingTimeInterval(86_400)
        let claimed = snapshot(at: before, expiresAt: expiry, claimed: true)
        let waiting = snapshot(at: reset, expiresAt: expiry, claimed: false)
        let role = StoreFixtures.role
        let folder = TemporaryFolder()
        let store = try StationPublicStore(folder: folder.url)
        try await store.update { archive throws(PublicArchiveError) in
            archive.profiles.upsert(role, linkedAccount: nil)
            try archive.recordToday(claimed)
            try archive.recordToday(waiting)
        }

        let reopened = try StationPublicStore(folder: folder.url)
        let archive = await reopened.archive
        #expect(archive.membership.claim(for: uid, on: StoreFixtures.day(previousDay)) == .claimed)
        #expect(archive.membership.claim(for: uid, on: StoreFixtures.day(newDay)) == .unclaimed)
        #expect(archive.interKnotPassProjection(for: uid, at: reset)?.claimToday == .unclaimed)
    }

    @Test func projectsTheCurrentBlockAndKeepsMissingEvidenceDistinct() throws {
        var archive = StoreFixtures.archiveWithProfile()
        let now = StoreFixtures.now
        let today = StoreFixtures.day("2026-12-04")
        let expiry = StoreFixtures.time("2027-01-21T20:00:00-05:00")

        archive.activity.mergeBackfill(.init(days: [StoreFixtures.day("2026-07-09"): .partial],
                                             completedVersion: nil), for: uid)
        try archive.recordToday(snapshot(at: clock.start(of: StoreFixtures.day("2026-11-28")), expiresAt: expiry, claimed: false))
        try archive.recordToday(snapshot(at: clock.start(of: StoreFixtures.day("2026-11-29")), expiresAt: expiry, claimed: true))
        try archive.recordToday(snapshot(at: clock.start(of: StoreFixtures.day("2026-12-01")), expiresAt: expiry, claimed: nil))
        try archive.recordToday(snapshot(at: now, expiresAt: expiry, claimed: true))
        try archive.recordToday(snapshot(at: now.addingTimeInterval(60), expiresAt: expiry, claimed: nil))

        let projection = try #require(archive.interKnotPassProjection(for: uid, at: now.addingTimeInterval(60)))
        #expect(archive.activity.firstObservedDay(of: uid) == GameDay("2026-07-09"))
        #expect(projection.firstObservedDay == GameDay("2026-11-28"))
        #expect(projection.firstBlockDay == GameDay("2026-11-23"))
        #expect(projection.lastBlockDay == GameDay("2026-12-22"))
        #expect(projection.dayInBlock == 12)
        #expect(projection.queuedDays == 30)
        #expect(projection.barStrip.count == 30)
        #expect(projection.barStrip[0].state == .unobserved)
        #expect(projection.barStrip[5].state == .missed)
        #expect(projection.barStrip[6].state == .claimed)
        #expect(projection.barStrip[7].state == .unobserved)
        #expect(projection.barStrip[8].state == .unobserved)
        #expect(archive.membership.claim(for: uid, on: StoreFixtures.day("2026-12-01")) == .unverified)
        #expect(projection.barStrip[11].day == today)
        #expect(projection.barStrip[11].state == .claimed)
        #expect(projection.barStrip[12].state == .toCome)
        #expect(projection.calendarWeeks.count == 5)
        #expect(projection.calendarWeeks.last?.last?.state == .outside)
        #expect(projection.totalCollectedPolychromes == 180)
        #expect(projection.worthPulls == 1)
        #expect(projection.blockCollectedPolychromes == 180)
        #expect(projection.polychromesToCome == 4_320)
        // Past: 1 claimed, 1 missed, 1 unverified; today claimed counts too.
        #expect(projection.claimedPercent == 50)
        #expect(projection.blockCounts.claimed == 2)
        #expect(projection.lifetimeCounts.missed == 1)
        #expect(projection.lifetimeCounts.unverified == 1)
        #expect(projection.lifetimeCounts.waiting == 0)
    }

    @Test func lastDayStillProjectsUntilAnIntradayExpiry() throws {
        var archive = StoreFixtures.archiveWithProfile()
        let now = StoreFixtures.now
        let expiry = now.addingTimeInterval(60)
        try archive.recordToday(snapshot(at: now, expiresAt: expiry, claimed: false))
        let projection = try #require(archive.interKnotPassProjection(for: uid, at: now))
        #expect(projection.isLastDay)
        #expect(projection.dayInBlock == 30)
        #expect(projection.barStrip.last?.state == .waiting)
        #expect(projection.showsWaitingClock)
        #expect(projection.polychromesToCome == 90)
        #expect(archive.interKnotPassProjection(for: uid, at: expiry) == nil)
        try archive.recordToday(snapshot(at: expiry, expiresAt: nil, claimed: false))
        #expect(archive.interKnotPassProjection(for: uid, at: expiry) == nil)
    }

    /// Every game day from now until expiry pays once, so the count and the last day follow the server reset rather than
    /// how many whole 24 hours are left. The pass here ends Dec 22 at 20:00, and Dec 22 still pays.
    @Test(arguments: [
        ("2026-12-04T09:41:00-05:00", 18, false),
        ("2026-12-04T21:00:00-05:00", 18, false),
        ("2026-12-05T03:59:59-05:00", 18, false),
        ("2026-12-05T04:00:00-05:00", 17, false),
        ("2026-12-21T21:00:00-05:00", 1, false),
        ("2026-12-22T03:59:59-05:00", 1, false),
        ("2026-12-22T04:00:00-05:00", 0, true),
        ("2026-12-22T19:59:59-05:00", 0, true),
    ])
    func toComeCountsTheRemainingClaimDays(at time: String, laterDays: Int, isLastDay: Bool) throws {
        let now = StoreFixtures.time(time)
        let expiry = StoreFixtures.time("2026-12-22T20:00:00-05:00")
        for claimed in [true, false, nil] as [Bool?] {
            var archive = StoreFixtures.archiveWithProfile()
            try archive.recordToday(snapshot(at: now, expiresAt: expiry, claimed: claimed))
            let projection = try #require(archive.interKnotPassProjection(for: uid, at: now))
            #expect(projection.polychromesToCome == 90 * (laterDays + (claimed == true ? 0 : 1)))
            #expect(projection.isLastDay == isLastDay)
            #expect(projection.barStrip.count { $0.state == .toCome } == laterDays)
        }
    }

    /// HoYoLAB sends whole seconds left and the read is stamped when the answer arrives, so a pass that ends at the
    /// reset reads as ending a moment either side of it. Both must name the same last claim day.
    @Test(arguments: [-0.9, 0, 0.4, 2.5, 30])
    func aPassEndingAtTheResetKeepsOneLastClaimDay(_ drift: Double) throws {
        let reset = StoreFixtures.time("2026-12-22T04:00:00-05:00")
        let now = StoreFixtures.now
        var archive = StoreFixtures.archiveWithProfile()
        try archive.recordToday(snapshot(at: now, expiresAt: reset.addingTimeInterval(drift), claimed: true))
        let projection = try #require(archive.interKnotPassProjection(for: uid, at: now))
        #expect(projection.lastBlockDay == GameDay("2026-12-21"))
        #expect(projection.polychromesToCome == 17 * 90)

        let lastMoment = try #require(archive.interKnotPassProjection(for: uid, at: reset.addingTimeInterval(-1)))
        #expect(lastMoment.isLastDay)
        #expect(lastMoment.polychromesToCome == 90)
        if drift > 0 {
            let afterReset = try #require(archive.interKnotPassProjection(for: uid, at: reset))
            #expect(afterReset.dayInBlock == 30)
            #expect(afterReset.polychromesToCome == 90)
        }
    }

    @Test func mergesRenewalEvidenceAndDeduplicatesRepeatedAndStaleReads() throws {
        let now = StoreFixtures.now
        let oldExpiry = StoreFixtures.time("2026-12-22T09:00:00Z")
        let extended = oldExpiry.addingTimeInterval(30 * 86_400)
        let stacked = extended.addingTimeInterval(30 * 86_400)
        var phone = StoreFixtures.archiveWithProfile()
        var backup = StoreFixtures.archiveWithProfile()
        try phone.recordToday(snapshot(at: now, expiresAt: oldExpiry, claimed: true))
        try phone.recordToday(snapshot(at: now.addingTimeInterval(60), expiresAt: extended, claimed: false))
        try phone.recordToday(snapshot(at: now.addingTimeInterval(120), expiresAt: extended, claimed: nil))
        try backup.recordToday(snapshot(at: now.addingTimeInterval(90), expiresAt: extended, claimed: nil))
        try backup.recordToday(snapshot(at: now.addingTimeInterval(180), expiresAt: oldExpiry, claimed: false))
        try backup.recordToday(snapshot(at: now.addingTimeInterval(240), expiresAt: stacked, claimed: false))
        try phone.recordToday(snapshot(at: now.addingTimeInterval(-60), expiresAt: oldExpiry, claimed: false))

        let merged = phone.merging(backup)
        let renewals = merged.membership.renewals(for: uid, clock: clock)
        #expect(renewals.map(\.addedDays) == [30, 30])
        #expect(renewals.map(\.lastClaimDay) == [GameDay("2027-01-20"), GameDay("2027-02-19")])
        #expect(merged.membership.claim(for: uid, on: StoreFixtures.day("2026-12-04")) == .claimed)
        #expect(merged.membership == backup.merging(phone).membership)
        #expect(merged.membership == merged.merging(backup).membership)
    }

    @Test(arguments: [24, 25, 60])
    func renewalRequiresAThresholdOfTwentyFiveAddedDays(_ days: Int) throws {
        let now = StoreFixtures.now
        let expiry = StoreFixtures.time("2026-12-22T09:00:00Z")
        var archive = StoreFixtures.archiveWithProfile()
        try archive.recordToday(snapshot(at: now, expiresAt: expiry, claimed: nil))
        #expect(archive.membership.renewals(for: uid, clock: clock).isEmpty)
        try archive.recordToday(snapshot(at: now.addingTimeInterval(60),
                                         expiresAt: expiry.addingTimeInterval(Double(days * 86_400)), claimed: nil))
        #expect(archive.membership.renewals(for: uid, clock: clock).map(\.addedDays) == (days >= 25 ? [days] : []))
    }

    @Test func aPassFirstSeenAfterAnInactiveReadCountsAsAPurchase() throws {
        var archive = StoreFixtures.archiveWithProfile()
        let start = clock.start(of: StoreFixtures.day("2026-12-04"))
        try archive.recordToday(snapshot(at: start, expiresAt: nil, claimed: false))
        try archive.recordToday(snapshot(at: start.addingTimeInterval(60),
                                         expiresAt: start.addingTimeInterval(30 * 86_400), claimed: false))
        #expect(archive.membership.renewals(for: uid, clock: clock).map(\.addedDays) == [30])
    }

    @Test func aStackAdvancesToTheNextBlockAtResetAndProjectsSixWeeks() throws {
        let expiry = StoreFixtures.time("2027-01-26T09:00:00Z")
        let reset = StoreFixtures.time("2026-12-27T09:00:00Z")
        let before = reset.addingTimeInterval(-60)
        var archive = StoreFixtures.archiveWithProfile()
        try archive.recordToday(snapshot(at: before, expiresAt: expiry, claimed: true))
        let beforeReset = try #require(archive.interKnotPassProjection(for: uid, at: before))
        #expect(beforeReset.queuedDays == 30)
        #expect(beforeReset.dayInBlock == 30)
        #expect(beforeReset.lastBlockDay == GameDay("2026-12-26"))
        let afterReset = try #require(archive.interKnotPassProjection(for: uid, at: reset))
        #expect(afterReset.queuedDays == 0)
        #expect(afterReset.dayInBlock == 1)
        #expect(afterReset.firstBlockDay == GameDay("2026-12-27"))
        #expect(afterReset.lastBlockDay == GameDay("2027-01-25"))
        #expect(afterReset.calendarWeeks.count == 6)
        #expect(afterReset.calendarWeeks.first?.first?.state == .outside)
        #expect(afterReset.barStrip.first?.state == .waiting)
        #expect(afterReset.blockCollectedPolychromes == 0)
        #expect(afterReset.totalCollectedPolychromes == 90)
    }

    @Test func aLegacyArchiveStartsWithoutTrackingOrAPresentedValue() throws {
        let original = try StoreFixtures.fullArchive()
        let data = try StoreFiles.encoder().encode(original)
        var json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        json.removeValue(forKey: "membership")
        json.removeValue(forKey: "engagementCheckpoints")
        let legacy = try JSONSerialization.data(withJSONObject: json)
        let decoded = try #require(try StoreFiles.decodeArchive(legacy))
        #expect(decoded.today[uid] == original.today[uid])
        #expect(decoded.membership == InterKnotMembershipHistory())
        #expect(decoded.engagementLastPresented(for: uid, at: StoreFixtures.now) == 0)
        let projection = try #require(decoded.interKnotPassProjection(for: uid, at: StoreFixtures.now))
        #expect(projection.firstObservedDay == nil)
        #expect(projection.claimToday == .unverified)
    }

    @Test func aStoreReopenAndBackupRestoreKeepClaimsAndPresentedEngagement() async throws {
        let folder = TemporaryFolder()
        let now = StoreFixtures.now
        let snapshot = snapshot(at: now, expiresAt: now.addingTimeInterval(86_400), claimed: true)
        let store = try StationPublicStore(folder: folder.url)
        try await store.update { archive throws(PublicArchiveError) in
            archive.profiles.upsert(StoreFixtures.role, linkedAccount: nil)
            try archive.recordToday(snapshot)
        }
        #expect(await store.archive.engagementLastPresented(for: uid, at: now) == 0)
        try await store.update { archive throws(PublicArchiveError) in
            try archive.recordEngagementPresented(200, for: uid, at: now)
            try archive.recordEngagementPresented(100, for: uid, at: now)
        }
        let reopened = try StationPublicStore(folder: folder.url)
        let persisted = await reopened.archive
        #expect(persisted.engagementLastPresented(for: uid, at: now) == 200)
        let file = try PublicBackupCodec.export(persisted, exportedAt: now, timeZone: .gmt)
        let backup = try PublicBackupCodec.decode(file.data)
        let replaced = PublicBackupCodec.applying(backup, to: PublicArchive(), mode: .replace)
        #expect(replaced.membership.claim(for: uid, on: clock.day(containing: now)) == .claimed)
        #expect(replaced.engagementLastPresented(for: uid, at: now) == 200)
        var local = StoreFixtures.archiveWithProfile()
        try local.recordEngagementPresented(300, for: uid, at: now)
        let merged = PublicBackupCodec.applying(backup, to: local, mode: .merge)
        #expect(merged.membership == replaced.membership)
        #expect(merged.engagementLastPresented(for: uid, at: now) == 300)
        #expect(merged.engagementLastPresented(for: uid, at: clock.nextDailyReset(after: now)) == 0)
    }

    /// A day past year 9999 saves as text the archive can't read back, so the next launch would set the file aside.
    @Test func aPassEndingOnTheCalendarsLastDayLeavesTheArchiveReadable() async throws {
        let folder = TemporaryFolder()
        let read = snapshot(at: StoreFixtures.now, expiresAt: StoreFixtures.time("9999-12-31T12:00:00Z"), claimed: true)
        let store = try StationPublicStore(folder: folder.url)
        try await store.update { archive throws(PublicArchiveError) in
            archive.profiles.upsert(StoreFixtures.role, linkedAccount: nil)
            try archive.recordToday(read)
        }

        let reopened = try StationPublicStore(folder: folder.url)
        #expect(reopened.opening == .loaded)
        #expect(await reopened.archive.today[uid] == read)
    }

    private func snapshot(at readAt: Date, expiresAt: Date?, claimed: Bool?) -> TodaySnapshot {
        TodaySnapshot(uid: uid, readAt: readAt, battery: StoreFixtures.today(engagement: 400, at: readAt).battery,
                      engagement: .init(current: 400, max: 400), scratchCard: .scratched, videoStore: nil,
                      interKnotPass: expiresAt.map { .active(expiresAt: $0) } ?? .inactive,
                      riduWeekly: nil, lostVoidBounty: nil, memberCardClaimedToday: claimed)
    }

    /// Day one: a claimed today reads 100%; a waiting today is not a miss yet, so the rate stays a dash.
    @Test func dayOneReadsAFullRateOnceTodayIsClaimed() {
        let today = StoreFixtures.day("2026-12-01")
        func projection(_ claim: InterKnotMembershipHistory.Claim?) -> InterKnotPassProjection {
            InterKnotPassProjection(today: today, firstObservedDay: today, finalClaimDay: today.adding(days: 29),
                                    claims: claim.map { [today: $0] } ?? [:])
        }
        #expect(projection(.claimed).claimedPercent == 100)
        #expect(projection(.claimed).lifetimeCounts.missed == 0)
        #expect(projection(.unclaimed).claimedPercent == nil)
        #expect(projection(nil).claimedPercent == nil)
    }

    @Test func expiredFinalClaimDayClampsQueuedDaysAndPolychromesToZero() {
        let today = StoreFixtures.day("2026-12-20")
        let expiredFinalDay = StoreFixtures.day("2026-11-10")
        let projection = InterKnotPassProjection(
            today: today,
            firstObservedDay: StoreFixtures.day("2026-11-01"),
            finalClaimDay: expiredFinalDay,
            claims: [StoreFixtures.day("2026-11-09"): .claimed, StoreFixtures.day("2026-11-10"): .unclaimed]
        )

        #expect(projection.queuedDays == 0)
        #expect(projection.polychromesToCome == 0)
        #expect(!projection.isLastDay)
        #expect(projection.lastBlockDay == expiredFinalDay)
        #expect(projection.firstBlockDay == expiredFinalDay.adding(days: 1 - InterKnotPassProjection.blockLength))
        #expect(projection.barStrip.count == InterKnotPassProjection.blockLength)
        #expect(projection.barStrip.allSatisfy { $0.state != .toCome && $0.state != .waiting })
        #expect(projection.blockCounts.claimed == 1)
        #expect(projection.blockCounts.missed == 1)
        #expect(projection.blockCounts.waiting == 0)
    }

    @Test func extremeFutureFinalClaimDaySaturatesPolychromesWithoutOverflow() {
        let today = StoreFixtures.day("2026-12-01")
        let projection = InterKnotPassProjection(
            today: today,
            firstObservedDay: today,
            finalClaimDay: GameDay(index: Int.max),
            claims: [:]
        )

        #expect(projection.polychromesToCome == Int.max)
        #expect(projection.queuedDays > 0)
        #expect(projection.firstBlockDay <= today)
        #expect(today <= projection.lastBlockDay)
        #expect(projection.barStrip.count == InterKnotPassProjection.blockLength)
    }
}
