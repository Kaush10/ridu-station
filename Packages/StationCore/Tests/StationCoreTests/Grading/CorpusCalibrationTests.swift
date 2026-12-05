import Foundation
import Testing
@testable import StationCore

struct CorpusCalibrationTests {
    struct Expected: Sendable, CustomTestStringConvertible {
        let agent: Int
        let role: RoleClass
        let effectiveRolls: Double
        let tier: BuildGrade.Tier
        let precision: RollPrecision
        let weakest: DiscSlot

        var testDescription: String { "\(agent) \(role.displayName) \(tier.rawValue)" }
    }

    static let corpus: [Expected] = [
        .init(agent: 1031, role: .supportBreakpoint, effectiveRolls: 20.0, tier: .a, precision: .inferredFixedStep, weakest: .three),
        .init(agent: 1091, role: .critDPS, effectiveRolls: 29.3, tier: .s, precision: .exactEnka, weakest: .five),
        .init(agent: 1141, role: .stun, effectiveRolls: 11.25, tier: .b, precision: .inferredFixedStep, weakest: .two),
        .init(agent: 1181, role: .anomaly, effectiveRolls: 13.0, tier: .b, precision: .inferredFixedStep, weakest: .five),
        .init(agent: 1261, role: .anomaly, effectiveRolls: 23.0, tier: .ss, precision: .exactEnka, weakest: .five),
        .init(agent: 1311, role: .supportBreakpoint, effectiveRolls: 13.4, tier: .a, precision: .inferredFixedStep, weakest: .three),
        .init(agent: 1321, role: .critDPS, effectiveRolls: 30.35, tier: .ss, precision: .inferredFixedStep, weakest: .five),
        .init(agent: 1331, role: .anomaly, effectiveRolls: 22.7, tier: .ss, precision: .inferredFixedStep, weakest: .four),
        .init(agent: 1341, role: .defense, effectiveRolls: 15.75, tier: .ss, precision: .inferredFixedStep, weakest: .three),
        .init(agent: 1371, role: .rupture, effectiveRolls: 35.75, tier: .sss, precision: .exactEnka, weakest: .five),
        .init(agent: 1391, role: .stun, effectiveRolls: 27.65, tier: .ss, precision: .inferredFixedStep, weakest: .one),
        .init(agent: 1411, role: .supportBreakpoint, effectiveRolls: 14.0, tier: .a, precision: .inferredFixedStep, weakest: .one),
        .init(agent: 1421, role: .defense, effectiveRolls: 10.55, tier: .b, precision: .inferredFixedStep, weakest: .three),
        .init(agent: 1431, role: .critDPS, effectiveRolls: 34.15, tier: .sss, precision: .inferredFixedStep, weakest: .five),
        .init(agent: 1451, role: .supportBreakpoint, effectiveRolls: 16.0, tier: .sss, precision: .inferredFixedStep, weakest: .four),
        .init(agent: 1481, role: .stun, effectiveRolls: 28.55, tier: .ss, precision: .inferredFixedStep, weakest: .one),
        .init(agent: 1561, role: .anomaly, effectiveRolls: 22.85, tier: .ss, precision: .exactEnka, weakest: .five),
        .init(agent: 1581, role: .anomaly, effectiveRolls: 25.6, tier: .god, precision: .exactEnka, weakest: .one),
        .init(agent: 1611, role: .critDPS, effectiveRolls: 31.85, tier: .ss, precision: .exactEnka, weakest: .five),
    ]

    static func grade(_ agent: Int) throws -> BuildGrade {
        let build = try GradingFixtures.build(agent)
        return DiscGradingEngine.grade(build, profile: AgentBuildProfiles.standard[build.agentID])
    }

    @Test(arguments: corpus)
    func realBuildsGradeAsCalibrated(expected: Expected) throws {
        let report = try #require(try Self.grade(expected.agent).report)
        #expect(report.roleClass == expected.role)
        #expect(isClose(report.effectiveRolls, expected.effectiveRolls))
        #expect(report.tier == expected.tier)
        #expect(report.precision == expected.precision)
        #expect(report.weakestSlot.slot == expected.weakest)
    }

    @Test func strongAnomalyAndStrongCRITBuildsShareATierBand() throws {
        let anomaly = try [1261, 1331, 1561].map { try #require(try Self.grade($0).report) }
        let crit = try [1321, 1611].map { try #require(try Self.grade($0).report) }
        #expect(Set((anomaly + crit).map(\.tier)) == [.ss])
        #expect(anomaly.map(\.calibratedCeiling).allSatisfy { isClose($0, 12.8 * 25 / 12) })
        #expect(crit.map(\.calibratedCeiling).allSatisfy { isClose($0, 17.35 * 25 / 12) })
        let naiveAnomaly = anomaly.map { $0.effectiveRolls / 48 }
        let naiveCRIT = crit.map { $0.effectiveRolls / 48 }
        #expect(naiveAnomaly.max()! < naiveCRIT.min()!)
    }

    @Test func everyCapturedBuildGradesOrSaysWhyNot() throws {
        let builds = try GradingFixtures.corpus()
        let grades = builds.map { DiscGradingEngine.grade($0, profile: AgentBuildProfiles.standard[$0.agentID]) }
        #expect(grades.count == 36)
        #expect(grades.compactMap(\.report).count == 19)
        #expect(grades.filter { if case .unbuilt = $0 { true } else { false } }.count == 17)
        #expect(BuildGrade.rosterTier(grades) == .s)
        let fullyLevelled = zip(builds, grades).filter { build, _ in
            build.discs.allSatisfy { disc in disc.rarity.map(DiscRollSteps.maximumLevel(of:)) == disc.level }
        }.map(\.1)
        #expect(fullyLevelled.compactMap(\.report).count == 16)
        #expect(BuildGrade.rosterTier(fullyLevelled) == .ss)
    }

    @Test func theFourLineStartShareIsTheEnkaCorpusShare() throws {
        let discs = try GradingFixtures.corpus().filter { $0.source == .enka }.flatMap(\.discs)
            .filter { $0.rarity == .s && $0.level == 15 }
        let rollTotals = discs.map { disc in
            disc.subs.reduce(0) { total, sub in
                if case .exact(let count) = sub.rolls { total + count } else { total }
            }
        }
        let fourLineStarts = rollTotals.filter { $0 == 4 + 5 }.count
        #expect(discs.count == 36)
        #expect(fourLineStarts == 12)
        #expect(Double(fourLineStarts) / Double(discs.count) == GradingCalibration.fourLineStartShare)
    }
}
