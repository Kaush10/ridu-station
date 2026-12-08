import Testing
@testable import StationCore

struct KitRequirementTests {
    @Test(arguments: [
        (1131, StatKind.atk, 2500.0, 2400.0, 100.0),
        (1311, .atk, 3429, 3429, 0),
        (1121, .def, 2200, 2000, 200),
        (1601, .def, 2500, 2350, 150),
        (1611, .def, 2500, 2340, 160),
        (1611, .critRate, 128, 89.8, 38.2),
        (1371, .hp, 18_000, 18_865, 0),
        (1451, .hp, 24_000, 23_900, 100),
        (1661, .hp, 26_000, 25_000, 1000),
        (1031, .anomalyMastery, 117, 117, 0),
        (1031, .energyRegen, 2.6, 2.96, 0),
        (1071, .impact, 165, 160, 5),
        (1271, .atk, 3750, 3500, 250),
        (1331, .anomalyProficiency, 400, 456, 0),
        (1581, .atk, 4000, 4044, 0),
        (1091, .critRate, 80, 77.6, 2.4),
        (1161, .impact, 225, 220, 5),
        (1411, .anomalyMastery, 200, 195, 5),
        (1301, .energyRegen, 3.7, 3.2, 0.5),
        (1261, .anomalyProficiency, 375, 366, 9),
        (1211, .penRatio, 72, 68, 4),
        (1341, .hp, 27_000, 26_500, 500),
    ])
    func comparesTargetsWithSheetStats(agent: Int, stat: StatKind, target: Double, total: Double, remaining: Double) throws {
        let profile = try #require(AgentBuildProfiles.standard[AgentID(agent)])
        let requirement = try #require(profile.kitRequirements.first(where: { $0.stat == stat && $0.target == target }))
        let build = try makeBuild(agent, stats: [stat: total])
        let evaluation = try #require(requirement.evaluate(build))
        #expect(evaluation.total == total)
        #expect(evaluation.target == target)
        #expect(isClose(evaluation.remaining, remaining))
        #expect(isClose(evaluation.progress, min(1, total / target)))
        #expect(evaluation.isMet == (remaining == 0))
        #expect(requirement.evaluate(try makeBuild(agent, stats: [stat: target + 1]))?.isMet == true)
        #expect(requirement.evaluate(try makeBuild(agent, stats: [:])) == nil)
    }

    @Test func aMindscapeSpecificTargetWaitsUntilTheMindscapeIsUnlocked() throws {
        let aria = try #require(AgentBuildProfiles.standard[AgentID(1501)]?.kitRequirements.first)
        #expect(aria.evaluate(try makeBuild(1501, stats: [.anomalyMastery: 250])) == nil)
        #expect(aria.evaluate(try makeBuild(1501, mindscape: 1, stats: [.anomalyMastery: 250]))?.isMet == true)
    }

    @Test func aDEFRequirementReadsTheTotalRatherThanAFlatOrPercentLine() throws {
        let requirement = try #require(KitRequirement(.def, target: 2000, label: "Catalog-authored DEF goal"))
        let claret = try makeBuild(1611, stats: [.def: 1850, .flatDEF: 200, .defPercent: 48])
        #expect(requirement.evaluate(claret)?.remaining == 150)
    }

    private func makeBuild(_ agent: Int, mindscape: Int = 0, stats: StatSheet) throws -> AgentBuild {
        try #require(AgentBuild(agentID: AgentID(agent), source: .enka, level: 60, mindscape: mindscape,
                                engine: nil, discs: [], skills: [:], stats: stats))
    }
}
