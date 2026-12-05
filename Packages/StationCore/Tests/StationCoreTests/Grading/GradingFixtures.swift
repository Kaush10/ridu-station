import Foundation
import Testing
@testable import StationCore

enum GradingFixtures {
    static let enkaAgents = [1091, 1261, 1371, 1561, 1581, 1611]

    static func build(_ id: Int) throws -> AgentBuild {
        try JSONDecoder().decode(AgentBuild.self, from: Fixture.data("Grading/corpus/\(id).json"))
    }

    static func corpus() throws -> [AgentBuild] {
        let folder = Fixture.url("Grading/corpus")
        return try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }
            .map { try JSONDecoder().decode(AgentBuild.self, from: Data(contentsOf: $0)) }
            .sorted { $0.agentID < $1.agentID }
    }

    static func disc(_ slot: DiscSlot, set: Int = 31000, rarity: Rarity? = .s, level: Int = 15, main: StatKind,
                     mainValue: Double = 1, _ subs: [(StatKind, Double, SubstatRolls)]) -> DriveDisc? {
        DriveDisc(slot: slot, setID: set, rarity: rarity, level: level, main: StatAmount(main, mainValue),
                  subs: subs.map { DiscSubstat(StatAmount($0.0, $0.1), rolls: $0.2) })
    }

    static func withoutRollCounts(_ build: AgentBuild) -> AgentBuild? {
        let discs = build.discs.compactMap { disc in
            DriveDisc(slot: disc.slot, setID: disc.setID, rarity: disc.rarity, level: disc.level, main: disc.main,
                      subs: disc.subs.map { DiscSubstat($0.amount, rolls: .unknown) })
        }
        return AgentBuild(agentID: build.agentID, source: .hoyolab, level: build.level, mindscape: build.mindscape,
                          engine: build.engine, discs: discs, skills: build.skills, stats: build.stats)
    }

    static func replacing(_ build: AgentBuild, with discs: [DriveDisc], stats: StatSheet? = nil) -> AgentBuild? {
        let swapped = Set(discs.map(\.slot))
        return AgentBuild(agentID: build.agentID, source: build.source, level: build.level,
                          mindscape: build.mindscape, engine: build.engine,
                          discs: build.discs.filter { !swapped.contains($0.slot) } + discs,
                          skills: build.skills, stats: stats ?? build.stats)
    }
}

func isClose(_ value: Double?, _ expected: Double, within tolerance: Double = 1e-9) -> Bool {
    guard let value else { return false }
    return abs(value - expected) <= tolerance
}

func matches(_ adjustments: [BuildGrade.Adjustment], _ expected: [(BuildGrade.Adjustment.Reason, Double)]) -> Bool {
    adjustments.count == expected.count && zip(adjustments, expected).allSatisfy { actual, wanted in
        actual.reason == wanted.0 && isClose(actual.effectiveRolls, wanted.1)
    }
}
