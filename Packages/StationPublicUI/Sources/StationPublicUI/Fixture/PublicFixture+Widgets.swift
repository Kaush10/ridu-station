#if DEBUG
import Foundation
import StationCore

extension PublicFixtureScene {
    /// Paper `1L8X-1`.
    func widgetsSetup(_ setup: inout PublicFixture.Setup) {
        setup.gate = .paused(.sessionExpired(retcode: -100), since: PublicFixture.at(day: 4, hour: 9, minute: 41))
        setup.earlierRead = .init(hour: 9, minute: 41, battery: 182, fullAt: (15, 29), engagement: 400)
    }
}
#endif
