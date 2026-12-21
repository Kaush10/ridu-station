import Foundation
import Testing
@testable import StationCore

/// What the archive keeps once the phone's clock, which ran three days ahead, is right again.
struct ClockSetBackStoreTests {
    private let uid = StoreFixtures.uid
    private let yixuan = AgentID(1371)
    private let now = StoreFixtures.now
    private var ahead: Date { now.addingTimeInterval(3 * 86_400) }

    private func stats(activeDays: Int) -> HoYoLABAccountStats {
        HoYoLABAccountStats(activeDays: activeDays, agentsOwned: 36, bangboosOwned: 14, achievements: 355,
                            shiyuFrontiers: 7, reputation: "Lv. 60")
    }

    @Test func aReadThatFinishesLateStillLosesToANewerOne() throws {
        let minuteAgo = now.addingTimeInterval(-60)
        let hourAgo = now.addingTimeInterval(-3_600)
        var archive = StoreFixtures.archiveWithProfile()
        try archive.recordToday(StoreFixtures.today(uid, engagement: 400, of: 400, at: minuteAgo), now: now)
        try archive.recordToday(StoreFixtures.today(uid, engagement: 100, of: 400, at: hourAgo), now: now)
        archive.roster.recordStats(stats(activeDays: 346), for: uid, readAt: minuteAgo, now: now)
        archive.roster.recordStats(stats(activeDays: 345), for: uid, readAt: hourAgo, now: now)
        archive.endgame.recordShiyuRead([StoreFixtures.currentShiyu], for: uid, readAt: minuteAgo, now: now)
        archive.endgame.recordShiyuRead([], for: uid, readAt: hourAgo, now: now)

        #expect(archive.today[uid]?.engagement.current == 400)
        #expect(archive.roster[uid].stats?.value.activeDays == 346)
        #expect(archive.endgame.shiyuCycles(of: uid).map(\.availability) == [.onThisPhoneAndHoYoLAB])
    }

    @Test func playbackNowReplacesACheckpointStampedAhead() throws {
        var archive = StoreFixtures.archiveWithProfile()
        try archive.recordEngagementPresented(300, for: uid, at: ahead)

        try archive.recordEngagementPresented(200, for: uid, at: now)

        #expect(archive.engagementLastPresented(for: uid, at: now) == 200)
        #expect(archive.engagementLastPresented(for: uid, at: ahead) == 0)
    }

    @Test func discsHoYoLABReadsNowWinOverAShowcaseStampedAhead() throws {
        let showcased = try GradingFixtures.build(1371)
        let worn = try #require(GradingFixtures.withoutRollCounts(try StoreFixtures.weakerYixuan()))
        var archive = StoreFixtures.archiveWithProfile()
        archive.recordBuilds([showcased], for: uid, readAt: ahead, now: ahead)

        archive.recordBuilds([worn], for: uid, readAt: now, now: now)
        #expect(archive.roster[uid].build(of: yixuan)?.value.source == .hoyolab)
        #expect(archive.roster[uid].build(of: yixuan)?.readAt == now)

        // Reading the same discs again adds nothing to the history.
        let later = now.addingTimeInterval(1_800)
        archive.recordBuilds([worn], for: uid, readAt: later, now: later)
        #expect(archive.builds.snapshots(of: yixuan, for: uid).map(\.takenAt) == [now, ahead])
    }

    @Test func aSourceStampedAheadKeepsItsExactRollsForTheSameDiscs() throws {
        let showcased = try GradingFixtures.build(1371)
        let same = try #require(GradingFixtures.withoutRollCounts(showcased))
        var archive = StoreFixtures.archiveWithProfile()
        archive.recordBuilds([showcased], for: uid, readAt: ahead, now: ahead)

        archive.recordBuilds([same], for: uid, readAt: now, now: now)

        let build = try #require(archive.roster[uid].build(of: yixuan))
        #expect(build.value == showcased)
        #expect(build.readAt <= now)
    }

    @Test(arguments: [true, false])
    func bothSourcesAreReadAgainWhicheverAnswersFirst(enkaFirst: Bool) throws {
        let before = try GradingFixtures.build(1371)
        let showcased = try StoreFixtures.weakerYixuan()
        let worn = try #require(GradingFixtures.withoutRollCounts(showcased))
        var archive = StoreFixtures.archiveWithProfile()
        archive.recordBuilds([before, try #require(GradingFixtures.withoutRollCounts(before))], for: uid, readAt: ahead,
                             now: ahead)

        for build in enkaFirst ? [showcased, worn] : [worn, showcased] {
            archive.recordBuilds([build], for: uid, readAt: now, now: now)
        }

        #expect(archive.roster[uid].build(of: yixuan)?.value == showcased)
    }
}
