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

    static let version35 = [
        SignalBanner(
            id: "Next Patch Phase 1/1", name: "Next Patch Phase 1", channel: .exclusive, featuredS: ["Hoshimi Miyabi"],
            featuredA: [], version: "3.5", phase: 1,
            window: EventWindow(start: .instant(at("2027-01-08T19:00:00+08:00")),
                                end: .serverLocal(EventTime.WallClock("2027-01-29T11:59:59")!))!
        ),
        SignalBanner(
            id: "Next Patch Phase 2/2", name: "Next Patch Phase 2", channel: .exclusive, featuredS: ["Lighter"],
            featuredA: [], version: "3.5", phase: 2,
            window: EventWindow(start: .serverLocal(EventTime.WallClock("2027-01-29T12:00:00")!),
                                end: .serverLocal(EventTime.WallClock("2027-02-19T02:59:59")!))!
        ),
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

    @Test func targetLookupSkipsExpiredWindowsAndFindsLaterPhases() throws {
        let target = try #require(PullTarget(agent: AgentID(1091), copy: .mindscape(0)))
        let expired = SignalBanner(id: "early", name: "Early", channel: .exclusive, featuredS: ["Hoshimi Miyabi"],
                                   featuredA: [], version: "3.4", phase: 1,
                                   window: try #require(EventWindow(start: .instant(now.addingTimeInterval(-60)),
                                                                    end: .instant(now))))
        let phases = [expired] + BannerFixtures.version34.filter { $0.name != "Frostbound Blade" }
        #expect(SignalBannerSchedule(phases, region: .america, at: now).banner(for: target, in: catalog) == nil)
        let upcoming = SignalBannerSchedule(phases + BannerFixtures.version35, region: .america, at: now)
        #expect(upcoming.banner(for: target, in: catalog) == BannerFixtures.version35.first)
    }

    @Test func versionEndsFollowsOnlyTheActiveVersionAndDoesNotJumpAcrossMaintenanceGaps() throws {
        let twoVersions = BannerFixtures.version34 + BannerFixtures.version35

        let beforeFirst = SignalBannerSchedule(twoVersions, region: .america,
                                               at: BannerFixtures.at("2026-12-01T12:00:00-05:00"))
        #expect(beforeFirst.current == nil)
        #expect(beforeFirst.next?.version == "3.4")
        #expect(beforeFirst.versionEnds == nil)

        let activePhaseTwo = SignalBannerSchedule(twoVersions, region: .america,
                                                  at: BannerFixtures.at("2026-12-20T12:00:00-05:00"))
        #expect(activePhaseTwo.current?.version == "3.4")
        #expect(activePhaseTwo.current?.number == 2)
        #expect(activePhaseTwo.next?.version == "3.5")
        #expect(activePhaseTwo.versionEnds == BannerFixtures.at("2027-01-08T02:59:59-05:00"))

        let maintenanceGap = SignalBannerSchedule(twoVersions, region: .america,
                                                  at: BannerFixtures.at("2027-01-08T04:00:00-05:00"))
        #expect(maintenanceGap.current == nil)
        let upcoming = try #require(maintenanceGap.next)
        #expect((upcoming.version, upcoming.number) == ("3.5", 1))
        #expect(maintenanceGap.versionEnds == nil)

        let nextPatchActive = SignalBannerSchedule(twoVersions, region: .america,
                                                   at: BannerFixtures.at("2027-01-08T06:00:00-05:00"))
        #expect(nextPatchActive.current?.version == "3.5")
        #expect(nextPatchActive.versionEnds == BannerFixtures.at("2027-02-19T02:59:59-05:00"))
    }
}
