import Foundation
import Testing
@testable import StationCore

enum BannerFixtures {
    static func at(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

    static func banner(_ name: String, _ channel: SignalBanner.Channel, featuring featured: String, phase: Int)
        -> SignalBanner {
        let window = phase == 1
            ? EventWindow(start: .instant(at("2026-12-02T15:00:00+08:00")),
                          end: .serverLocal(EventTime.WallClock("2026-12-11T23:59:59")!))!
            : EventWindow(start: .serverLocal(EventTime.WallClock("2026-12-12T00:00:00")!),
                          end: .serverLocal(EventTime.WallClock("2027-01-08T02:59:59")!))!
        return SignalBanner(id: "\(name)/\(phase)", name: name, channel: channel, featuredS: [featured], featuredA: [],
                            version: "3.4", phase: phase, window: window)
    }

    static let version34 = [
        banner("Hailstorm Shrine", .wEngine, featuring: "Hailstorm Shrine", phase: 1),
        banner("Frostbound Blade", .exclusive, featuring: "Hoshimi Miyabi", phase: 1),
        banner("Champion's Return", .exclusive, featuring: "Lighter", phase: 1),
        banner("Blazing Laurel", .wEngine, featuring: "Blazing Laurel", phase: 1),
        banner("Burning Night Into Day", .exclusive, featuring: "Sunbringer", phase: 2),
        banner("Radiant Timbre", .exclusive, featuring: "Robin", phase: 2),
    ]
}

struct SignalBannerScheduleTests {
    let now = CatalogSample.fixtureNow
    let catalog = PublicCatalog.bundled
    var schedule: SignalBannerSchedule { SignalBannerSchedule(BannerFixtures.version34, region: .america, at: now) }

    @Test func splitsTheVersionIntoThePhaseOnNowAndTheNext() throws {
        let current = try #require(schedule.current)
        #expect((current.version, current.number) == ("3.4", 1))
        #expect(current.interval.end == BannerFixtures.at("2026-12-11T23:59:59-05:00"))
        #expect(current.banners.map(\.name) == ["Frostbound Blade", "Champion's Return", "Hailstorm Shrine",
                                                "Blazing Laurel"])
        let next = try #require(schedule.next)
        #expect(next.number == 2)
        #expect(next.interval.start == BannerFixtures.at("2026-12-12T00:00:00-05:00"))
        #expect(schedule.versionEnds == BannerFixtures.at("2027-01-08T02:59:59-05:00"))
    }

    @Test func aTargetMapsToTheBannerThatFeaturesIt() {
        func banner(_ agent: Int, _ copy: PullTarget.Copy) -> String? {
            schedule.banner(for: PullTarget(agent: AgentID(agent), copy: copy)!, in: catalog)?.name
        }
        #expect(banner(1161, .mindscape(0)) == "Champion's Return")
        #expect(banner(1161, .wEngine(refinement: 1)) == "Blazing Laurel")
        #expect(banner(1091, .mindscape(1)) == "Frostbound Blade")
        #expect(banner(1091, .wEngine(refinement: 1)) == "Hailstorm Shrine")
        #expect(banner(1601, .mindscape(0)) == "Burning Night Into Day")
        #expect(banner(1191, .mindscape(0)) == nil)
        #expect(banner(9_999, .mindscape(0)) == nil)
    }

    @Test func afterTheLastPhaseNothingIsOn() {
        let later = SignalBannerSchedule(BannerFixtures.version34, region: .america,
                                         at: BannerFixtures.at("2027-01-09T00:00:00-05:00"))
        #expect(later.current == nil)
        #expect(later.next == nil)
        #expect(later.versionEnds == nil)
        #expect(SignalBannerSchedule([], region: .america, at: now).versionEnds == nil)
    }
}
