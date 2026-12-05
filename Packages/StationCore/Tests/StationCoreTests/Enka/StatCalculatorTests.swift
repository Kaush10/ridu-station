import Foundation
import Testing
@testable import StationCore

struct StatCalculatorTests {
    let calculator = StatCalculator(tables: .bundled)
    let maxed = StatCalculator.Progression(level: 60, promotion: 6, coreEnhancement: 6)!
    let bigCylinder = EquippedEngine(id: 13112, rarity: .a, level: 60, modification: 5, refinement: 1)

    func soulRock(_ slot: DiscSlot, main: StatAmount, subs: [DiscSubstat]) throws -> DriveDisc {
        try #require(DriveDisc(slot: slot, setID: 31500, rarity: .s, level: 15, main: main, subs: subs))
    }

    @Test func aSetBonusNeedsTwoPiecesOfTheSet() throws {
        let six = try soulRock(.six, main: StatAmount(.defPercent, 48),
                               subs: [DiscSubstat(StatAmount(.flatDEF, 30), rolls: .exact(2))])
        let three = try soulRock(.three, main: StatAmount(.flatDEF, 184),
                                 subs: [DiscSubstat(StatAmount(.critRate, 2.4), rolls: .exact(1))])
        let onePiece = try calculator.stats(for: AgentID(1121), progression: maxed, engine: bigCylinder, discs: [six])
        let twoPieces = try calculator.stats(for: AgentID(1121), progression: maxed, engine: bigCylinder,
                                             discs: [six, three])
        #expect(onePiece[.def] == 1391)
        #expect(onePiece[.atk] == 2389)
        #expect(twoPieces[.def] == 1690)
        #expect(twoPieces[.atk] == 2629)
    }

    @Test(arguments: [(0, 867.0), (3, 1037.0), (6, 1232.0)])
    func benBiggerConvertsDEFToATKByCoreLevel(core: Int, atk: Double) throws {
        let progression = try #require(StatCalculator.Progression(level: 60, promotion: 6, coreEnhancement: core))
        let stats = try calculator.stats(for: AgentID(1121), progression: progression, engine: nil, discs: [])
        #expect(stats[.def] == 724)
        #expect(stats[.atk] == atk)
    }

    @Test func miyabiWithoutGearShowsHerBaseSheet() throws {
        let stats = try calculator.stats(for: AgentID(1091), progression: maxed, engine: nil, discs: [])
        #expect(stats == [
            .hp: 7673, .atk: 880, .def: 606, .impact: 86, .critRate: 5, .critDMG: 50, .penRatio: 0, .pen: 0,
            .energyRegen: 1.2, .anomalyProficiency: 238, .anomalyMastery: 116, .iceDMG: 0,
        ])
    }

    @Test func namesWhatTheTablesAreMissing() throws {
        let unknownSet = try #require(DriveDisc(slot: .one, setID: 99900, rarity: .s, level: 15,
                                                main: StatAmount(.flatHP, 2200), subs: []))
        let unknownSetTwo = try #require(DriveDisc(slot: .two, setID: 99900, rarity: .s, level: 15,
                                                   main: StatAmount(.flatATK, 316), subs: []))
        #expect(throws: StatCalculator.MissingData.agent(AgentID(9999))) {
            try calculator.stats(for: AgentID(9999), progression: maxed, engine: nil, discs: [])
        }
        #expect(throws: StatCalculator.MissingData.engine(99999)) {
            try calculator.stats(for: AgentID(1091), progression: maxed,
                                 engine: EquippedEngine(id: 99999, rarity: .s, level: 60, modification: 5,
                                                        refinement: 1),
                                 discs: [])
        }
        #expect(throws: StatCalculator.MissingData.engine(14109)) {
            try calculator.stats(for: AgentID(1091), progression: maxed,
                                 engine: EquippedEngine(id: 14109, rarity: .s, level: 61, modification: 5,
                                                        refinement: 1),
                                 discs: [])
        }
        #expect(throws: StatCalculator.MissingData.discSet(99900)) {
            try calculator.stats(for: AgentID(1091), progression: maxed, engine: nil,
                                 discs: [unknownSet, unknownSetTwo])
        }
    }

    @Test func progressionRejectsLevelsTheGameDoesNotHave() {
        #expect(StatCalculator.Progression(level: 61, promotion: 6, coreEnhancement: 6) == nil)
        #expect(StatCalculator.Progression(level: 60, promotion: 0, coreEnhancement: 6) == nil)
        #expect(StatCalculator.Progression(level: 60, promotion: 6, coreEnhancement: 7) == nil)
        #expect(StatCalculator.Progression(level: 1, promotion: 1, coreEnhancement: 0)?.level == 1)
    }
}
