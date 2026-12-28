import Foundation
import Testing
@testable import StationCore

struct TodaySnapshotTests {
    let now = HoYoLABFixtures.fixtureNow

    @Test func optionalWeeklyAndPassFieldsAcceptConvertedKeys() async throws {
        let fixture = try Fixture.data("HoYoLAB/note.json")
        let mixed = String(decoding: fixture, as: UTF8.self)
            .replacingOccurrences(of: "weekly_task", with: "weeklyTask")
            .replacingOccurrences(of: "cur_point", with: "cur__point")
            .replacingOccurrences(of: "member_card_state", with: "memberCardState")
        let server = StubServer { _ in .json(mixed) }
        let today = try await HoYoLABFixtures.client(server).today(for: HoYoLABFixtures.america)
        #expect(today.riduWeekly?.meter.current == 700)
        #expect(today.memberCard.claimedToday == true)
    }

    @Test func lastDayRemainsActiveThroughTheInstantBeforeExpiry() {
        let pass = TodaySnapshot.InterKnotPass.active(expiresAt: now)
        #expect(pass.isActive(at: now.addingTimeInterval(-1)))
        #expect(pass.daysLeft(at: now.addingTimeInterval(-1)) == 0)
        #expect(!pass.isActive(at: now))
        #expect(pass.daysLeft(at: now) == nil)
        #expect(pass.daysLeft(at: now.addingTimeInterval(1)) == nil)
    }

    @Test func readsTheFixtureMorning() async throws {
        let server = StubServer { _ in HoYoLABFixtures.json("note") }
        let today = try await HoYoLABFixtures.client(server).today(for: HoYoLABFixtures.america)

        #expect(today.uid.rawValue == "1000000042")
        #expect(today.readAt == now)
        #expect(today.battery == BatteryReading(current: 182, max: 240, fullAt: HoYoLABFixtures.time("2026-12-04T15:29:00-05:00"),
                                                provenance: .live(readAt: now)))
        #expect(today.engagement == TodaySnapshot.Meter(current: 400, max: 400))
        #expect(today.scratchCard == .available)
        #expect(today.videoStore == .running)
        #expect(today.interKnotPass == .active(expiresAt: HoYoLABFixtures.time("2026-12-22T20:00:00-05:00")))
        #expect(today.interKnotPass.daysLeft(at: now) == 18)
        #expect(today.memberCard.isActive)
        #expect(today.memberCard.daysRemaining == 18)
        #expect(today.memberCard.expiresAt == HoYoLABFixtures.time("2026-12-22T20:00:00-05:00"))
        #expect(today.memberCard.claimedToday == true)
        #expect(today.memberCard.polychromesRemaining == 1_620)
        #expect(today.riduWeekly == TodaySnapshot.Weekly(meter: .init(current: 700, max: 1300),
                                                         resetsAt: HoYoLABFixtures.time("2026-12-07T04:00:00-05:00")))
        #expect(today.lostVoidBounty == TodaySnapshot.Weekly(meter: .init(current: 2, max: 4),
                                                             resetsAt: HoYoLABFixtures.time("2026-12-07T04:00:00-05:00")))
    }

    @Test func readsAnAccountWithLockedWeekliesAndNoPass() async throws {
        let server = StubServer { _ in HoYoLABFixtures.json("note-locked") }
        let today = try await HoYoLABFixtures.client(server).today(for: HoYoLABFixtures.america)
        #expect(today.battery.fullAt == now)
        #expect(today.scratchCard == .scratched)
        #expect(today.videoStore == .revenueReady)
        #expect(today.interKnotPass == .inactive)
        #expect(today.interKnotPass.daysLeft(at: now) == nil)
        #expect(!today.memberCard.isActive)
        #expect(today.memberCard.daysRemaining == nil)
        #expect(today.memberCard.expiresAt == nil)
        #expect(today.memberCard.claimedToday == false)
        #expect(today.memberCard.polychromesRemaining == 0)
        #expect(today.riduWeekly == nil)
        #expect(today.lostVoidBounty == nil)
    }

    @Test func snapshotRoundTripsThroughJSON() async throws {
        let server = StubServer { _ in HoYoLABFixtures.json("note") }
        let today = try await HoYoLABFixtures.client(server).today(for: HoYoLABFixtures.america)
        #expect(try JSONDecoder().decode(TodaySnapshot.self, from: JSONEncoder().encode(today)) == today)
    }

    @Test func unknownClaimStateAndOldSnapshotsStillExposeTheActivePass() async throws {
        let fixture = try Fixture.data("HoYoLAB/note.json")
        let unrecognized = String(decoding: fixture, as: UTF8.self)
            .replacingOccurrences(of: "MemberCardStateACK", with: "FutureState")
        let server = StubServer { _ in .json(unrecognized) }
        let today = try await HoYoLABFixtures.client(server).today(for: HoYoLABFixtures.america)
        #expect(today.memberCard.claimedToday == nil)
        #expect(today.memberCard.daysRemaining == 18)

        let legacy = """
        {"uid":"1000000042","readAt":0,"battery":{"current":240,"max":240,"fullAt":0,
        "provenance":{"live":{"readAt":0}}},"engagement":{"current":1,"max":400},"scratchCard":"available",
        "interKnotPass":{"active":{"expiresAt":259200}}}
        """
        let old = try JSONDecoder().decode(TodaySnapshot.self, from: Data(legacy.utf8))
        #expect(old.memberCard.daysRemaining == 3)
        #expect(old.memberCard.polychromesRemaining == 270)
        #expect(old.memberCard.claimedToday == nil)
    }

    /// The phone forecast the cap and the other device read the battery already full. Either merge order keeps when it
    /// filled, as one device recording both reads does.
    @Test func mergingDevicesKeepsWhenTheBatteryFilled() throws {
        let uid = StoreFixtures.uid
        let full = HoYoLABFixtures.time("2026-12-04T15:29:00-05:00")
        let later = full.addingTimeInterval(172_800)
        var phone = StoreFixtures.archiveWithProfile()
        try phone.recordToday(StoreFixtures.today(engagement: 0))
        var tablet = StoreFixtures.archiveWithProfile()
        try tablet.recordToday(StoreFixtures.today(engagement: 0, at: later, battery: 240))
        var oneDevice = phone
        try oneDevice.recordToday(StoreFixtures.today(engagement: 0, at: later, battery: 240))

        for merged in [phone.merging(tablet), tablet.merging(phone)] {
            let battery = try #require(merged.today[uid]?.battery)
            #expect(battery.semantic(at: later) == .overdueRed)
            #expect(battery.backupEstimate(at: later)?.gainedSinceCap == 160)
            #expect(merged.today == oneDevice.today)
            #expect(merged.merging(phone).today == merged.today)
            #expect(merged.merging(tablet).today == merged.today)
        }
    }

    @Test func archiveCarriesOnlyAKnownForecastAcrossAdjacentCappedReads() async throws {
        let role = HoYoLABFixtures.america
        let charging = StubServer { _ in HoYoLABFixtures.json("note") }
        let capped = StubServer { _ in HoYoLABFixtures.json("note-locked") }
        let early = try await HoYoLABFixtures.client(charging, now: now).today(for: role)
        let full = HoYoLABFixtures.time("2026-12-04T15:29:00-05:00")
        let firstCap = try await HoYoLABFixtures.client(capped, now: full.addingTimeInterval(3_600)).today(for: role)
        let nextTime = full.addingTimeInterval(172_800)
        let nextCap = try await HoYoLABFixtures.client(capped, now: nextTime).today(for: role)

        var archive = PublicArchive()
        archive.profiles.upsert(role, linkedAccount: nil)
        try archive.recordToday(firstCap)
        try archive.recordToday(nextCap)
        #expect(archive.today[role.uid]?.battery.semantic(at: nextTime) == .backupBlue)
        #expect(archive.today[role.uid]?.battery.observedFullAt == nil)

        archive = PublicArchive()
        archive.profiles.upsert(role, linkedAccount: nil)
        try archive.recordToday(early)
        try archive.recordToday(firstCap)
        archive = try JSONDecoder().decode(PublicArchive.self, from: JSONEncoder().encode(archive))
        try archive.recordToday(nextCap)
        let reading = try #require(archive.today[role.uid]?.battery)
        #expect(reading.fullAt == nextTime)
        #expect(reading.provenance == .live(readAt: nextTime))
        #expect(reading.observedFullAt == full)
        #expect(reading.semantic(at: nextTime) == .overdueRed)
        #expect(reading.backupEstimate(at: nextTime)?.gainedSinceCap == 160)
        #expect(archive.today[role.uid]?.memberCard.claimedToday == false)

        let spent = try await HoYoLABFixtures.client(charging, now: nextTime.addingTimeInterval(60)).today(for: role)
        let refilled = try await HoYoLABFixtures.client(capped, now: nextTime.addingTimeInterval(120)).today(for: role)
        try archive.recordToday(spent)
        try archive.recordToday(refilled)
        #expect(archive.today[role.uid]?.battery.semantic(at: nextTime.addingTimeInterval(172_800)) == .backupBlue)
        #expect(archive.today[role.uid]?.battery.backupEstimate(at: nextTime.addingTimeInterval(172_800)) == nil)
    }
}
