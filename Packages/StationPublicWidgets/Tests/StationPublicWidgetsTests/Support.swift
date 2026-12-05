import Foundation
import StationCore
import StationPublicUI
import Testing
@testable import StationPublicWidgets

func america(_ month: Int, _ day: Int, _ hour: Int, _ minute: Int, _ second: Int = 0) -> Date {
    EventTime.WallClock(year: 2026, month: month, day: day, hour: hour, minute: minute, second: second)!
        .instant(atUTCOffset: -5 * 3600)
}

func fixtureSnapshot(_ scene: PublicFixtureScene) async throws -> PublicWidgetSnapshot {
    let services = try PublicFixture.services(for: scene)
    let station = PublicStation(services: services)
    await station.start()
    await station.publishWidgetFacts()
    return try #require(PublicWidgetSnapshot.read(from: services.storeFolder))
}

func source(_ snapshot: PublicWidgetSnapshot?) -> PublicWidgetSource {
    PublicWidgetSource(snapshot: snapshot, fallbackRegion: .america)
}
