import Testing
@testable import StationPublicUI

struct WordmarkTests {
    @Test func wordmarksDecodeFromTheBundle() throws {
        let today = try #require(BrushWordmark.images[.today])
        let events = try #require(BrushWordmark.images[.events])
        #expect(today.width == 416 && today.height == 130)
        #expect(events.width == 520 && events.height == 130)
    }
}
