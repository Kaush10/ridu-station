import Foundation
import Testing
@testable import StationCore

struct BuildSnapshotAmountTests {
    let baselineDay = Date(timeIntervalSince1970: 1_795_000_000)
    let firstPositiveOverflow = -Double(Int64.min) / 10_000

    func build(main: Double, sub: Double) throws -> AgentBuild {
        let disc = try #require(GradingFixtures.disc(.one, main: .flatHP, mainValue: main, [
            (.critRate, sub, .exact(1)),
        ]))
        return try #require(AgentBuild(agentID: AgentID(1371), source: .enka, level: 60, mindscape: 0,
                                       engine: nil, discs: [disc], skills: [:], stats: [:]))
    }

    func snapshot(_ build: AgentBuild) -> BuildSnapshot {
        BuildSnapshot(build: build, grade: DiscGradingEngine.grade(build, profile: nil), takenAt: baselineDay)
    }

    @Test func representableAmountsKeepTheirRoundedDecimalTokens() throws {
        let cases: [(Double, Double, String)] = [
            (0, -0.0, "flatHP:0 critRate:0"),
            (1.23456, -0.03125, "flatHP:12346 critRate:-313"),
            (-firstPositiveOverflow, firstPositiveOverflow.nextDown,
             "flatHP:-9223372036854775808 critRate:9223372036854774784"),
        ]
        for (main, sub, tokens) in cases {
            let current = try build(main: main, sub: sub)
            #expect(BuildSnapshot.canonicalText(of: current) == "engine -\ndisc 1 31000 S 15 \(tokens)\nskills ")
            let saved = snapshot(current)
            #expect(snapshot(current).contentHash == saved.contentHash)
        }
    }

    @Test func extremeMainAndSubstatAmountsHaveDistinctRepeatableHashes() throws {
        let values: [Double] = [
            0, firstPositiveOverflow, 1e15, -1e15, .greatestFiniteMagnitude, -.greatestFiniteMagnitude,
            .infinity, -.infinity, .nan,
        ]
        var mainHashes = Set<String>()
        var subHashes = Set<String>()
        for value in values {
            let main = try build(main: value, sub: 2.4)
            let sub = try build(main: 2200, sub: value)
            let mainHash = snapshot(main).contentHash
            let subHash = snapshot(sub).contentHash
            #expect(snapshot(main).contentHash == mainHash)
            #expect(snapshot(sub).contentHash == subHash)
            mainHashes.insert(mainHash)
            subHashes.insert(subHash)
        }
        #expect(mainHashes.count == values.count)
        #expect(subHashes.count == values.count)
    }
}
