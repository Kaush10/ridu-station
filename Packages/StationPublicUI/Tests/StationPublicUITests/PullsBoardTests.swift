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
        #expect(board.dials[0].source.hasPrefix("Synced · "))
        #expect(board.dials.map { [$0.title, "\($0.pity)", $0.caption, $0.keyTitle] }
            == [["Agent", "62", "28 to go", "Guaranteed"], ["W-Engine", "12", "68 to go", "75/25"]])
        #expect(board.bangboo.percent == 100)
        #expect(board.bangboo.caption == "28 Boopons reach 80")
        #expect([board.wallet.now, board.wallet.byHorizon] as [Int] == [84, 134])
        #expect(board.wallet.setLabel == "You set it · Dec 3")
        #expect(board.alert == nil)
        #expect(board.pityNote == nil)
    }

    @Test func dialPreviewClampsEachChannelWithoutChangingPityOrGuarantee() async throws {
        let board = try await board(.pulls)
        for dial in board.dials {
            #expect(dial.scrubbed(by: -300).pity == 0)
            #expect(dial.scrubbed(by: 300).pity == dial.hardPity - 1)
            #expect(dial.scrubbed(by: 15).pity == dial.pity + 5)
            #expect(dial.scrubbed(by: -15).guaranteed == dial.guaranteed)
            #expect(dial.scrubbed(by: 0) == dial)
        }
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
        let scale = PullsProbabilityScale(odds: odds)
        let rect = PullsProbabilityScale.plot(in: CGSize(width: 288, height: 162))
        #expect(scale.pulls(at: rect.maxX, in: rect) == scale.end)
        #expect(scale.pulls(at: rect.maxX + 1, in: rect) == scale.end)
        #expect(scale.pulls(at: rect.minX - 1, in: rect) == 0)
        #expect(odds.probability(at: scale.end) == odds.probability(at: Int.max))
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
        #expect(board.dials[0].source == "Manual")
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
    /// The same archive after a HoYo read that confirmed each channel's latest streak.
    private func verified(_ inputs: PublicInputs) throws -> PublicInputs {
        let uid = try #require(inputs.uid)
        var evidence: [String: [String: Any]] = [:]
        for channel in SignalChannel.allCases {
            let records = inputs.archive.pulls.history(of: uid).records(on: channel)
            guard let reset = records.lastIndex(where: { $0.rarity == .s }), let newest = records.last else { continue }
            evidence["\(channel.rawValue)"] = ["newest": newest.id.description, "sRank": records[reset].id.description,
                                               "pullsSinceS": records.count - reset - 1]
        }
        let saved = try JSONSerialization.jsonObject(with: JSONEncoder().encode(inputs.archive.pulls))
        var json = try #require(saved as? [String: Any])
        json["pityEvidence"] = [uid.rawValue: evidence]
        var result = inputs
        result.archive.pulls = try JSONDecoder().decode(PullHistoryStore.self,
                                                        from: JSONSerialization.data(withJSONObject: json))
        return result
    }

    private func board(_ channel: SignalChannel) async throws -> PullsHistoryBoard {
        PullsHistoryBoard(try verified(try await openScene(.pulls).inputs), channel: channel)
    }

    /// Nekomata, an off-banner S-rank, then B-rank pulls.
    private func lostStreak(_ pulls: Int) -> [PullRecord] {
        (0...pulls).map { index in
            PullRecord(id: PullID(rawValue: UInt64(1000 + index)), channel: .exclusive, itemID: index == 0 ? 1021 : 12001,
                       name: index == 0 ? "Nekomata" : "Lunar", kind: index == 0 ? .agent : .wEngine,
                       rarity: index == 0 ? .s : .b, time: america(12, 1, 12, 0).addingTimeInterval(Double(index)))
        }
    }

    private func sceneInputs(saving records: [PullRecord]) async throws -> PublicInputs {
        var inputs = try await openScene(.pulls).inputs
        inputs.archive.pulls = PullHistoryStore()
        inputs.archive.pulls.merge(records, for: try #require(inputs.uid))
        return inputs
    }

    private func explanation(_ board: PullsHistoryBoard) throws -> String {
        PullsArrival(try #require(board.sRanks.first), model: board.model, expected: board.expected).explanation
    }

    @Test func aStreakHoYoVerifiedKeepsItsPityAndGuarantee() async throws {
        let board = PullsHistoryBoard(try verified(await sceneInputs(saving: lostStreak(10))), channel: .exclusive)
        #expect(board.pityFigure == "10")
        #expect(board.next.title == "Guaranteed")
        #expect(board.isPityVerified)
        #expect(try explanation(board).hasSuffix("Your next S-rank on this channel is guaranteed featured."))
    }

    /// The file skips the pulls between the verified streak and its own, where an S-rank may have reset both.
    @Test func aNewerFileAfterAGapDoesNotPromisePityOrAGuarantee() async throws {
        var inputs = try verified(await sceneInputs(saving: lostStreak(10)))
        let log = PullsLog.Input(inputs, channel: .exclusive)
        let newer = (0..<5).map { index in
            PullRecord(id: PullID(rawValue: UInt64(5000 + index)), channel: .exclusive, itemID: 12001, name: "Lunar",
                       kind: .wEngine, rarity: .b, time: america(12, 3, 12, 0).addingTimeInterval(Double(index)))
        }
        inputs.archive.pulls.merge(newer, for: try #require(inputs.uid))
        let board = PullsHistoryBoard(inputs, channel: .exclusive)

        #expect(board.pityFigure == "15")
        #expect(board.next.title == "Unverified")
        #expect(board.next.detail == "Counted from your\nlast saved S-rank")
        #expect(!board.isPityVerified)
        #expect(board.totalPulls == 16)
        #expect(board.sRanks.map { "\($0.face.name) \($0.outcome)" } == ["Nekomata Lost the 50/50"])
        #expect(try explanation(board).hasSuffix("That guaranteed the next S-rank."))
        #expect(PullsLog.Input(inputs, channel: .exclusive) != log)
    }

    @Test func fileOnlyHistoryStaysUsefulButUnverifiedUntilHoYoConfirmsIt() async throws {
        let file = try await sceneInputs(saving: lostStreak(10)), read = try verified(file)
        let board = PullsHistoryBoard(file, channel: .exclusive)

        #expect(board.status == "11 saved")
        #expect(board.pityFigure == "10")
        #expect(board.next.title == "Unverified")
        #expect(board.sRanks.map(\.face.name) == ["Nekomata"])
        #expect(PullsHistoryBoard(read, channel: .exclusive).next.title == "Guaranteed")
        // The log keeps its board until its input changes, and a read can verify pity without adding a pull.
        #expect(PullsLog.Input(file, channel: .exclusive) != PullsLog.Input(read, channel: .exclusive))
    }

    private func arrival(_ name: String) async throws -> PullsArrival {
        let board = try await board(.exclusive)
        let pull = try #require(board.sRanks.first { $0.face.name == name })
        return PullsArrival(pull, model: board.model, expected: board.expected)
    }

    @Test func theExclusiveChannelScoresOnlyFullStreaks() async throws {
        let inputs = try verified(try await openScene(.pulls).inputs)
        let initial = PullsHistoryBoard(inputs, channel: .exclusive)
        let result = await PullsHistoryBoard.Percentile.calculate(try #require(initial.percentileInput))
        let board = PullsHistoryBoard(inputs, channel: .exclusive, result: result)

        let uid = try #require(inputs.uid)
        let read = try #require(inputs.archive.pulls.lastSyncedAt(for: uid))
        let when = PullsFormat(region: inputs.region).recent(read, now: inputs.now)
        #expect(board.status == "1,284 saved · Synced \(when)")

        var fileOnly = inputs
        fileOnly.archive.pulls = PullHistoryStore()
        fileOnly.archive.pulls.merge(inputs.archive.pulls.history(of: uid).records, for: uid)
        let offline = PullsHistoryBoard(fileOnly, channel: .exclusive)
        #expect(offline.status == "1,284 saved")
        #expect(offline.next == .unverified)
        #expect(offline.sRanks.map(\.figure) == board.sRanks.map(\.figure))
        #expect(board.totalPulls == 548)
        #expect(board.pity == 62)
        #expect(board.pityFigure == "62")
        #expect(board.next == .guaranteed("Agent"))
        #expect(board.sRanks.map { "\($0.day) \($0.face.name) \($0.outcome) \($0.figure) \($0.shortLead ?? "-")" } == [
            "Nov 14 Lycaon Lost the 50/50 81 19 late", "Oct 22 Harumasa Won the 50/50 67 5 late",
            "Aug 9 Yixuan Guaranteed 76 14 late", "Jul 2 Rina Lost the 50/50 74 12 late",
            "May 21 Miyabi Won the 50/50 71 9 late", "Feb 9 \u{4a}ane Won the 50/50 45 17 early",
            "Nov 30, 2025 Ye Shunguang Featured 72+ -",
        ])
        #expect(board.sRanks.filter(\.firstBeyondHoYo).map(\.face.name) == ["Miyabi"])
        #expect(board.keptSince == "Jun 4")
        #expect(board.record.map { [$0.wins, $0.played, $0.guaranteed] } == [3, 5, 1])
        #expect(board.record?.detail == "1 S-rank was guaranteed, so there was no 50/50 to win. "
            + "The first may have been guaranteed, so it isn’t counted.")
        #expect(board.average == 69)
        #expect(board.averageNote == "From 6 full streaks, 7 pulls later than the model.")
        #expect(board.percentile == 29)
    }

    @Test func eachChannelReadsItsOwnRules() async throws {
        let stable = try await board(.stable), engine = try await board(.wEngine)

        #expect(stable.record == nil)
        #expect(stable.next == .within(49))
        #expect(stable.sRanks.map(\.outcome) == Array(repeating: "S-rank", count: 5))
        #expect(stable.sRanks.filter(\.firstBeyondHoYo).map(\.face.name) == ["Grace"])
        #expect(engine.next == .open("75/25"))
        #expect(engine.record?.title == "75/25s won")
        #expect(engine.record.map { [$0.wins, $0.played] } == [0, 1])
    }

    @Test func missingPullsNeverDisplayAsImpossiblePity() async throws {
        var inputs = try await openScene(.today).inputs
        let uid = try #require(inputs.uid)
        let records = (1...201).map { index in
            PullRecord(id: PullID(rawValue: UInt64(index)), channel: .exclusive, itemID: 1091, name: "Example",
                       kind: .agent, rarity: index == 1 || index == 111 ? .s : .b, time: inputs.now)
        }
        inputs.archive.pulls = PullHistoryStore()
        inputs.archive.pulls.merge(records, for: uid)
        let board = PullsHistoryBoard(inputs, channel: .exclusive)
        let pull = try #require(board.sRanks.first)
        #expect(pull.figure == "—")
        #expect(board.pityFigure == "—")
        #expect(board.next == .unknown)
        let arrival = PullsArrival(pull, model: board.model, expected: board.expected)
        #expect(arrival.explanation.contains("missing"))
        let log = PullsLog(inputs, channel: .exclusive)
        #expect(log.days.flatMap(\.entries).filter { $0.pityFigure == "—" }.count == 200)
    }

    @Test func theTraceEndsAtTheOpenStreak() async throws {
        let board = try await board(.exclusive)
        let last = try #require(board.peaks.last)
        #expect(board.peaks.count == board.sRanks.count)
        #expect(last.position + board.pity == board.totalPulls)
        #expect(board.peaks.filter { !$0.isFullStreak }.map(\.label) == ["Ye Shunguang 72+"])
    }

    @Test func arrivalComparesAStreakWithTheModel() async throws {
        let late = try await arrival("Lycaon"), typical = try await arrival("Yixuan")
        let early = try await arrival("\u{4a}ane"), partial = try await arrival("Ye Shunguang")

        #expect([late.headline, late.arrived, late.longer] == ["Later than most", "95.8%", "4.2%"])
        #expect(late.explanation == "Only 4 in 100 take longer. Your next S-rank on this channel is guaranteed featured.")
        #expect(typical.headline == "Later than average, still typical")
        #expect(early.headline == "Lucky timing")
        #expect(early.explanation == "About 24 in 100 arrive this early.")
        #expect(partial.headline == "This one isn’t scored")
        #expect(late.rates.last == PullsArrival.Rate(title: "Pull 90", value: "Always an S-rank"))
    }

    @Test func filteredLogRefreshesNamesWhenTheCatalogTimestampIsReused() async throws {
        let record = PullRecord(id: PullID(rawValue: 1), channel: .exclusive, itemID: 1091, name: "Imported",
                                kind: .agent, rarity: .s, time: america(12, 1, 12, 0))
        var inputs = try await sceneInputs(saving: [record])
        let memo = PullsLog.Memo()
        let filter = PullsLog.Filter(query: "Miyabi")
        #expect(memo.filtered(for: inputs, channel: .exclusive, filter: filter).shown == 1)
        inputs.catalog = try PublicCatalog(generatedAt: inputs.catalog.generatedAt, agents: [], wEngines: [],
                                           bangboos: [], discSets: [], coming: [], codes: [])
        #expect(memo.filtered(for: inputs, channel: .exclusive, filter: filter).shown == 0)
        #expect(memo.filtered(for: inputs, channel: .exclusive, filter: .init(query: "Imported")).shown == 1)
    }

    @Test func filteredLogRefreshesSyncAndYearAtServerMidnight() async throws {
        var inputs = try await sceneInputs(saving: lostStreak(0))
        let memo = PullsLog.Memo()
        inputs.now = america(12, 31, 23, 59)
        let before = memo.filtered(for: inputs, channel: .exclusive, filter: .init())
        #expect(before.days.first?.title == "Dec 1")
        inputs.archive.pulls.recordSync(for: try #require(inputs.uid), at: inputs.now)
        let synced = memo.filtered(for: inputs, channel: .exclusive, filter: .init())
        #expect(synced.log.board.status == "1 saved · Synced today, 11:59 PM")
        inputs.now = america(1, 1, 0, 0, year: 2027)
        let after = memo.filtered(for: inputs, channel: .exclusive, filter: .init())
        #expect(after.days.first?.title == "Dec 1, 2026")
        #expect(after.log.board.status == "1 saved · Synced Dec 31, 2026, 11:59 PM")
    }

    @Test func theLogFiltersWithoutChangingDayCounts() async throws {
        let log = PullsLog(try await openScene(.pulls).inputs, channel: .exclusive)
        #expect(log.days.map(\.pulls).reduce(0, +) == 548)
        #expect(log.counts.values.reduce(0, +) == 548)
        #expect(log.days.map(\.id) == log.days.map(\.id).sorted(by: >))

        let sRanks = log.days(matching: .init(ranks: [.s])).flatMap(\.entries)
        #expect(sRanks.map(\.sRank) == log.board.sRanks.map(Optional.some))

        let found = log.days(matching: .init(query: " miyabi ", ranks: [.s]))
        let day = try #require(found.first)
        #expect(found.flatMap(\.entries).map(\.pityFigure) == ["71"])
        #expect(day.pulls == log.days.first { $0.id == day.id }?.pulls)
        #expect(log.days(matching: .init(ranks: [.s, .a, .b], kind: .bangboo)).isEmpty)
    }
}

@MainActor
struct PullsMarkPulledTests {
    @Test func aLostWeaponRollPreservesTheGoalAndCannotBeChargedTwice() async throws {
        let station = try await openScene(.pulls)
        let planner = station.libraryPlanner
        let goal = try #require(planner.activeGoals.first { $0.channel == .wEngine })
        let mark = try #require(PullsMarkPulled(station.inputs, goalID: goal.id))
        let entry = PullsMarkPulled.Entry(mark: mark, outcome: .lost, pull: 65)
        let history = station.inputs.archive.pulls
        #expect(mark.canLose)
        #expect(mark.changes(at: entry.pull, outcome: .lost).map(\.after) == ["0", "Guaranteed", "31"])
        #expect(await station.recordResult(entry))
        let saved = station.libraryPlanner
        #expect(saved.activeGoals == planner.activeGoals)
        #expect(saved.wallet?.limitedPulls == 31)
        #expect(saved.pity(on: .wEngine) == GachaPity(pulls: 0, guaranteed: true))
        #expect(PullsMarkPulled(station.inputs, goalID: goal.id)?.canLose == false)
        #expect(await station.recordResult(entry) == false)
        #expect(station.libraryPlanner == saved)
        #expect(station.inputs.archive.pulls == history)
    }

    @Test func aChangedWalletInvalidatesTheResultBeforeSaving() async throws {
        let station = try await openScene(.pulls)
        let goal = try #require(station.libraryPlanner.activeGoals.first)
        let mark = try #require(PullsMarkPulled(station.inputs, goalID: goal.id))
        #expect(!mark.canLose)
        await station.setWallet(try #require(PullWallet(polychromes: 0, encryptedMasterTapes: 90)))
        let updated = station.libraryPlanner
        #expect(await station.recordResult(.init(mark: mark, outcome: .got, pull: 76)) == false)
        #expect(station.libraryPlanner == updated)
    }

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
        #expect(board.dials[0].source == "Manual")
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
        #expect(without.refunds == withCashback.refunds)
        #expect(withCashback.refunds.median == withCashback.now.bonus)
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

    @Test func refundBarsShowTheCurrentBudgetEvenWithCashbackOff() async throws {
        var inputs = try await openScene(.pulls).inputs
        inputs.archive.plans.update(for: inputs.uid) { $0.setCashback(enabled: false) }
        let odds = try #require(await PullsBoard(inputs).odds)
        let refunds = odds.refunds
        #expect(odds.now.budget == 84)
        #expect(refunds.median == 10)
        #expect(refunds.low == 7)
        #expect(refunds.high == 12)
        #expect(refunds.signal == 200)
        #expect(refunds.bars.map(\.pulls) == Array(6...14))
        #expect(odds.goals.map(\.copy) == ["M0", "W1", "M0"])
    }

    @Test func zeroBudgetPadsTheRefundBarsWithoutNegativePulls() throws {
        let report = try PullSimulationEngine().solve(goals: [.generic(channel: .exclusive)], budget: 0)
        let refunds = PullsBoard.Odds.Refunds(report.refundDistribution)
        #expect(refunds.bars.map(\.pulls) == Array(0...8))
        #expect(refunds.bars.first?.probability == 1)
        #expect(refunds.bars.dropFirst().allSatisfy { $0.probability == 0 })
    }

    @Test func oddsKeepUnreleasedCopyLevelsAfterMarkingPulled() async throws {
        let station = try await openScene(.pullsColdStart)
        await station.setWallet(PullWallet(polychromes: 0, encryptedMasterTapes: 20)!)
        let goals = PullsPlanPreset.goals(agent: nil, label: "Unreleased", mindscape: 1, engine: 2)
        await station.savePlan(id: nil, name: "Next", goals: goals, avatar: .none)
        let before = try #require(await PullsBoard(station.inputs).odds)
        #expect(before.goals.map(\.copy) == ["M0", "M1", "W1", "W2"])
        await station.markPulled(goalID: goals[0].id, pityAtPull: 5)
        let after = try #require(await PullsBoard(station.inputs).odds)
        #expect(after.goals.map(\.copy) == ["M1", "W1", "W2"])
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
