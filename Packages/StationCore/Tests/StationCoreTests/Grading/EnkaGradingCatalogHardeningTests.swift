import Foundation
import Testing
@testable import StationCore

struct EnkaGradingCatalogHardeningTests {
    @Test func scalingRejectsOverflowAtEachStepAndTruncatesValidProducts() {
        func tables(level: Int = 0, main: Int = 0, secondary: Int = 0) -> EnkaTables {
            let engine = EnkaTables.Engine(name: nil, rarity: .s, main: .init(id: 12101, value: 13),
                                           secondary: .init(id: 20101, value: 101))
            let star = EnkaTables.EngineStar(mainRate: main, secondaryRate: secondary)
            return EnkaTables(agents: [:], engines: [1: engine], discs: [:], discSets: [:],
                              engineLevelRates: [.s: [60: level]], engineStars: [.s: [5: star]],
                              discLevelRates: [.s: [15: level]], statNames: [:])
        }

        let engine = EquippedEngine(id: 1, rarity: .s, level: 60, modification: 5, refinement: 1)
        let valid = tables(level: 2_500, main: 2_500, secondary: 5_000)
        let validPair = valid.engineStatPair(engine)
        #expect(validPair?.main.value == 19 && validPair?.secondary.value == 151)
        #expect(valid.discMainValue(base: 13, rarity: .s, level: 15) == 16)
        #expect(tables(level: .max).engineStatPair(engine) == nil)
        #expect(tables(main: .max).engineStatPair(engine) == nil)
        #expect(tables(secondary: .max).engineStatPair(engine) == nil)
        #expect(tables(main: .min).engineStatPair(engine) == nil)
        #expect(tables(secondary: .min).engineStatPair(engine) == nil)
        #expect(tables(level: .max).discMainValue(base: 1, rarity: .s, level: 15) == nil)
        #expect(valid.discMainValue(base: .max, rarity: .s, level: 15) == nil)
    }

    @Test func gradingNeedsSixDistinctSlots() throws {
        var discs = try GradingFixtures.build(1261).discs
        try #require(discs.count == 6)
        #expect(DiscGradingEngine.hasCompleteSlots(discs))
        discs[5] = discs[0]
        #expect(!DiscGradingEngine.hasCompleteSlots(discs))
    }

    @Test func calibrationCountsOnlyPositiveFiniteWeightsAndPrecisionKeepsItsOrder() {
        let mixed = GradingCalibration.SlotCeilingTable(substatWeights: [
            .critRate: .nan, .critDMG: 0.5, .atkPercent: .infinity, .flatATK: -2, .pen: 1,
        ])
        #expect(mixed.ceiling(excluding: .iceDMG) == 6.5)
        let none = GradingCalibration.SlotCeilingTable(substatWeights: [
            .critRate: .nan, .critDMG: -.infinity, .atkPercent: 0, .flatATK: -1,
        ])
        #expect(none.ceiling(excluding: .iceDMG) == 0)
        let readings: [RollPrecision] = [.exactEnka, .ungradedHoYoLABOnly, .inferredFixedStep]
        #expect(readings.sorted() == [.ungradedHoYoLABOnly, .inferredFixedStep, .exactEnka])
    }

    @Test func invalidDiscLinesDoNotProducePartialTotals() throws {
        let four = try #require(GradingFixtures.disc(.four, main: .atkPercent, mainValue: .nan, [
            (.hpPercent, 3, .unknown), (.defPercent, 4.8, .unknown),
        ]))
        let five = try #require(GradingFixtures.disc(.five, main: .defPercent, mainValue: 48, [
            (.atkPercent, 6, .unknown), (.hpPercent, .infinity, .unknown),
        ]))
        let build = try #require(AgentBuild(agentID: AgentID(1371), source: .enka, level: 60, mindscape: 0,
                                           engine: nil, discs: [four, five], skills: [:], stats: [.critRate: .nan]))
        #expect(build.valuedTotal(.atkPercent) == nil)
        #expect(build.valuedTotal(.hpPercent) == nil)
        #expect(build.valuedTotal(.critRate) == nil)
        #expect(isClose(build.valuedTotal(.defPercent), 52.8))
    }

    @Test func diffOmitsInvalidDeltasAndKeepsValidChanges() throws {
        let profile = try #require(AgentBuildProfiles.fallback(for: .attack, attribute: nil))
        let original = try GradingFixtures.build(1261)
        func snapshot(_ stats: StatSheet, rolls: Double) throws -> BuildSnapshot {
            let build = try #require(GradingFixtures.replacing(original, with: [], stats: stats))
            return BuildSnapshot(build: build, grade: grade(rolls), takenAt: CatalogSample.fixtureNow)
        }
        let before = try snapshot([.critRate: 10, .critDMG: 50], rolls: 3)
        let after = try snapshot([.critRate: .infinity, .critDMG: 60], rolls: .nan)
        let diff = try #require(BuildDiff(baseline: before, current: after))
        #expect(diff.effectiveRollsDelta == nil)
        #expect(diff.statChanges(profile: profile).map(\.stat) == [.critDMG])
    }

    @Test func overviewAveragesEachMetricIndependentlyAndSkipsEmptyUpgrades() {
        let mixed = AgentsGradeOverview(grades: [AgentID(1): grade(6), AgentID(2): grade(.nan)])
        #expect(mixed.gradedCount == 2)
        #expect(mixed.averageEffectiveRolls == 6)
        #expect(mixed.averageScore == 0.3)
        #expect(AgentsGradeOverview(grades: [AgentID(2): grade(.infinity)]).averageEffectiveRolls == nil)
        let empty = BuildGrade.Report(roleClass: .critDPS, slots: [], adjustments: [], diagnostics: [])
        #expect(AgentsGradeOverview(grades: [AgentID(3): .graded(empty)]).upgradeNext.isEmpty)
    }

    private func grade(_ rolls: Double) -> BuildGrade {
        let slot = BuildGrade.Slot(slot: .one, main: StatAmount(.flatHP, 1), reading: .exact([:]),
                                   effectiveRolls: rolls, theoreticalMaxWeightedRolls: 10)
        return .graded(.init(roleClass: .critDPS, slots: [slot], adjustments: [], diagnostics: []))
    }

    @Test func invalidKitProgressIsZero() {
        func progress(_ total: Double, _ target: Double) -> Double {
            KitRequirement.Evaluation(total: total, target: target, remaining: 0).progress
        }
        #expect(progress(5, 0) == 0)
        #expect(progress(-5, -10) == 0)
        #expect(progress(.infinity, 10) == 0)
        #expect(progress(5, .nan) == 0)
        #expect(progress(5, 10) == 0.5)
        #expect(progress(15, 10) == 1)
    }

    @Test func cancelledTransportStopsBeforeTheMirror() async {
        let store = PublicCatalogStore()
        let primary = PublicCatalog.defaultOTAURL
        let server = StubServer { _ in .failure(.cancelled) }
        await #expect(throws: CatalogError.transport(.cancelled)) {
            try await store.refresh(session: server.session, from: [primary, CatalogOTA.url("mirror.json")])
        }
        #expect(server.requests.map(\.url) == [primary])
        #expect(await store.origin == .bundled(fallbackFrom: nil))
    }

    @Test func alreadyCancelledRequestsNeverReachTheNetwork() async {
        let server = StubServer { _ in .failure(.badServerResponse) }
        let request = URLRequest(url: PublicCatalog.defaultOTAURL)
        let fetch = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await CatalogHTTP.get(request, session: server.session)
        }
        await #expect(throws: CatalogError.transport(.cancelled)) { try await fetch.value }
        let refresh = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await PublicCatalogStore().refresh(session: server.session)
        }
        await #expect(throws: CatalogError.transport(.cancelled)) { try await refresh.value }
        #expect(server.requests.isEmpty)
    }

    @Test func tiedStartsSortByEndThenVersionThenPhase() throws {
        let start = CatalogSample.fixtureNow
        func banner(_ version: String, _ phase: Int, duration: TimeInterval) throws -> SignalBanner {
            let end = start.addingTimeInterval(duration)
            let window = try #require(EventWindow(start: .instant(start), end: .instant(end)))
            return SignalBanner(id: "\(version)/\(phase)", name: "Test", channel: .exclusive,
                                featuredS: [], featuredA: [], version: version, phase: phase, window: window)
        }
        let banners = try [banner("3.5", 1, duration: 60), banner("3.4", 2, duration: 120),
                           banner("3.3", 2, duration: 120), banner("3.4", 1, duration: 120)]
        for feed in [banners, Array(banners.reversed())] {
            let upcoming = SignalBannerSchedule(feed, region: .america, at: start.addingTimeInterval(-1))
            #expect(upcoming.next?.version == "3.5")
            let live = SignalBannerSchedule(feed, region: .america, at: start)
            #expect(live.current?.version == "3.4")
            #expect(live.current?.number == 2)
        }
    }
}
