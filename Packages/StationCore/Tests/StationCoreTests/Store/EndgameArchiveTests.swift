import Foundation
import Testing
@testable import StationCore

struct EndgameArchiveTests {
    let uid = StoreFixtures.uid
    let firstRead = StoreFixtures.time("2026-11-28T10:00:00-05:00")
    let secondRead = StoreFixtures.now
    let oldShiyu = StoreFixtures.shiyu(62029, opens: "2026-10-30T04:00:00-05:00", closes: "2026-11-13T03:59:59-05:00",
                                       outcome: .cleared(rating: .sPlus, frontier: 7, score: 30_000))

    @Test func everyCycleStaysOnThePhoneAndTheLatestReadMarksHoYoLABsLastTwo() {
        let earlyCurrent = StoreFixtures.shiyu(62031, opens: "2026-11-27T04:00:00-05:00",
                                               closes: "2026-12-11T03:59:59-05:00", outcome: .notAttempted)
        var archive = EndgameArchive()
        archive.recordShiyuRead([oldShiyu, StoreFixtures.previousShiyu], for: uid, readAt: firstRead.addingTimeInterval(-86_400 * 14))
        archive.recordShiyuRead([earlyCurrent, StoreFixtures.previousShiyu], for: uid, readAt: firstRead)
        archive.recordShiyuRead([StoreFixtures.currentShiyu, StoreFixtures.previousShiyu], for: uid, readAt: secondRead)

        let listed = archive.shiyuCycles(of: uid)
        #expect(listed.map(\.cycle.id) == [62031, 62030, 62029])
        #expect(listed.map(\.availability) == [.onThisPhoneAndHoYoLAB, .onThisPhoneAndHoYoLAB, .onThisPhoneOnly])
        #expect(listed[0].cycle.outcome == .cleared(rating: .s, frontier: 7, score: 21_300))
        #expect(listed[0].readAt == secondRead)
        #expect(listed.map(\.firstReadAt) == [firstRead, firstRead.addingTimeInterval(-86_400 * 14),
                                              firstRead.addingTimeInterval(-86_400 * 14)])
        #expect(listed[2].cycle.outcome == .cleared(rating: .sPlus, frontier: 7, score: 30_000))
    }

    @Test func anOlderReadNeverReplacesANewerOne() {
        let staleCurrent = StoreFixtures.shiyu(62031, opens: "2026-11-27T04:00:00-05:00",
                                               closes: "2026-12-11T03:59:59-05:00", outcome: .notAttempted)
        var archive = EndgameArchive()
        archive.recordShiyuRead([StoreFixtures.currentShiyu, StoreFixtures.previousShiyu], for: uid, readAt: secondRead)
        archive.recordShiyuRead([staleCurrent], for: uid, readAt: firstRead)

        let listed = archive.shiyuCycles(of: uid)
        #expect(listed.first?.cycle.outcome == .cleared(rating: .s, frontier: 7, score: 21_300))
        #expect(listed.map(\.availability) == [.onThisPhoneAndHoYoLAB, .onThisPhoneAndHoYoLAB])
    }

    @Test func anEmptyReadBetweenCyclesClearsOnlyTheHoYoLABLabel() {
        var archive = EndgameArchive()
        archive.recordAssaultRead([StoreFixtures.currentAssault], for: uid, readAt: firstRead)
        archive.recordAssaultRead([], for: uid, readAt: secondRead)

        let listed = archive.assaultCycles(of: uid)
        #expect(listed.map(\.cycle.score) == [14_920])
        #expect(listed.map(\.availability) == [.onThisPhoneOnly])
        #expect(archive.shiyuCycles(of: uid).isEmpty)
    }

    @Test func applyingTheSameReadTwiceAndMergingABackupAreIdempotent() {
        var phone = EndgameArchive()
        phone.recordShiyuRead([StoreFixtures.currentShiyu], for: uid, readAt: secondRead)
        var again = phone
        again.recordShiyuRead([StoreFixtures.currentShiyu], for: uid, readAt: secondRead)
        #expect(again == phone)

        var backup = EndgameArchive()
        backup.recordShiyuRead([oldShiyu], for: uid, readAt: firstRead)
        backup.recordAssaultRead([StoreFixtures.currentAssault], for: uid, readAt: firstRead)
        let merged = phone.merging(backup)
        #expect(merged.shiyuCycles(of: uid).map(\.cycle.id) == [62031, 62029])
        #expect(merged.shiyuCycles(of: uid).map(\.availability) == [.onThisPhoneAndHoYoLAB, .onThisPhoneOnly])
        #expect(merged.assaultCycles(of: uid).map(\.availability) == [.onThisPhoneAndHoYoLAB])
        #expect(merged.merging(backup) == merged)
    }

    @Test func anArchiveFromBeforeFirstReadsWereKeptStartsThemAtTheLatestRead() throws {
        var archive = EndgameArchive()
        archive.recordAssaultRead([StoreFixtures.currentAssault], for: uid, readAt: firstRead)
        var wire = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(archive)) as? [String: Any])
        wire = Self.removingFirstReads(wire) as! [String: Any]

        let old = try JSONDecoder().decode(EndgameArchive.self, from: JSONSerialization.data(withJSONObject: wire))
        #expect(old.assaultCycles(of: uid).map(\.firstReadAt) == [firstRead])
        var later = old
        later.recordAssaultRead([StoreFixtures.currentAssault], for: uid, readAt: secondRead)
        #expect(later.assaultCycles(of: uid).map(\.firstReadAt) == [firstRead])
        #expect(later.assaultCycles(of: uid).map(\.readAt) == [secondRead])
    }

    static func removingFirstReads(_ value: Any) -> Any {
        if let object = value as? [String: Any] {
            return object.filter { $0.key != "firstReadAt" }.mapValues(removingFirstReads)
        }
        if let array = value as? [Any] { return array.map(removingFirstReads) }
        return value
    }
}
