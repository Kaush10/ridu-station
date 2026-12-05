#if DEBUG
import Foundation
import StationCore

extension PublicFixture {
    enum EndgameHistory {
        case none
        case season
        case firstRead
    }

    struct EndgameFiles {
        var shiyu = "endgame-shiyu.json"
        var shiyuPrevious = "endgame-shiyu-previous.json"
        var assault = "endgame-assault.json"
        var assaultPrevious = "endgame-assault-previous.json"
    }

    static let pompeyTeam = [1371, 1391, 1411]
    static let butcherTeam = [1091, 1221, 1311]
    static let typhonTeam = [1261, 1331, 1361]
    static let paperboo = 53005, penguinboo = 53001

    private static let agentFacts: [Int: (Attribute, Rarity)] = [
        1371: (.ether, .s), 1391: (.fire, .s), 1411: (.physical, .s), 1091: (.ice, .s), 1221: (.electric, .s),
        1311: (.ether, .s), 1261: (.physical, .s), 1331: (.ether, .s), 1361: (.electric, .s),
    ]

    static func team(_ agents: [Int], _ bangboo: Int) -> EndgameTeam {
        EndgameTeam(agents: agents.map { id in
            EndgameAgent(id: AgentID(id), level: 60, rarity: agentFacts[id]?.1, attribute: agentFacts[id]?.0,
                         mindscape: 0, icon: URL(string: "https://art.stationpublic.invalid/role/\(id).png"))
        }, bangboo: EndgameBangboo(id: bangboo, level: 60, rarity: .a,
                                   icon: URL(string: "https://art.stationpublic.invalid/bangboo/\(bangboo).png")))
    }

    static func run(_ boss: String, _ stars: Int, _ score: Int, _ agents: [Int], _ bangboo: Int) -> AssaultCycle.Run {
        let slug = boss.split(separator: " ").last.map { $0.lowercased() } ?? boss
        return AssaultCycle.Run(boss: boss, stars: stars, score: score,
                                bossArt: URL(string: "https://art.stationpublic.invalid/boss/\(slug).png"),
                                team: team(agents, bangboo))
    }

    static var keptAssault: [AssaultCycle] {
        let quiet = [(5, 23, 3, 5_200), (6, 6, 3, 5_800), (6, 20, 4, 6_100), (7, 4, 4, 6_600), (7, 18, 4, 7_000),
                     (8, 1, 4, 7_300)]
        let older = quiet.enumerated().map { index, cycle in
            AssaultCycle(id: 1010 + index, opens: at(day: cycle.1, hour: 4, minute: 0, month: cycle.0),
                         closes: at(day: cycle.1, hour: 4, minute: 0, month: cycle.0).addingTimeInterval(14 * 86_400),
                         stars: cycle.2, score: cycle.3, runs: [])
        }
        let fought: [(Int, Int, [AssaultCycle.Run])] = [
            (8, 15, [run("Dead End Butcher", 2, 3_600, butcherTeam, penguinboo),
                     run("Nineveh", 2, 4_050, [1371, 1391], paperboo)]),
            (8, 29, [run("Corrupted Overlord Pompey", 2, 4_700, pompeyTeam, paperboo),
                     run("Hati", 2, 3_950, [1091, 1311], penguinboo)]),
            (9, 12, [run("Dead End Butcher", 2, 3_900, butcherTeam, penguinboo),
                     run("Miasma Priest", 2, 4_300, [1371, 1411], paperboo)]),
            (9, 26, [run("Corrupted Overlord Pompey", 3, 5_100, pompeyTeam, paperboo),
                     run("Hati", 3, 5_050, butcherTeam, penguinboo)]),
            (10, 10, [run("Nineveh", 3, 5_300, [1371, 1391], paperboo),
                      run("Miasma Priest", 3, 5_150, butcherTeam, penguinboo),
                      run("Hati", 1, 2_400, [1261, 1331], 53002)]),
            (10, 24, [run("Dead End Butcher", 3, 4_250, butcherTeam, penguinboo),
                      run("Nineveh", 3, 6_630, [1371, 1411], paperboo),
                      run("Miasma Priest", 2, 5_500, [1261, 1331], 53002)]),
            (11, 7, [run("Typhon Destroyer", 2, 4_200, typhonTeam, 53002),
                     run("Nineveh", 2, 4_900, pompeyTeam, paperboo),
                     run("Hati", 2, 4_450, butcherTeam, penguinboo)]),
        ]
        let recent = fought.enumerated().map { index, cycle in
            let opens = at(day: cycle.1, hour: 4, minute: 0, month: cycle.0)
            return AssaultCycle(id: 1016 + index, opens: opens, closes: opens.addingTimeInterval(14 * 86_400),
                                stars: cycle.2.reduce(0) { $0 + $1.stars }, score: cycle.2.reduce(0) { $0 + $1.score },
                                runs: cycle.2)
        }
        return older + recent
    }

    static var keptShiyu: [ShiyuCycle] {
        let scores: [(Int, Int, ShiyuCycle.Rating, Int)] = [
            (5, 29, .s, 31_200), (6, 12, .s, 32_050), (6, 26, .s, 32_900), (7, 10, .s, 33_400), (7, 24, .s, 34_100),
            (8, 7, .s, 34_800), (8, 21, .s, 35_300), (9, 4, .s, 36_200), (9, 18, .s, 36_900), (10, 2, .s, 37_400),
            (10, 16, .s, 39_100), (10, 30, .sPlus, 41_020), (11, 13, .sPlus, 40_300),
        ]
        return scores.enumerated().map { index, cycle in
            let opens = at(day: cycle.1, hour: 4, minute: 0, month: cycle.0)
            let sides = index < 7 ? [] : [
                ShiyuCycle.Node(score: cycle.3 * 52 / 100, clearSeconds: 110, team: team(butcherTeam, penguinboo)),
                ShiyuCycle.Node(score: cycle.3 - cycle.3 * 52 / 100, clearSeconds: 128, team: team(pompeyTeam, paperboo)),
            ]
            return ShiyuCycle(id: 62018 + index, opens: opens, closes: opens.addingTimeInterval(14 * 86_400 - 1),
                              outcome: .cleared(rating: cycle.2, frontier: 7, score: cycle.3),
                              frontiers: sides.isEmpty ? [] : [.init(number: 5, isCritical: true, rating: cycle.2,
                                                                     clearedAt: nil, nodes: sides)])
        }
    }

    static func seedEndgame(_ history: EndgameHistory, into archive: inout PublicArchive) {
        let firstRead = at(day: 1, hour: 8, minute: 0, month: 6)
        switch history {
        case .none:
            return
        case .season:
            for cycle in keptShiyu {
                archive.endgame.recordShiyuRead([cycle], for: role.uid,
                                                readAt: max(firstRead, cycle.opens.addingTimeInterval(30 * 3600)))
            }
            for cycle in keptAssault {
                archive.endgame.recordAssaultRead([cycle], for: role.uid,
                                                  readAt: max(firstRead, cycle.opens.addingTimeInterval(30 * 3600)))
            }
        case .firstRead:
            let readAt = at(day: 30, hour: 10, minute: 0, month: 11)
            let shiyu = [(62031, at(day: 27, hour: 4, minute: 0, month: 11)), (62030, at(day: 13, hour: 4, minute: 0, month: 11))]
            archive.endgame.recordShiyuRead(shiyu.map { id, opens in
                ShiyuCycle(id: id, opens: opens, closes: opens.addingTimeInterval(14 * 86_400 - 1), outcome: .notAttempted)
            }, for: role.uid, readAt: readAt)
            let assault = [(1023, at(day: 21, hour: 4, minute: 0, month: 11)), (1022, at(day: 7, hour: 4, minute: 0, month: 11))]
            archive.endgame.recordAssaultRead(assault.map { id, opens in
                AssaultCycle(id: id, opens: opens, closes: opens.addingTimeInterval(14 * 86_400), stars: 0, score: 0, runs: [])
            }, for: role.uid, readAt: readAt)
        }
    }

    nonisolated static var endgameCatalog: CatalogEndgame {
        func day(_ month: Int, _ day: Int) -> Date {
            EventTime.WallClock(year: 2026, month: month, day: day, hour: 4, minute: 0, second: 0)!
                .instant(atUTCOffset: -5 * 3600)
        }
        return CatalogEndgame(
            bosses: [
                .init(name: "Corrupted Overlord Pompey", shortName: "Pompey", weaknesses: [.fire]),
                .init(name: "Dead End Butcher", weaknesses: [.ice]),
                .init(name: "Typhon Destroyer", weaknesses: [.electric]),
                .init(name: "Dullahan", weaknesses: [.physical]),
                .init(name: "Black Veil Marionette", shortName: "Marionette", weaknesses: [.ether]),
                .init(name: "Abyssal Enforcer", weaknesses: [.ice]),
            ],
            assaultLineups: [
                .init(opens: day(11, 21), closes: day(12, 5),
                      bosses: ["Corrupted Overlord Pompey", "Dead End Butcher", "Typhon Destroyer"]),
                .init(opens: day(12, 7), closes: day(12, 19),
                      bosses: ["Dullahan", "Black Veil Marionette", "Abyssal Enforcer"]),
            ],
            shiyuWindows: [
                .init(opens: day(11, 27), closes: day(12, 11).addingTimeInterval(-1)),
                .init(opens: day(12, 11), closes: day(12, 25).addingTimeInterval(-1)),
            ])
    }
}
#endif
