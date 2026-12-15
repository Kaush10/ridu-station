import Testing
@testable import StationPublicUI

struct WordmarkTests {
    @Test func wordmarksDecodeFromTheBundle() throws {
        let today = try #require(BrushWordmark.images[.today])
        let events = try #require(BrushWordmark.images[.events])
        let codex = try #require(BrushWordmark.images[.codex])
        let riduStation = try #require(BrushWordmark.images[.riduStation])
        #expect(today.width == 416 && today.height == 130)
        #expect(events.width == 520 && events.height == 130)
        #expect(codex.width == 444 && codex.height == 130)
        #expect(riduStation.width == 842 && riduStation.height == today.height)
    }
}
