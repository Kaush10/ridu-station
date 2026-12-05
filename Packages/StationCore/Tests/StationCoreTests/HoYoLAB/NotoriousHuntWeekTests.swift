import Foundation
import Testing
@testable import StationCore

struct NotoriousHuntWeekTests {
    let clock = ServerRegion.america.clock
    let friday = HoYoLABFixtures.fixtureNow

    @Test func confirmsUpToThreeClearsThisWeek() {
        var hunt = NotoriousHuntWeek.fresh(at: friday, clock: clock)
        #expect(hunt.clears == 0)
        for _ in 0..<5 { hunt = hunt.confirmingClear(at: friday, clock: clock) }
        #expect(hunt.clears == 3)
        #expect(hunt.week.monday.description == "2026-11-30")
        #expect(hunt.undoingClear(at: friday, clock: clock).clears == 2)
    }

    @Test func resetsAtMondayFourAMServerTime() {
        let full = NotoriousHuntWeek.fresh(at: friday, clock: clock)
            .confirmingClear(at: friday, clock: clock)
            .confirmingClear(at: friday, clock: clock)
            .confirmingClear(at: friday, clock: clock)
        let beforeReset = HoYoLABFixtures.time("2026-12-07T03:59:59-05:00")
        let atReset = HoYoLABFixtures.time("2026-12-07T04:00:00-05:00")
        #expect(full.rolled(to: beforeReset, clock: clock).clears == 3)
        #expect(full.rolled(to: atReset, clock: clock).clears == 0)
        #expect(full.rolled(to: atReset, clock: clock).week.monday.description == "2026-12-07")
        #expect(full.confirmingClear(at: atReset, clock: clock).clears == 1)
    }

    @Test func undoNeverGoesBelowZero() {
        #expect(NotoriousHuntWeek.fresh(at: friday, clock: clock).undoingClear(at: friday, clock: clock).clears == 0)
    }

    @Test func persistsAsJSONAndRejectsImpossibleCounts() throws {
        let hunt = NotoriousHuntWeek.fresh(at: friday, clock: clock).confirmingClear(at: friday, clock: clock)
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let json = try encoder.encode(hunt)
        #expect(String(decoding: json, as: UTF8.self) == #"{"clears":1,"week":{"monday":"2026-11-30"}}"#)
        #expect(try JSONDecoder().decode(NotoriousHuntWeek.self, from: json) == hunt)
        let impossible = Data(#"{"week":{"monday":"2026-11-30"},"clears":4}"#.utf8)
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(NotoriousHuntWeek.self, from: impossible) }
    }
}
