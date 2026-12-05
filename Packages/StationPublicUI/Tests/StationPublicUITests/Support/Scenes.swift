import Foundation
import StationCore
@testable import StationPublicUI

func america(_ month: Int, _ day: Int, _ hour: Int, _ minute: Int, _ second: Int = 0, year: Int = 2026) -> Date {
    EventTime.WallClock(year: year, month: month, day: day, hour: hour, minute: minute, second: second)!
        .instant(atUTCOffset: -5 * 3600)
}

func day(_ text: String) -> GameDay { GameDay(text)! }

func openScene(_ scene: PublicFixtureScene) async throws -> PublicStation {
    let station = try PublicStation(services: PublicFixture.services(for: scene))
    await station.start()
    return station
}

let fixtureRole = GameRole(uid: GameUID(rawValue: "1000000042")!, region: .america, nickname: "Proxy", level: 60)
let fixtureAccount = HoYoLABAccountID(rawValue: "200000042")!

let assaultDeadline = PublicEndgameDeadline(mode: .deadlyAssault(stars: 6, score: 14_920), opens: america(11, 21, 4, 0),
                                            closes: america(12, 5, 4, 0), isComplete: false)
