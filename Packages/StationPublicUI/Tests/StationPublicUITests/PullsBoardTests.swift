import Foundation
import StationCore
import Testing
@testable import StationPublicUI

@MainActor
struct PullsBoardTests {
    private func board(_ scene: PublicFixtureScene) async throws -> PullsBoard {
        await PullsBoard(try await openScene(scene).inputs)
    }

    @Test func planEditorOpensTheAvatarTabForItsEntry() {
        #expect(PullsPlanEditor.Mode(.unreleased, avatar: .none) == .chibi)
        #expect(PullsPlanEditor.Mode(.catalog, avatar: .none) == .catalog)
        #expect(PullsPlanEditor.Mode(.new, avatar: .none) == .empty)
        #expect(PullsPlanEditor.Mode(.edit(UUID()), avatar: .agent(AgentID(1161))) == .catalog)
    }

    @Test func chibiCaptionsDistinguishStickersWithinAndAcrossPacks() {
        let pack = "Zenless Zone Zero Ridu Stroll Sticker Pack "
        #expect(PullsPlanEditor.stickerCaption(pack: pack + "1", sort: 2) == "Pack 1 · 3")
        #expect(PullsPlanEditor.stickerCaption(pack: pack + "1", sort: 14) == "Pack 1 · 15")
        #expect(PullsPlanEditor.stickerCaption(pack: pack + "2", sort: 14) == "Pack 2 · 15")
    }

    @Test func walletHighlightsIncomeOnlyForAFutureHorizon() async throws {
        let station = try await openScene(.pulls)
        let today = station.pullsBoard().farming.today
        #expect(station.pullsBoard(horizon: today).wallet.selectedIncome == nil)
        #expect(station.pullsBoard(horizon: today.adding(days: 1)).wallet.selectedIncome == .f2p)
    }

    @Test func theReadoutAndPlannerReadAsPaperDrawsThem() async throws {
        let board = try await board(.pulls)

        #expect(board.overview.budget == 84)
        #expect(board.overview.pity == "Pity 62 · Guaranteed")
        #expect(board.lip == .unlit)
        #expect(board.pitySource.hasPrefix("Synced · "))
        #expect(board.dials.map { [$0.title, "\($0.pity)", $0.caption, $0.keyTitle] }
            == [["Agent", "62", "28 to go", "Guaranteed"], ["W-Engine", "12", "68 to go", "75/25"]])
        #expect(board.bangboo.percent == 100)
        #expect(board.bangboo.caption == "28 Boopons reach 80")
        #expect([board.wallet.now, board.wallet.byHorizon] as [Int] == [84, 134])
        #expect(board.wallet.setLabel == "You set it · Dec 3")
        #expect(board.alert == nil)
        #expect(board.pityNote == nil)
    }

    @Test func largestSavedWalletCanBeProjectedAndScrubbedToTheEnd() async throws {
        let station = try await openScene(.pulls)
        let wallet = try #require(PullWallet(polychromes: .max, encryptedMasterTapes: .max, boopons: .max))
        #expect(await station.setWallet(wallet))
        await station.preparePullsOdds(station.pullsBoard().simulation)
        let board = station.pullsBoard()
        let odds = try #require(board.odds)
        #expect(board.wallet.byHorizon == Int.max)
        #expect(board.bangboo.caption == "\(Int.max) Boopons reach 80")
        #expect(odds.budget(at: 1) == Int.max)
        #expect(odds.budget(at: 1.1) == Int.max)
        #expect(odds.budget(at: -0.1) == 0)
    }

    @Test func eachTargetReadsItsOddsByTheHorizon() async throws {
        var inputs = try await openScene(.pulls).inputs
        inputs.archive.plans.update(for: inputs.uid) { $0.setCashback(enabled: false) }
        let board = await PullsBoard(inputs)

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

    @Test func theForecastUsesTheBannerCalendarForItsPresets() async throws {
        let station = try await openScene(.pulls)
        let board = station.pullsBoard()
        let format = PullsFormat(region: station.inputs.region)
        #expect(board.farming.phaseTwo.map(format.day) == "Dec 11")
        #expect(board.farming.patchEnd.map(format.day) == "Jan 7")
        #expect(board.farming.horizon == day("2026-12-31"))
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
        #expect(await PullsBoard(inputs).income.lines.first?.rule == "28 days × 60")

        inputs.archive.plans.update(for: uid) {
            $0.setWallet(PullWallet(polychromes: 12_480, encryptedMasterTapes: 6, masterTapes: 14, boopons: 28)!,
                         at: america(12, 4, 9, 41))
        }
        let board = await PullsBoard(inputs)

        #expect(board.income.lines.first?.rule == "27 days × 60")
        #expect(board.wallet.byHorizon == 133)
    }

    @Test func theLipLightsWhenATargetsBannerClosesInsideFortyEightHours() async throws {
        var inputs = try await openScene(.pullsUrgent).inputs
        let ends = america(12, 11, 23, 59, 59)

        inputs.now = ends.addingTimeInterval(-47 * 3600)
        let near = await PullsBoard(inputs)
        inputs.now = ends.addingTimeInterval(-49 * 3600)
        let far = await PullsBoard(inputs)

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

        #expect(soft.overview.pity == "Pity 86 · Guaranteed")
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

    @Test func theForecastComparesEveryTierAtTheSameHorizon() async throws {
        let free = try await board(.pullsShortfall)
        let fund = try await board(.pullsShortfallClosed)

        #expect(free.farming.byPlan == [.f2p: 80, .interKnotPass: 97, .passAndCityFund: 103])
        #expect(free.farming.byPlan == fund.farming.byPlan)
        #expect(free.wallet.byHorizon == 80)
        #expect(fund.wallet.byHorizon == 103)
        #expect(fund.income.lines.contains { $0.title == "City Fund" })
    }

    @Test func coldStartKeepsWalletAndPityWithoutAnEmptyPlan() async throws {
        let board = try await board(.pullsColdStart)

        #expect(board.plans.isColdStart)
        #expect(board.plans.available.isEmpty)
        #expect(board.odds == nil)
        #expect(board.readout == "0 PULLS")
        #expect(board.pitySource == "Manual")
        #expect(board.dials.map(\.pity) == [0, 0])
        #expect(board.wallet.now == 0)
        #expect(PullsPlanPreset.quick.map(\.title) == ["1 Agent", "M0+W1", "M2+W1"])
        #expect(board.pityNote == .coldStart)
        #expect(board.wallet.setLabel == "Not set")
        #expect(board.targets.isEmpty)
        #expect(board.targetHint == "Lighter, Miyabi on now")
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
}

@MainActor
struct PullsHistoryBoardTests {
    @Test func theExclusiveChannelReadsItsLuckAndEveryS() async throws {
        let inputs = try await openScene(.pulls).inputs
        let initial = PullsHistoryBoard(inputs, channel: .exclusive)
        let result = await PullsHistoryBoard.Percentile.calculate(try #require(initial.percentileInput))
        let board = PullsHistoryBoard(inputs, channel: .exclusive, result: result)

        #expect(board.subtitle == "1,284 pulls since Jun 2025")
        #expect(board.stats.map { "\($0.title) \($0.figure)\($0.unit.map { " " + $0 } ?? "") · \($0.detail)" }
            == ["50/50 win rate 4 of 6 · 66.7% vs 50%", "Avg S-rank pity 69.4 · vs 62.3 expected"])
        #expect(board.rows.map(\.result) == [.lost, .won, .guaranteed, .lost, .won, .won, .won])
        #expect(board.percentile == 37)
        #expect(board.narrative == "Your 50/50s ran lucky, but S-ranks came 7 pulls late on average.")
        #expect(board.rowsMeta == "7 in 548 pulls")
        #expect(board.rows.map { "\($0.date) \($0.year) \($0.name) \($0.outcome) \($0.pity)" } == [
            "NOV 14 2026 Lycaon Lost 50/50 81", "OCT 22 2026 Harumasa Won 50/50 67",
            "AUG 9 2026 Yixuan Guaranteed 76", "JUL 2 2026 Rina Lost 50/50 74",
            "MAY 21 2026 Miyabi Won 50/50 71", "FEB 9 2026 \u{4a}ane Won 50/50 45",
            "NOV 30 2025 Ye Shunguang Won 50/50 72",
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
        #expect(board.narrative == "S-ranks came 8 pulls late on average.")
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
        let board = await PullsBoard(station.inputs)

        #expect(board.overview.pity == "Pity 0 · 50/50")
        #expect(board.targets.map(\.name) == ["Blazing Laurel", "Sunbringer"])
        #expect(board.pitySource == "Manual")
    }

    @Test func theDialKeysStepPityAndFlipTheGuarantee() async throws {
        let station = try await openScene(.pulls)

        await station.stepPity(on: .exclusive, by: 1)
        await station.stepPity(on: .wEngine, by: -1)
        await station.toggleGuarantee(on: .exclusive)
        let board = await PullsBoard(station.inputs)

        #expect(board.overview.pity == "Pity 63 · 50/50")
        #expect(board.dials.map(\.pity) == [63, 11])
        #expect(board.dials[0].keyTitle == "50/50")
    }

    @Test func pityStopsOneShortOfHardPity() async throws {
        let station = try await openScene(.pullsHardPity)

        await station.stepPity(on: .exclusive, by: 1)

        #expect(await PullsBoard(station.inputs).dials[0].pity == 89)
    }
}

@MainActor
struct PullsPhase4BTests {
    @Test func theDrawerHasOnlyHistoryArchiveAndBannerDestinations() async throws {
        let board = await PullsBoard(try await openScene(.pulls).inputs)

        #expect(board.overview.rows(expanded: false).isEmpty)
        #expect(board.overview.rows(expanded: true).map(\.destination) == [.history, .archivedPlans, .liveBanners])
        #expect(board.overview.rows(expanded: true).map(\.count) == [1_284, 0, 4])
        #expect(board.overview.now == board.odds?.now)
        #expect(board.overview.horizon == board.odds?.horizon)
    }

    @Test func bothFarmingMarkersUseTheSelectedCashbackCurveAndExactOutcomes() async throws {
        let station = try await openScene(.pulls)
        var inputs = station.inputs
        inputs.archive.plans.update(for: inputs.uid) { planner in
            planner.setWallet(PullWallet(polychromes: 0, encryptedMasterTapes: 1, residualSignal: 200)!, at: inputs.now)
            planner.createPlan(name: "New agent", goals: [.generic(channel: .exclusive)], at: inputs.now)
        }
        let enabled = await PullsBoard(inputs)
        let withCashback = try #require(enabled.odds)
        let futureWith = try #require(withCashback.horizon)
        #expect(withCashback.now.title == "NOW")
        #expect(futureWith.title == "BY DEC 31")
        #expect(withCashback.now.budget == 1)
        #expect(withCashback.now.bonus >= 10)
        #expect(futureWith.budget == enabled.wallet.byHorizon)
        #expect(withCashback.now.probability == withCashback.probability(at: 1))
        #expect(futureWith.probability == withCashback.probability(at: futureWith.budget))
        #expect(withCashback.outcome.milestoneStopProbabilities.count == 2)
        let finished = try #require(withCashback.outcome.milestoneStopProbabilities.last)
        #expect(abs(finished - withCashback.now.probability) < 1e-9)

        inputs.archive.plans.update(for: inputs.uid) { $0.setCashback(enabled: false) }
        let disabled = await PullsBoard(inputs)
        let without = try #require(disabled.odds)
        let futureWithout = try #require(without.horizon)
        #expect(without.now.bonus == 0)
        #expect(futureWithout.bonus == 0)
        #expect(without.now.probability < withCashback.now.probability)
        #expect(futureWithout.probability <= futureWith.probability)
        #expect(without.now.probability == without.probability(at: 1))
        #expect(futureWithout.probability == without.probability(at: futureWithout.budget))
        #expect(without.outcome.expectedPullsSpent <= 1)
        #expect(disabled.readout == "1 · " + PullsFormat.odds(without.now.probability))
        #expect(disabled.overview.horizon == futureWithout)
    }

    @Test func todayUsesOnlyTheWalletWithoutCreatingAForecastMarker() async throws {
        let station = try await openScene(.pulls)
        let current = station.pullsBoard()
        await station.setForecastHorizon(current.farming.today, planID: current.plans.active?.id)
        let today = station.pullsBoard()
        #expect(today.wallet.now == today.wallet.byHorizon)
        #expect(today.odds?.horizon == nil)
        #expect(today.farming.byPlan.values.allSatisfy { $0 == 84 })
        #expect(today.income.lines.isEmpty)
    }

    @Test func avatarUsesThePlanChoiceAndFallsBackWithoutTheChibiCatalog() async throws {
        let station = try await openScene(.pullsColdStart)
        let catalog = station.inputs.catalog
        let agent = try #require(catalog.agent(AgentID(1161)))
        let stickerData = Data("""
        {"packs":[{"id":"pack","title":"Fixture","stickers":[{"id":"sticker","imageURL":"https://example.com/chibi.png","sort":0}]}]}
        """.utf8)
        let stickers = try JSONDecoder().decode(RiduStrollCatalog.self, from: stickerData)
        let chibi = PlanAvatar.riduStroll(stickerID: "sticker", customLabel: "Proxy")
        let empty = PullsBoard.Avatar(.none, catalog: catalog, stickers: nil, remoteArt: true)
        #expect(empty.title == "Empty avatar")
        #expect(empty.art == nil)
        let known = PullsBoard.Avatar(.agent(agent.id), catalog: catalog, stickers: nil, remoteArt: true)
        #expect(known.title == "Lighter")
        #expect(known.art == agent.circleIcon)
        let online = PullsBoard.Avatar(chibi, catalog: catalog, stickers: stickers, remoteArt: true)
        let offline = PullsBoard.Avatar(chibi, catalog: catalog, stickers: nil, remoteArt: true)
        #expect(online.art?.absoluteString == "https://example.com/chibi.png")
        #expect(offline.art == nil)
        #expect(offline.title == "Proxy")

        let options = PullsPlanPreset.goals(agent: nil, label: "Unreleased", mindscape: 2, engine: 1)
        await station.savePlan(id: nil, name: "Next agent", goals: options, avatar: chibi)
        let created = try #require(station.pullsBoard().plans.active)
        #expect(created.avatar == chibi)
        #expect(created.goals.map(\.displayTitle) == ["Unreleased", "Unreleased", "Unreleased", "Unreleased's W-Engine"])
        await station.savePlan(id: created.id, name: created.name, goals: [], avatar: .agent(agent.id))
        #expect(station.pullsBoard().plans.active?.avatar == .agent(agent.id))
        #expect(station.pullsBoard().plans.active?.goals == created.goals)
    }

    @Test func finalMarkPulledArchivesAndStartsTheNextPlanWithoutAZombie() async throws {
        let station = try await openScene(.pullsColdStart)
        await station.setWallet(PullWallet(polychromes: 0, encryptedMasterTapes: 20)!)
        let goals = PullsPlanPreset.goals(agent: nil, label: "Unreleased", mindscape: 0, engine: 1)
        await station.savePlan(id: nil, name: "First Plan", goals: goals, avatar: .none)
        let first = try #require(station.pullsBoard().plans.active)
        #expect(PullsMarkPulled(station.inputs, goalID: goals[0].id)?.archivesPlan == false)

        await station.markPulled(goalID: goals[0].id, pityAtPull: 5)
        let final = try #require(PullsMarkPulled(station.inputs, goalID: goals[1].id))
        #expect(final.archivesPlan)
        #expect(final.changes(at: 6).last == .init(title: "Pulls in hand", before: "15", after: "9"))
        await station.markPulled(goalID: goals[1].id, pityAtPull: 6)
        let done = station.pullsBoard()
        #expect(done.plans.available.isEmpty)
        #expect(done.plans.isColdStart)
        #expect(done.plans.archived.map(\.id) == [first.id])
        #expect(done.plans.archived.first?.archiveReceipt?.pullsSpent == 11)
        #expect(done.plans.archived.first?.archiveReceipt?.landedPity == 6)
        #expect(done.wallet.now == 9)

        await station.markPulled(goalID: goals[1].id, pityAtPull: 6)
        #expect(station.pullsBoard().wallet.now == 9)
        let next = PullsPlanPreset.goals(agent: nil, label: nil, mindscape: 0, engine: nil)
        await station.savePlan(id: nil, name: "Next", goals: next, avatar: .none)
        #expect(station.pullsBoard().plans.available.map(\.name) == ["Next"])
        #expect(station.pullsBoard().plans.archived.map(\.name) == ["First Plan"])
    }
}

@MainActor
struct PullsScopeFaceTests {
    private func rawOdds() async throws -> PullsBoard.Odds {
        var inputs = try await openScene(.pulls).inputs
        inputs.archive.plans.update(for: inputs.uid) { $0.setCashback(enabled: false) }
        return try #require(await PullsBoard(inputs).odds)
    }

    @Test func whereYouStopRunsFromEveryTargetDownToNone() async throws {
        let odds = try await rawOdds()

        #expect(odds.stops.map(\.title) == ["All 3 targets", "First 2", "Lighter only", "None"])
        #expect(odds.stops.map(\.isComplete) == [true, false, false, false])
        #expect(odds.stops.map(\.isEmpty) == [false, false, false, true])
        #expect(odds.stops.map { PullsFormat.odds($0.probability) } == ["6.0%", "74.5%", "19.5%", "0.0%"])
    }

    @Test func laterTargetsReadAsThePullsThatLandEveryTargetThreeTimesInFour() async throws {
        let odds = try await rawOdds()

        #expect(odds.goals.map(\.copy) == ["M0", "W1", "M0"])
        #expect(odds.goals.map(\.rowName) == ["Lighter", "W-Engine", "Sunbringer"])
        #expect(odds.goals[1].name == "Blazing Laurel")
        #expect(odds.goals.dropFirst().map(\.summary)
            == ["Signature · all targets 75% at 77", "Agent · all targets 75% at 207"])
        #expect(odds.goals[0].summary == "Guaranteed — even at worst luck.")
    }

    @Test func chibiRowsKeepTheEditorsCopyLevelsAfterMarkingPulled() async throws {
        let station = try await openScene(.pullsColdStart)
        await station.setWallet(PullWallet(polychromes: 0, encryptedMasterTapes: 20)!)
        let goals = PullsPlanPreset.goals(agent: nil, label: "Unreleased", mindscape: 1, engine: 2)
        await station.savePlan(id: nil, name: "Next", goals: goals, avatar: .none)
        let rows = try #require(await PullsBoard(station.inputs).odds).goals
        #expect(rows.map(\.rowName) == ["Unreleased", "Unreleased", "W-Engine", "W-Engine"])
        #expect(rows.map(\.copy) == ["M0", "M1", "W1", "W2"])
        #expect(rows[2].name == "Unreleased's W-Engine")
        await station.markPulled(goalID: goals[0].id, pityAtPull: 5)
        let remaining = try #require(await PullsBoard(station.inputs).odds).goals
        #expect(remaining.map(\.copy) == ["M1", "W1", "W2"])
    }

    @Test func onlyASignatureWEngineReadsAsSignature() async throws {
        var inputs = try await openScene(.pulls).inputs
        inputs.archive.plans.update(for: inputs.uid) { planner in
            planner.setCashback(enabled: false)
            planner.createPlan(name: "Generic", goals: [.generic(channel: .exclusive), .generic(channel: .wEngine)],
                               at: inputs.now)
        }
        let odds = try #require(await PullsBoard(inputs).odds)

        #expect(odds.goals.map(\.name) == ["Featured Agent", "Featured W-Engine"])
        #expect(odds.goals[1].summary == "W-Engine · all targets 75% at 77")
    }

    @Test func theRefundsFaceCentresNineBarsOnTheMedianRefund() async throws {
        let refunds = try await rawOdds().refunds

        let spread: [Int] = [refunds.budget, refunds.median, refunds.low, refunds.high, refunds.signal]
        #expect(spread == [84, 10, 7, 12, 200])
        #expect(refunds.bars.map(\.pulls) == [6, 7, 8, 9, 10, 11, 12, 13, 14])
    }

    @Test func theCurveAxisEndsOnARoundFifty() async throws {
        let odds = try await rawOdds()

        #expect(odds.horizon?.budget == 134)
        #expect(odds.axisEnd == 400)
        #expect(odds.budget(at: 0.2) == 80)
        #expect(odds.horizonDay == "DEC 31")
    }

    @Test func resourcesCountResidualSignalTapesOnHand() async throws {
        var inputs = try await openScene(.pulls).inputs
        inputs.archive.plans.update(for: inputs.uid) { planner in
            planner.setWallet(PullWallet(polychromes: 1_600, encryptedMasterTapes: 3, residualSignal: 45)!, at: inputs.now)
        }
        let wallet = await PullsBoard(inputs).wallet

        let counts = [wallet.polychromePulls, wallet.encrypted, wallet.signalTapes, wallet.onHand, wallet.now]
        #expect(counts == [10, 3, 2, 15, 13])
    }
}
