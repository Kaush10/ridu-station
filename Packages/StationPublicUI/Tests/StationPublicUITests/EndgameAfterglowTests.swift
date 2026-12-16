import Foundation
import StationCore
import Testing
@testable import StationPublicUI

struct EndgameAfterglowTests {
    @Test func firstReadProducesNoPendingAfterglow() async throws {
        let board = EndgameBoard(try await openScene(.endgame).inputs)
        guard case .live(let assault) = board.assault else { throw Unexpected.panel }

        #expect(!assault.afterglow.hasPendingCeremony)
        #expect(assault.afterglow.beats.isEmpty)
        #expect(!assault.afterglow.includesCycleComplete)
        #expect(assault.afterglow.revealedCycleStars == 6)
        #expect(assault.afterglow.revealedCycleScore == 14_920)
    }

    @Test func sealedSceneDetectsNewBestThenThirdStarAndNineOfNine() async throws {
        let board = EndgameBoard(try await openScene(.endgameAfterglowSealed).inputs)
        guard case .live(let assault) = board.assault else { throw Unexpected.panel }

        let plan = assault.afterglow
        #expect(plan.hasPendingCeremony)
        #expect(plan.beats.count == 2)

        let first = try #require(plan.beats.first)
        #expect(first.boss.name == "Typhon Destroyer")
        #expect(first.kind == .newBest)
        #expect(first.previousStars == 1)
        #expect(first.newStars == 3)
        #expect(first.previousScore == 2_820)
        #expect(first.newScore == 8_225)
        #expect(first.deltaScore == 5_405)
        #expect(first.allTimePriorBest == 4_200)

        let second = plan.beats[1]
        #expect(second.boss.name == "Dead End Butcher")
        #expect(second.kind == .thirdStar)
        #expect(second.previousStars == 2)
        #expect(second.newStars == 3)
        #expect(second.previousScore == 4_860)
        #expect(second.newScore == 6_140)
        #expect(second.deltaScore == 1_280)
        #expect(plan.starting(with: second.boss.name).beats == [second, first])
        #expect(assault.change == nil)
        #expect(board.season.assaultBars.last?.score == 14_920)
        #expect(board.season.assaultBars.last?.mark == .stars(6))
        #expect(board.season.assaultBars.first { $0.isBest }?.score == 16_380)

        #expect(plan.includesCycleComplete)
        #expect(plan.baselineCycleScore == 14_920)
        #expect(plan.finalCycleScore == 21_605)
        #expect(plan.lastCycleChange == 8_055)
        #expect(plan.shelfSummary == "First 9 of 9 on the shelf")
        #expect(plan.isSealed(boss: "Typhon Destroyer"))
        #expect(plan.isSealed(boss: "Dead End Butcher"))
        #expect(!plan.isSealed(boss: "Corrupted Overlord Pompey"))
        #expect(plan.revealedCycleStars == 6)
        #expect(plan.revealedCycleScore == 14_920)
    }

    @Test func acknowledgingBeatsPartiallyAndCompletelyIsIdempotentAndSuppressesRepeatCeremony() async throws {
        let station = try await openScene(.endgameAfterglowSealed)
        let initialBoard = EndgameBoard(station.inputs)
        #expect(initialBoard.lip == .amber)
        #expect(initialBoard.headStatus?.mode == .assault(bossStars: [3, 2, 1]))
        guard case .live(let initial) = initialBoard.assault else { throw Unexpected.panel }
        let firstBeat = try #require(initial.afterglow.beats.first)
        let ref = EndgameCycleRef(.assault, initial.cycle.id)
        let sealed = station.inputs
        guard case .assault(let detail) = EndgameCycleDetail(sealed, ref: ref) else { throw Unexpected.panel }
        #expect(detail.cycle.score == 14_920)
        #expect(detail.cycle.stars == 6)
        #expect(detail.cycle.rankPercent == nil)
        #expect(detail.scoreChange == nil)
        #expect(detail.starsChange == nil)
        let share = try #require(EndgameShareCard(sealed, ref: ref))
        #expect(share.assault?.score == 14_920)
        #expect(share.bosses.first { $0.name == firstBeat.boss.name }?.score == 2_820)
        #expect(!share.spotlightIsNewBest)
        #expect(share.cycleChange == nil)
        let teams = EndgameTeamUsage(sealed, mode: .assault)
        #expect(teams.columns.last?.score == 14_920)
        #expect(!teams.rematches.contains { $0.boss == firstBeat.boss.name })

        await station.acknowledgeAssaultBeat(
            boss: firstBeat.boss.name,
            stars: firstBeat.newStars,
            score: firstBeat.newScore,
            isNewBest: firstBeat.kind == .newBest,
            deltaScore: firstBeat.deltaScore,
            cycleID: initial.cycle.id
        )

        guard case .live(let mid) = EndgameBoard(station.inputs).assault else { throw Unexpected.panel }
        #expect(mid.afterglow.beats.count == 1)
        #expect(mid.afterglow.beats.first?.boss.name == "Dead End Butcher")
        #expect(!mid.afterglow.isSealed(boss: "Typhon Destroyer"))
        #expect(mid.afterglow.isNewBest(boss: "Typhon Destroyer"))
        #expect(mid.afterglow.newBestDeltasByKey[EndgameAfterglowRecord.bossKey("Typhon Destroyer")] == 5_405)
        #expect(mid.afterglow.isSealed(boss: "Dead End Butcher"))
        #expect(mid.afterglow.revealedCycleStars == 8)
        #expect(mid.afterglow.revealedCycleScore == 20_325)

        let partial = try #require(EndgameShareCard(station.inputs, ref: ref))
        #expect(partial.assault?.score == 20_325)
        #expect(partial.assault?.stars == 8)
        #expect(partial.cycleChange == nil)
        #expect(partial.spotlightDelta == 5_405)
        let secondBeat = try #require(mid.afterglow.beats.first)
        await station.acknowledgeAssaultBeat(
            boss: secondBeat.boss.name,
            stars: secondBeat.newStars,
            score: secondBeat.newScore,
            isNewBest: secondBeat.kind == .newBest,
            deltaScore: secondBeat.deltaScore,
            cycleID: mid.cycle.id
        )
        guard case .live(let finale) = EndgameBoard(station.inputs).assault else { throw Unexpected.panel }
        #expect(finale.afterglow.hasPendingCeremony)
        #expect(finale.afterglow.beats.isEmpty)
        #expect(finale.afterglow.revealTitle == "9 of 9 ready")
        await station.acknowledgeAssaultCycleComplete(cycleID: mid.cycle.id)

        let finalBoard = EndgameBoard(station.inputs)
        guard case .live(let done) = finalBoard.assault else { throw Unexpected.panel }
        #expect(!done.afterglow.hasPendingCeremony)
        #expect(done.afterglow.beats.isEmpty)
        #expect(!done.afterglow.includesCycleComplete)
        #expect(done.afterglow.isNewBest(boss: "Typhon Destroyer"))
        #expect(done.afterglow.revealedCycleStars == 9)
        #expect(done.afterglow.revealedCycleScore == 21_605)
        let revealed = try #require(EndgameShareCard(station.inputs, ref: ref))
        #expect(revealed.assault?.score == 21_605)
        #expect(revealed.cycleChange == 8_055)
        #expect(EndgameTeamUsage(station.inputs, mode: .assault).rematches.contains { $0.score == 8_225 })
        #expect(finalBoard.lip == .green)
        #expect(finalBoard.headStatus?.mode == .assault(bossStars: [3, 3, 3]))
    }

    @Test func subsequentNineOfNineCycleCountsOrdinalOnShelf() async throws {
        var inputs = try await openScene(.endgameAfterglowSealed).inputs
        let uid = try #require(inputs.uid)
        let earlierNine = AssaultCycle(
            id: 1021,
            opens: america(10, 24, 4, 0),
            closes: america(11, 7, 4, 0),
            stars: 9,
            score: 19_100,
            runs: [
                .init(boss: "Dead End Butcher", stars: 3, score: 6_200),
                .init(boss: "Nineveh", stars: 3, score: 6_630),
                .init(boss: "Miasma Priest", stars: 3, score: 6_270),
            ]
        )
        inputs.archive.endgame.recordAssaultRead([earlierNine], for: uid, readAt: inputs.now)

        guard case .live(let assault) = EndgameBoard(inputs).assault else { throw Unexpected.panel }
        #expect(assault.afterglow.shelfSummary == "2nd 9 of 9 on the shelf")
    }

    @Test func cycleResetClearsPreviousCycleNewBestTag() async throws {
        let board = EndgameBoard(try await openScene(.endgameNewReset).inputs)
        guard case .live(let assault) = board.assault else { throw Unexpected.panel }

        #expect(!assault.afterglow.hasPendingCeremony)
        #expect(assault.afterglow.newBestKeys.isEmpty)
        #expect(assault.afterglow.revealedCycleStars == 0)
    }

    @Test func trophyShareCardCarriesAfterglowSpotlightAndDimensions() async throws {
        let inputs = try await openScene(.endgameTrophyShare).inputs
        let card = try #require(EndgameShareCard(inputs, ref: EndgameCycleRef(.assault, 1023)))

        #expect(card.assault?.stars == 9)
        #expect(card.assault?.score == 21_605)
        #expect(card.cycleChange == 8_055)
        #expect(card.spotlightBoss?.name == "Typhon Destroyer")
        #expect(card.spotlightDelta == 5_405)
        #expect(card.spotlightIsNewBest)
        #expect(card.stickerAgentIDs.contains(AgentID(1261)))
        #expect(EndgameTrophyCardView.exportWidth == 1080)
        #expect(EndgameTrophyCardView.exportHeight == 1350)
    }

    @Test func riduStrollTeamStickerCastingResolvesByAgentAndFallsBackCleanly() async throws {
        let station = try await openScene(.endgameTrophyShare)
        await station.loadRiduStroll()

        let companion = station.inputs.companion
        #expect(companion.sticker(for: [AgentID(1261), AgentID(1331), AgentID(1361)], slot: .celebration)?.id == "5071")
        #expect(companion.sticker(for: [AgentID(1261), AgentID(1331), AgentID(1361)], slot: .trophyCorner)?.id == "5072")
        #expect(companion.sticker(for: [AgentID(1371), AgentID(1391), AgentID(1411)], slot: .celebration)?.id == "8896")
        #expect(companion.sticker(for: [AgentID(1371), AgentID(1391), AgentID(1411)], slot: .trophyCorner)?.id == "8893")
        #expect(companion.sticker(for: [AgentID(9999)], slot: .celebration) == nil)
        #expect(PublicCompanionState().stickerURL(for: [AgentID(1261)], slot: .celebration) == nil)
    }

    enum Unexpected: Error {
        case panel
    }
}
