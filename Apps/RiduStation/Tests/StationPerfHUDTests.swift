#if DEBUG && os(iOS)
import Foundation
import Testing
@testable import RiduStation

struct StationPerfHUDTests {
    @Test func theOffFlagDoesNotCreateAHUDView() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        defaults.set(false, forKey: "StationPerfHUD")
        #expect(StationPerfHUD.enabled(defaults: defaults) == nil)
        defaults.set(true, forKey: "StationPerfHUD")
        #expect(StationPerfHUD.enabled(defaults: defaults) != nil)
    }
}
#endif
