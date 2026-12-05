import Foundation
import StationCore
import Testing
@testable import StationPublicUI

@MainActor
struct PullsBoardTests {
    private func board(_ scene: PublicFixtureScene) async throws -> PullsBoard {
        PullsBoard(try await openScene(scene).inputs)
    }

    @Test func theReadoutAndPlannerReadAsPaperDrawsThem() async throws {
        let board = try await board(.pulls)

        #expect(board.readout == "84 PULLS · PITY 62 · GUAR.")
        #expect(board.lip == .unlit)
        #expect(board.pitySource == "Signal Search · Dec 2")
        #expect(board.dials.map { [$0.title, "\($0.pity)", $0.caption, $0.keyTitle] }
            == [["Agent", "62", "28 to go", "Guaranteed"], ["W-Engine", "12", "68 to go", "75/25"]])
        #expect(board.bangboo.percent == 100)
        #expect(board.bangboo.caption == "28 Boopons reach 80")
        #expect([board.wallet.now, board.wallet.byHorizon] as [Int] == [84, 134])
        #expect(board.wallet.setLabel == "You set it · Dec 3")
        #expect(board.wallet.marks.map(\.text) == ["Today", "Phase 2", "Dec 31"])
        #expect(board.alert == nil)
        #expect(board.pityNote == nil)
        #expect(board.shortfall == nil)
    }

    @Test func eachTargetReadsItsOddsByTheHorizon() async throws {
        let board = try await board(.pulls)

        #expect(board.targets.map { "\($0.number) \($0.name) \($0.percent)%" }
            == ["1 Lighter 100%", "2 Blazing Laurel 92%", "3 Sunbringer 28%"])
        #expect(board.targets.map(\.detail) == [
            "50% by 15 · 95% by 20 · guaranteed",
            "50% by 71 · 95% by 139 · 75/25",
            "Phase 2 · 50% by 156 · 95% by 248",
        ])
        #expect(board.targets.map(\.tone) == [.green, .text, .amber])
        #expect(board.targets.map(\.canMarkPulled) == [true, false, false])
        #expect(board.targets.map(\.bannerNote) == ["On banner · 7d 14h", "On banner · 7d 14h", "Opens Dec 12"])
    }

    @Test func theHeadCountsThePhaseAndThePulls() async throws {
        let head = try #require(try await board(.pulls).head)

        #expect(head.phaseLabel == "V3.4 · PHASE 1")
        #expect(PullsFormat.span(head.left) == "7d 14h")
        #expect([head.nextLabel, head.nextDay] == ["PHASE 2", "Dec 12"])
        #expect(head.pair.map { "\($0.name) · \($0.detail)" } == ["Lighter · Target 1 · 100%", "Miyabi · Ice Anomaly"])
        #expect(head.ruler?.marks.map(\.text) == ["Dec 2", "Now", "Dec 12", "Ends Jan 8"])
        #expect([head.pullsNow, head.byHorizon, head.added] as [Int] == [84, 134, 50])
    }

    @Test func theIncomeLinesAddUpToTheForecast() async throws {
        let income = try await board(.pullsUnlinked).income

        #expect(income.title == "BY DEC 31")
        #expect(income.added == 50)
        #expect(income.planLabel == "F2P plan")
        #expect(income.total == "8,040 Polychromes")
        #expect(income.lines.map { "\($0.title) | \($0.rule) | \($0.amount)" } == [
            "Dailies | 28 days × 60 | 1,680",
            "Hollow Zero | 5 weeks × 160 | 800",
            "Shiyu Defense | 3 cycles × 720 | 2,160",
            "Deadly Assault | 3 cycles × 300 | 900",
            "Check-in | 3 rewards × 20 | 60",
            "Scratch card | 28 days × 5 | 140",
            "Livestream | 1 code set × 300 | 300",
            "Events | estimate | ≈ 2,000",
        ])
        #expect(income.asksToLink)
    }

    @Test func todaysClaimsLeaveTheForecastOnlyOnceTheWalletHoldsThem() async throws {
        let station = try await openScene(.pulls)
        var inputs = station.inputs
        let uid = try #require(inputs.uid)
        #expect(PullsBoard(inputs).income.lines.first?.rule == "28 days × 60")

        inputs.archive.plans.update(for: uid) {
            $0.setWallet(PullWallet(polychromes: 12_480, encryptedMasterTapes: 6, masterTapes: 14, boopons: 28)!,
                         at: america(12, 4, 9, 41))
        }
        let board = PullsBoard(inputs)

        #expect(board.income.lines.first?.rule == "27 days × 60")
        #expect(board.wallet.byHorizon == 133)
    }

    @Test func theLipLightsWhenATargetsBannerClosesInsideFortyEightHours() async throws {
        var inputs = try await openScene(.pullsUrgent).inputs
        let ends = america(12, 11, 23, 59, 59)

        inputs.now = ends.addingTimeInterval(-47 * 3600)
        let near = PullsBoard(inputs)
        inputs.now = ends.addingTimeInterval(-49 * 3600)
        let far = PullsBoard(inputs)

        #expect(near.lip == .amber)
        #expect(near.alert?.title == "Lighter's banner ends in 47 h")
        #expect(far.lip == .unlit)
        #expect(far.alert == nil)
    }

    @Test func theUrgentSceneLeadsWithTheClosingBanner() async throws {
        let board = try await board(.pullsUrgent)

        #expect(board.lip == .amber)
        #expect(board.alert?.title == "Lighter's banner ends in 38 h")
        #expect(board.alert?.detail == "Target 1 · 84 pulls cover it · Fri Dec 11")
    }

    @Test func softAndHardPityWarmTheDialAndTheLip() async throws {
        let soft = try await board(.pullsSoftPity), hard = try await board(.pullsHardPity)

        #expect(soft.readout == "84 PULLS · PITY 86 · GUAR.")
        #expect(soft.lip == .amber)
        #expect(soft.dials[0].verdict == .soft)
        #expect(soft.dials[0].caption == "4 to go")
        guard case .soft(_, let softTitle, let softDetail) = soft.pityNote else {
            Issue.record("No soft pity note")
            return
        }
        #expect([softTitle, softDetail] == ["Lighter within 4 pulls", "Odds climb every pull past 74"])

        #expect(hard.dials[0].verdict == .hard)
        #expect(hard.dials[0].caption == "Next pull")
        guard case .hard(_, let hardTitle, let hardDetail) = hard.pityNote else {
            Issue.record("No hard pity note")
            return
        }
        #expect([hardTitle, hardDetail] == ["Next pull is Lighter", "Hard pity · 7d 14h left"])
    }

    @Test func aShortfallNamesThePullsAndWhatEachPlanAdds() async throws {
        let short = try #require(try await board(.pullsShortfall).shortfall)
        let covered = try #require(try await board(.pullsShortfallClosed).shortfall)

        #expect(short.title == "Short by Dec 31")
        #expect(short.detail == "Lighter for sure and Blazing Laurel at 80% odds take 83")
        #expect([short.figure, short.unit] == ["+3", "pulls needed"])
        #expect(short.suggestions.map { "\($0.title) \($0.figure) \($0.included)" }
            == ["Inter-Knot Pass from today +17 false", "City Fund, Growth tier +6 false"])
        #expect(covered.title == "Covered by Dec 31")
        #expect(covered.detail == "Lighter for sure and Blazing Laurel at 80% odds take 83 of 103")
        #expect([covered.figure, covered.unit] == ["+23", "pulls added"])
        #expect(covered.suggestions.map(\.included) == [true, true])
        #expect(try await board(.pullsShortfall).lip == .amber)
        #expect(try await board(.pullsShortfallClosed).lip == .unlit)
    }

    @Test func aColdStartAsksForTheHistory() async throws {
        let board = try await board(.pullsColdStart)

        #expect(board.readout == "0 PULLS · PITY 0 · 50/50")
        #expect(board.pityNote == .coldStart)
        #expect(board.wallet.setLabel == "Not set")
        #expect(board.targets.isEmpty)
        #expect(board.targetHint == "Lighter, Miyabi on now")
        #expect(board.history == nil)
    }

    @Test func theBannersOnNowAndNextOfferTheirAgents() async throws {
        let board = try await board(.pulls)
        let onNow = try #require(board.onNow), next = try #require(board.next)

        #expect(onNow.detail == "Phase 1 · until Dec 11")
        #expect(onNow.cards.map { "\($0.agent.name) \($0.agent.target ?? "-") \($0.wEngine?.name ?? "-") \($0.wEngine?.target ?? "-")" }
            == ["Lighter Target 1 Blazing Laurel Target 2", "Miyabi - Hailstorm Shrine -"])
        #expect([onNow.aRankTitle, onNow.aRankDetail] == ["Pulchra and Anby", "Featured A-rank on both"])
        #expect([next.title, next.detail] == ["Phase 2", "Dec 12 – Jan 8"])
        #expect(next.rows.map { "\($0.agent.name) \($0.banner) \($0.addable?.description ?? "queued")" }
            == ["Sunbringer Burning Night Into Day queued", "Robin Radiant Timbre M0"])
    }

    @Test func theHistorySummaryScoresTheExclusiveChannel() async throws {
        let history = try #require(try await board(.pulls).history)

        #expect(history.keptLabel == "1,284 pulls kept")
        #expect([history.won, history.played] as [Int] == [4, 6])
        #expect(history.average.map { ($0 * 10).rounded() / 10 } == 69.4)
        #expect(history.percentile == 37)
    }
}

@MainActor
struct PullsHistoryBoardTests {
    @Test func theExclusiveChannelReadsItsLuckAndEveryS() async throws {
        let board = PullsHistoryBoard(try await openScene(.pulls).inputs, channel: .exclusive)

        #expect(board.subtitle == "1,284 pulls · since Jun 2025")
        #expect(board.stats.map { "\($0.title) \($0.figure)\($0.unit ?? "") · \($0.detail)" }
            == ["50/50 win rate 67% · 4 of 6 · rates say 50", "Avg S-rank pity 69.4 · Rates say 62.3"])
        #expect(board.stats.map(\.tone) == [.green, .amber])
        #expect(board.percentile == 37)
        #expect(board.narrative == "Your 50/50s ran lucky, but S-ranks came 7 pulls late on average. "
            + "Exact odds at the published rates for your 548 pulls.")
        #expect(board.rowsMeta == "7 in 548 pulls")
        #expect(board.rows.map { "\($0.date) \($0.year) \($0.name) \($0.outcome) \($0.pity)" } == [
            "NOV 14 2026 Lycaon Lost the 50/50 81", "OCT 22 2026 Harumasa Won the 50/50 67",
            "AUG 9 2026 Yixuan Guaranteed 76", "JUL 2 2026 Rina Lost the 50/50 74",
            "MAY 21 2026 Miyabi Won the 50/50 71", "FEB 9 2026 \u{4a}ane Won the 50/50 45",
            "NOV 30 2025 Ye Shunguang Won the 50/50 72",
        ])
        #expect(board.rows.map(\.tone) == [.amber, .green, .amber, .amber, .green, .green, .green])
        #expect(board.rows.filter(\.firstBeyondHoYo).map(\.name) == ["Miyabi"])
        #expect(board.keptSince == "Jun 4")
    }

    @Test func aChannelWithoutAFiftyFiftyCountsItsSRanks() async throws {
        let board = PullsHistoryBoard(try await openScene(.pulls).inputs, channel: .stable)

        #expect(board.stats.first.map { "\($0.title) \($0.figure) \($0.detail)" } == "S-ranks 5 in 392 pulls")
        #expect(board.rows.map(\.outcome) == Array(repeating: "S-rank", count: 5))
        #expect(board.rows.filter(\.firstBeyondHoYo).map(\.name) == ["Grace"])
        #expect(board.narrative == "S-ranks came 8 pulls late on average. "
            + "Exact odds at the published rates for your 392 pulls.")
    }
}

@MainActor
struct PullsMarkPulledTests {
    @Test func markingPulledStartsAtTheMedianAndShowsWhatChanges() async throws {
        let station = try await openScene(.pulls)
        let lighter = try #require(PullTarget(agent: AgentID(1161), copy: .mindscape(0)))
        let mark = try #require(PullsMarkPulled(station.inputs, target: lighter))

        #expect(mark.range == 63...90)
        #expect(mark.medianPity == 77)
        #expect(mark.detail == "Exclusive channel · guaranteed")
        #expect(mark.caption(at: 76) == ("Got Lighter on pity", "14 pulls after 62"))
        #expect(mark.changes(at: 76).map { "\($0.title) \($0.before) → \($0.after)" }
            == ["Agent pity 62 → 0", "Next S-rank Guaranteed → 50/50", "Pulls in hand 84 → 70"])
    }

    @Test func markingPulledSpendsThePullsAndMovesTheQueueOn() async throws {
        let station = try await openScene(.pulls)
        let lighter = try #require(PullTarget(agent: AgentID(1161), copy: .mindscape(0)))

        await station.markPulled(lighter, pityAtPull: 76)
        let board = PullsBoard(station.inputs)

        #expect(board.readout == "70 PULLS · PITY 0 · 50/50")
        #expect(board.targets.map(\.name) == ["Blazing Laurel", "Sunbringer"])
        #expect(board.pitySource == "Set by hand · Dec 4")
    }

    @Test func theDialKeysStepPityAndFlipTheGuarantee() async throws {
        let station = try await openScene(.pulls)

        await station.stepPity(on: .exclusive, by: 1)
        await station.stepPity(on: .wEngine, by: -1)
        await station.toggleGuarantee(on: .exclusive)
        let board = PullsBoard(station.inputs)

        #expect(board.readout == "84 PULLS · PITY 63 · 50/50")
        #expect(board.dials.map(\.pity) == [63, 11])
        #expect(board.dials[0].keyTitle == "50/50")
    }

    @Test func pityStopsOneShortOfHardPity() async throws {
        let station = try await openScene(.pullsHardPity)

        await station.stepPity(on: .exclusive, by: 1)

        #expect(PullsBoard(station.inputs).dials[0].pity == 89)
    }
}
