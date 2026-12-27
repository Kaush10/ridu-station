import Foundation
import Testing
@testable import StationCore

struct PullPlannerTests {
    static let lighter = AgentID(1161)
    static let setAt = ISO8601DateFormatter().date(from: "2026-12-03T20:00:00-05:00")!
    static let now = ISO8601DateFormatter().date(from: "2026-12-04T09:41:00-05:00")!
    let lighterM0 = PullTarget(agent: lighter, copy: .mindscape(0))!
    let blazingLaurel = PullTarget(agent: lighter, copy: .wEngine(refinement: 1))!
    let sunbringer = PullTarget(agent: AgentID(1601), copy: .mindscape(0))!

    var paper: PullPlanner {
        var planner = PullPlanner(queue: [lighterM0, blazingLaurel, sunbringer])
        planner.setWallet(PullWallet(polychromes: 12_480, encryptedMasterTapes: 6, masterTapes: 14, boopons: 28)!,
                          at: Self.setAt)
        planner.setPity(GachaPity(pulls: 62, guaranteed: true), on: .exclusive, at: Self.setAt)
        planner.setPity(GachaPity(pulls: 12, guaranteed: false), on: .wEngine, at: Self.setAt)
        return planner
    }

    @Test func savedGoalsAreAuthoritativeWhenLegacyQueueDisagrees() {
        let plan = SavedPullPlan(name: "Saved", goals: [.named(sunbringer)])
        let planner = PullPlanner(queue: [lighterM0], plans: [plan])
        #expect(planner.queue == [sunbringer])
        #expect(planner.plan.queue == [sunbringer])
    }

    @Test func emptyLegacyQueueMatchesFreshPlanner() throws {
        for json in [#"{"pity":{},"queue":[]}"#, #"{"queue":[]}"#] {
            #expect(try JSONDecoder().decode(PullPlanner.self, from: Data(json.utf8)) == PullPlanner())
        }
    }

    @Test func rejectsAnAlreadySpentHardPityWithoutMutatingPlanner() {
        var planner = paper
        planner.setPity(GachaPity(pulls: 90, guaranteed: false), on: .exclusive, at: Self.setAt)
        let before = planner
        #expect(throws: PullPlanError.pityOutOfRange(.exclusive)) {
            try planner.markPulled(lighterM0, pityAtPull: 90, at: Self.now)
        }
        #expect(planner == before)
    }

    @Test func handsTheSolverItsPlan() {
        let plan = paper.plan
        #expect(plan.wallet.limitedPulls == 84)
        #expect(plan.pity == [.exclusive: GachaPity(pulls: 62, guaranteed: true), .wEngine: GachaPity(pulls: 12, guaranteed: false)])
        #expect(plan.queue == [lighterM0, blazingLaurel, sunbringer])
        #expect(PullPlanner().plan == PullPlan(wallet: .empty, pity: [:], queue: []))
        #expect(PullPlanner().pity(on: .bangboo) == .fresh)
    }

    @Test func markPulledMatchesThePaperSheet() throws {
        var planner = paper
        try planner.markPulled(lighterM0, pityAtPull: 76, at: Self.now)

        #expect(planner.wallet?.limitedPulls == 70)
        #expect(planner.wallet == PullWallet(polychromes: 11_200, encryptedMasterTapes: 0, masterTapes: 14, boopons: 28))
        #expect(planner.walletSetAt == Self.now)
        #expect(planner.pity[.exclusive] == .init(pity: .fresh, source: .manual, setAt: Self.now))
        #expect(planner.pity(on: .wEngine) == GachaPity(pulls: 12, guaranteed: false))
        #expect(planner.queue == [blazingLaurel, sunbringer])
    }

    @Test(arguments: [true, false])
    func onlyCashbackPlansSpendResidualSignalAfterTapesAndPolychromes(enabled: Bool) throws {
        let wallet = try #require(PullWallet(polychromes: 170, encryptedMasterTapes: 1, residualSignal: 27))
        var planner = PullPlanner(wallet: wallet, queue: [lighterM0, blazingLaurel], cashbackEnabled: enabled)
        try planner.markPulled(lighterM0, pityAtPull: 3, at: Self.now)
        #expect(planner.wallet == PullWallet(polychromes: 10, encryptedMasterTapes: 0, residualSignal: enabled ? 7 : 27))
        if enabled { #expect(try planner.simulate().summary.cashbackProbability == 0) }
    }

    @Test func markPulledNeverSpendsBelowAnEmptyWallet() throws {
        var planner = PullPlanner(queue: [lighterM0])
        planner.setWallet(PullWallet(polychromes: 320, encryptedMasterTapes: 1)!, at: Self.setAt)
        try planner.markPulled(lighterM0, pityAtPull: 90, at: Self.now)
        #expect(planner.wallet == PullWallet(polychromes: 0, encryptedMasterTapes: 0))

        var unset = PullPlanner(queue: [lighterM0])
        try unset.markPulled(lighterM0, pityAtPull: 40, at: Self.now)
        #expect(unset.wallet == nil)
        #expect(unset.queue.isEmpty)
    }

    @Test func markingTheFinalGoalReturnsToColdStartAndAddsToAFreshPlan() throws {
        var planner = PullPlanner(queue: [lighterM0])
        let completedID = planner.activePlanID
        try planner.markPulled(lighterM0, pityAtPull: 1, at: Self.now)

        #expect(planner.activePlanID == nil)
        #expect(planner.activePlan == nil)
        #expect(planner.plans.first?.id == completedID)

        planner.add(blazingLaurel)
        #expect(planner.activePlanID != completedID)
        #expect(planner.queue == [blazingLaurel])
    }

    @Test func avatarsRoundTripThroughThePlanner() throws {
        var planner = PullPlanner()
        let plan = planner.createPlan(name: "Future agent", avatar: .riduStroll(stickerID: nil, customLabel: "Future agent"))
        #expect(planner.activePlan?.avatar == .riduStroll(stickerID: nil, customLabel: "Future agent"))

        let avatars: [PlanAvatar] = [.agent(Self.lighter), .riduStroll(stickerID: "sticker-1", customLabel: nil), .none]
        for avatar in avatars {
            let updated = planner.setAvatar(avatar, for: plan.id, at: Self.now)
            #expect(updated)
            let decoded = try JSONDecoder().decode(PullPlanner.self, from: JSONEncoder().encode(planner))
            #expect(decoded.activePlan?.avatar == avatar)
            #expect(decoded.activePlan?.updatedAt == Self.now)
        }
    }

    @Test func identityEditsPreserveProgressThroughReloadAndArchiving() throws {
        var planner = paper
        let horizon = try #require(GameDay("2026-12-25"))
        let plan = planner.createPlan(name: "Lighter", goals: [.named(lighterM0), .named(blazingLaurel)],
                                      horizonOverride: horizon, avatar: .agent(Self.lighter), at: Self.setAt)
        try planner.markPulled(lighterM0, pityAtPull: 76, at: Self.setAt)
        let before = planner
        let avatars: [PlanAvatar] = [.agent(Self.lighter), .agent(sunbringer.agent),
                                     .riduStroll(stickerID: "1", customLabel: "Proxy"), .none]
        for avatar in avatars {
            let changed = planner.updatePlanIdentity(plan.id, name: "  Winter savings  ", avatar: avatar, at: Self.now)
            #expect(changed)
            planner = try JSONDecoder().decode(PullPlanner.self, from: JSONEncoder().encode(planner))
            #expect(planner.activePlanID == plan.id)
            #expect(planner.activePlan?.name == "Winter savings")
            #expect(planner.activePlan?.avatar == avatar)
            #expect(planner.activePlan?.updatedAt == Self.now)
            #expect(planner.activeGoals == before.activeGoals)
            #expect(planner.effectiveHorizon == horizon)
            #expect(planner.wallet == before.wallet)
            #expect(planner.walletSetAt == before.walletSetAt)
            #expect(planner.pity == before.pity)
        }

        try planner.markPulled(goalID: plan.goals[1].id, pityAtPull: 15, at: Self.now)
        let receipt = try #require(planner.archivedPlans.first?.archiveReceipt)
        #expect(receipt.pullsSpent == 17)
        #expect(receipt.landedPity == 15)
        #expect(receipt.completedGoalsSummary == "Lighter M0 + W1")
        let archived = planner
        let edited = planner.updatePlanIdentity(plan.id, name: "Other", avatar: .agent(Self.lighter))
        #expect(!edited)
        #expect(planner == archived)
    }

    @Test func blankRenameCannotPartiallyChangeAnAvatar() {
        var planner = paper
        let changed = planner.updatePlanIdentity(PullPlanner.defaultPlanID, name: " \n", avatar: .agent(Self.lighter))
        #expect(!changed)
        #expect(planner == paper)
    }

    @Test func archivesTheFullProgressAndSelectsTheNextPlan() throws {
        var planner = PullPlanner(wallet: PullWallet(polychromes: 0, encryptedMasterTapes: 4, residualSignal: 20))
        let next = planner.createPlan(name: "Next", goals: [.named(sunbringer)])
        let goal = PullGoal.named(blazingLaurel)
        let completing = planner.createPlan(name: "Lighter", goals: [.named(lighterM0), goal], avatar: .agent(Self.lighter))
        try planner.markPulled(lighterM0, pityAtPull: 4, at: Self.setAt)
        #expect(planner.activePlanID == completing.id)
        #expect(planner.archivedPlans.isEmpty)
        planner = try JSONDecoder().decode(PullPlanner.self, from: JSONEncoder().encode(planner))
        planner.setPity(.init(pulls: 79, guaranteed: true), on: .wEngine, at: Self.setAt)
        try planner.markPulled(goalID: goal.id, pityAtPull: 80, at: Self.now)

        let archived = try #require(planner.archivedPlans.first)
        #expect(archived.id == completing.id)
        #expect(archived.avatar == .agent(Self.lighter))
        #expect(archived.archivedAt == Self.now)
        #expect(archived.archiveReceipt == ArchivedPlanReceipt(completedAt: Self.now, pullsSpent: 5, landedPity: 80,
                                                              completedGoalsSummary: "Lighter M0 + W1",
                                                              finalCashbackProbability: 1))
        #expect(planner.activePlans == [next])
        #expect(planner.activePlanID == next.id)
        #expect(try JSONDecoder().decode(PullPlanner.self, from: JSONEncoder().encode(planner)) == planner)

        let staleSelection = PullPlanner(plans: [archived, next], activePlanID: archived.id)
        #expect(staleSelection.activePlanID == next.id)
    }

    @Test func explicitArchivePreservesTheReceiptAndSortsByArchiveDate() throws {
        var planner = PullPlanner()
        let first = planner.createPlan(name: "First")
        let second = planner.createPlan(name: "Second", select: false)
        let third = planner.createPlan(name: "Third", select: false)
        let receipt = ArchivedPlanReceipt(completedAt: Self.now, pullsSpent: 25, landedPity: 40,
                                          completedGoalsSummary: "1× Featured Agent", finalCashbackProbability: 0.6)
        let archivedSecond = planner.archivePlan(id: second.id, at: Self.now, receipt: receipt)
        let archivedFirst = planner.archivePlan(id: first.id, at: Self.setAt, receipt: receipt)
        #expect(archivedSecond && archivedFirst)
        #expect(planner.archivedPlans.map(\.id) == [second.id, first.id])
        #expect(planner.archivedPlans.first?.archiveReceipt == receipt)
        #expect(planner.activePlanID == third.id)
        let selectedArchived = planner.selectPlan(second.id)
        let archivedAgain = planner.archivePlan(id: second.id, at: Self.setAt, receipt: receipt)
        #expect(!selectedArchived && !archivedAgain)
        #expect(planner.archivedPlans.first?.archivedAt == Self.now)
        let deletedThird = planner.deletePlan(third.id)
        #expect(deletedThird)
        #expect(planner.activePlans.isEmpty)
        #expect(planner.activePlan == nil)
    }

    @Test func markPulledRefusesWhatCannotHaveHappened() {
        let before = paper
        var planner = before
        #expect(throws: PullPlanError.targetNotQueued(PullTarget(agent: AgentID(1091), copy: .mindscape(0))!)) {
            try planner.markPulled(PullTarget(agent: AgentID(1091), copy: .mindscape(0))!, pityAtPull: 70, at: Self.now)
        }
        #expect(throws: PullPlanError.pityOutOfRange(.exclusive)) {
            try planner.markPulled(lighterM0, pityAtPull: 62, at: Self.now)
        }
        #expect(throws: PullPlanError.pityOutOfRange(.wEngine)) {
            try planner.markPulled(blazingLaurel, pityAtPull: 81, at: Self.now)
        }
        #expect(planner == before)
        #expect(PullPlanner.markablePity(from: GachaPity(pulls: 62, guaranteed: true), on: .exclusive) == 63...90)
        #expect(PullPlanner.markablePity(from: GachaPity(pulls: 12, guaranteed: false), on: .wEngine) == 13...80)
    }

    @Test func aLossSpendsThePullsAndKeepsTheGoalWithAGuarantee() throws {
        var planner = paper
        planner.setPity(GachaPity(pulls: 62, guaranteed: false), on: .exclusive, at: Self.setAt)
        planner.income = .passAndCityFund
        planner.horizon = GameDay("2026-12-31")
        planner.setCashback(enabled: false, profile: .veteran)
        let other = planner.createPlan(name: "Other", goals: [.generic(channel: .exclusive)], select: false, at: Self.setAt)
        let before = planner
        let goal = try #require(planner.activeGoals.first)
        try planner.markLost(goalID: goal.id, pityAtPull: 76, at: Self.now)

        #expect(planner.wallet == PullWallet(polychromes: 11_200, encryptedMasterTapes: 0, masterTapes: 14, boopons: 28))
        #expect(planner.walletSetAt == Self.now)
        #expect(planner.pity[.exclusive] == .init(pity: GachaPity(pulls: 0, guaranteed: true), source: .manual,
                                                  setAt: Self.now))
        #expect(planner.pity[.wEngine] == before.pity[.wEngine])
        #expect(planner.activePlanID == before.activePlanID)
        #expect(planner.activeGoals == before.activeGoals)
        #expect(planner.activePlan?.completedGoals == [])
        #expect(planner.activePlan?.name == before.activePlan?.name)
        #expect(planner.activePlan?.updatedAt == Self.now)
        #expect(planner.archivedPlans.isEmpty)
        #expect(planner.plans.last == other)
        #expect(planner.income == .passAndCityFund)
        #expect(planner.horizon == GameDay("2026-12-31"))
        #expect(!planner.cashbackEnabled)
        #expect(planner.cashbackProfile == .veteran)
        #expect(try JSONDecoder().decode(PullPlanner.self, from: JSONEncoder().encode(planner)) == planner)
    }

    @Test func losingTheOnlyGoalThenWinningItCountsBothSRanksInTheReceipt() throws {
        let goal = PullGoal.named(blazingLaurel)
        var planner = PullPlanner(wallet: PullWallet(polychromes: 16_000, encryptedMasterTapes: 0))
        let plan = planner.createPlan(name: "Signature", goals: [goal], at: Self.setAt)
        planner.setPity(GachaPity(pulls: 79, guaranteed: false), on: .wEngine, at: Self.setAt)
        try planner.markLost(goalID: goal.id, pityAtPull: 80, at: Self.setAt)
        #expect(planner.activePlanID == plan.id)
        #expect(planner.activeGoals == [goal])
        #expect(planner.wallet?.limitedPulls == 99)

        planner = try JSONDecoder().decode(PullPlanner.self, from: JSONEncoder().encode(planner))
        try planner.markPulled(goalID: goal.id, pityAtPull: 30, at: Self.now)
        #expect(planner.wallet?.limitedPulls == 69)
        #expect(planner.pity(on: .wEngine) == .fresh)
        let archived = try #require(planner.archivedPlans.first)
        #expect(archived.completedGoals == [goal])
        #expect(archived.archiveReceipt?.pullsSpent == 31)
        #expect(archived.archiveReceipt?.landedPity == 30)
        #expect(archived.archiveReceipt?.completedGoalsSummary == "Lighter W1")
    }

    @Test func archivingAfterOnlyALossIsNotACompletion() throws {
        var planner = PullPlanner(queue: [lighterM0])
        let plan = try #require(planner.activePlan)
        try planner.markLost(goalID: plan.goals[0].id, pityAtPull: 40, at: Self.setAt)
        planner.archivePlan(id: plan.id, at: Self.now)

        let archived = try #require(planner.archivedPlans.first)
        #expect(!archived.isCompleted)
        #expect(archived.goals == plan.goals)
        #expect(archived.archiveReceipt?.pullsSpent == 40)
        #expect(archived.archiveReceipt?.landedPity == 0)
        #expect(archived.archiveReceipt?.completedGoalsSummary == "")
    }

    @Test func aLossNeverSpendsBelowAnEmptyWalletOrInventsOne() throws {
        var short = PullPlanner(wallet: PullWallet(polychromes: 400, encryptedMasterTapes: 1), queue: [lighterM0])
        try short.markLost(goalID: short.activeGoals[0].id, pityAtPull: 90, at: Self.now)
        #expect(short.wallet == PullWallet(polychromes: 80, encryptedMasterTapes: 0))
        #expect(short.pity(on: .exclusive) == GachaPity(pulls: 0, guaranteed: true))

        var unset = PullPlanner(queue: [lighterM0])
        try unset.markLost(goalID: unset.activeGoals[0].id, pityAtPull: 1, at: Self.now)
        #expect(unset.wallet == nil)
        #expect(unset.walletSetAt == nil)
        #expect(unset.queue == [lighterM0])
        #expect(unset.pity(on: .exclusive) == GachaPity(pulls: 0, guaranteed: true))
    }

    @Test func markLostRefusesWhatCannotHaveHappened() throws {
        var planner = paper
        let agent = planner.activeGoals[0].id
        let engine = planner.activeGoals[1].id
        let unselected = PullGoal.generic(channel: .wEngine)
        planner.createPlan(name: "Other", goals: [unselected], select: false, at: Self.setAt)
        func refuses(_ goalID: UUID, at pity: Int, _ error: PullPlanError) {
            let before = planner
            #expect(throws: error) { try planner.markLost(goalID: goalID, pityAtPull: pity, at: Self.now) }
            #expect(planner == before)
        }

        refuses(agent, at: 76, .lossNotPossible(.exclusive))
        refuses(unselected.id, at: 20, .goalNotQueued(unselected.id))
        for pity in [-1, 0, 12, 81] { refuses(engine, at: pity, .pityOutOfRange(.wEngine)) }
        for spent in [-1, 80] {
            planner.setPity(GachaPity(pulls: spent, guaranteed: false), on: .wEngine, at: Self.setAt)
            refuses(engine, at: 80, .pityOutOfRange(.wEngine))
        }

        planner.setPity(.fresh, on: .wEngine, at: Self.setAt)
        try planner.markLost(goalID: engine, pityAtPull: 80, at: Self.now)
        refuses(engine, at: 20, .lossNotPossible(.wEngine))
    }

    @Test func onlyAnUnguaranteedLimitedChannelCanLose() {
        #expect(SignalChannel.allCases.filter { PullPlanner.canLose(from: .fresh, on: $0) } == [.exclusive, .wEngine])
        for channel in SignalChannel.allCases {
            #expect(!PullPlanner.canLose(from: GachaPity(pulls: 10, guaranteed: true), on: channel))
        }
    }

    @Test func theQueueHoldsEachCopyOnceAndReorders() {
        var planner = paper
        planner.add(lighterM0)
        #expect(planner.queue == [lighterM0, blazingLaurel, sunbringer])
        planner.move(fromOffsets: [2], toOffset: 0)
        #expect(planner.queue == [sunbringer, lighterM0, blazingLaurel])
        planner.move(fromOffsets: [0], toOffset: 3)
        #expect(planner.queue == [lighterM0, blazingLaurel, sunbringer])
        planner.remove(blazingLaurel)
        #expect(planner.queue == [lighterM0, sunbringer])
    }

    @Test func anImportSetsPityAndTheGuaranteeButNotTheWallet() {
        func pull(_ index: Int) -> PullRecord {
            let lycaon = index == 2
            return PullRecord(id: PullID(rawValue: 100 + UInt64(index)), channel: .exclusive,
                              itemID: lycaon ? 1141 : 12_001, name: lycaon ? "Lycaon" : "[Lunar] Pleniluna",
                              kind: lycaon ? .agent : .wEngine, rarity: lycaon ? .s : .b, time: Self.setAt)
        }
        let records = (0..<12).map(pull)
        var planner = paper
        planner.adoptImported(PullHistory(records: records), standardPool: [1141], at: Self.now)

        #expect(planner.pity[.exclusive] == .init(pity: GachaPity(pulls: 9, guaranteed: true), source: .signalSearch,
                                                  setAt: Self.now))
        #expect(planner.pity[.wEngine] == paper.pity[.wEngine])
        #expect(planner.wallet == paper.wallet)
        #expect(planner.walletSetAt == Self.setAt)
    }

    @Test func readsThePlanSavedBeforeWaveFour() throws {
        let legacy = try JSONEncoder().encode(paper.plan)
        let planner = try JSONDecoder().decode(PullPlanner.self, from: legacy)

        #expect(planner.plan == paper.plan)
        #expect(planner.pity[.exclusive] == .init(pity: GachaPity(pulls: 62, guaranteed: true), source: .manual, setAt: nil))
        #expect(planner.walletSetAt == nil)
        #expect(planner.income == .f2p)
        #expect(planner.horizon == nil)
    }

    @Test func roundTripsThroughJSON() throws {
        var planner = paper
        planner.income = .passAndCityFund
        planner.horizon = GameDay(year: 2026, month: 12, day: 31)
        let json = try JSONEncoder().encode(planner)
        #expect(try JSONDecoder().decode(PullPlanner.self, from: json) == planner)
        #expect(try JSONDecoder().decode(PullPlanner.self, from: JSONEncoder().encode(PullPlanner())) == PullPlanner())
    }

    @Test func migratesLegacyPlannerJSONIntoADefaultSavedPlan() throws {
        let legacyJSON = Data("""
        {
          "pity": {
            "2001": { "pity": { "pulls": 8, "guaranteed": false }, "source": "manual" },
            "3001": { "pity": { "pulls": 32, "guaranteed": false }, "source": "manual" }
          },
          "queue": [
            { "agent": 1161, "copy": { "mindscape": { "_0": 0 } } },
            { "agent": 1161, "copy": { "wEngine": { "refinement": 1 } } }
          ],
          "income": "f2p"
        }
        """.utf8)
        let planner = try JSONDecoder().decode(PullPlanner.self, from: legacyJSON)
        #expect(planner.plans.count == 1)
        #expect(planner.activePlanID == planner.plans.first?.id)
        #expect(planner.activeGoals.compactMap(\.namedTarget) == [lighterM0, blazingLaurel])
        #expect(planner.queue == [lighterM0, blazingLaurel])
        #expect(planner.cashbackEnabled == true)
        #expect(planner.cashbackProfile == .mixed)
    }

    @Test func managesMultipleNamedPlansAndStaysInSyncWithQueue() throws {
        var planner = PullPlanner()
        let first = planner.createPlan(
            name: "Patch 2.5 Target",
            goals: [.named(lighterM0), .named(blazingLaurel)],
            horizonOverride: GameDay(year: 2026, month: 12, day: 31),
            at: Self.setAt
        )
        let second = planner.createPlan(
            name: "Generic M2W1",
            goals: [
                .generic(channel: .exclusive, label: "Agent 1"),
                .generic(channel: .exclusive, label: "Agent 2"),
                .generic(channel: .wEngine, label: "W-Engine"),
            ],
            select: false,
            at: Self.now
        )

        #expect(planner.plans.count == 2)
        #expect(planner.activePlanID == first.id)
        #expect(planner.queue == [lighterM0, blazingLaurel])
        #expect(planner.effectiveHorizon == GameDay(year: 2026, month: 12, day: 31))

        let selected = planner.selectPlan(second.id)
        #expect(selected)
        #expect(planner.activePlanID == second.id)
        #expect(planner.queue.isEmpty)
        #expect(planner.activeGoals.count == 3)

        let renamed = planner.renamePlan(second.id, to: "2 Agents + 1 W-Engine", at: Self.now)
        #expect(renamed)
        #expect(planner.activePlan?.name == "2 Agents + 1 W-Engine")

        planner.updateGoals([.named(sunbringer), .generic(channel: .wEngine, label: nil)], at: Self.now)
        #expect(planner.queue == [sunbringer])
        #expect(planner.activeGoals.count == 2)

        planner.setCashback(enabled: false, profile: .veteran)
        #expect(!planner.cashbackEnabled)
        #expect(planner.cashbackProfile == .veteran)

        let roundTripped = try JSONDecoder().decode(PullPlanner.self, from: JSONEncoder().encode(planner))
        #expect(roundTripped == planner)

        let deleted = planner.deletePlan(second.id)
        #expect(deleted)
        #expect(planner.activePlanID == first.id)
        #expect(planner.queue == [lighterM0, blazingLaurel])
    }
    @Test func preservesGoalIDsThroughReorderingAndMarksOnlyTheRequestedCopy() throws {
        let first = PullGoal.generic(channel: .exclusive)
        let second = PullGoal.generic(channel: .exclusive)
        let lighter = PullGoal.named(lighterM0)
        let engine = PullGoal.named(blazingLaurel)
        var planner = paper
        let originalPlanID = try #require(planner.activePlanID)
        let alternate = planner.createPlan(name: "Two agents", goals: [first, lighter, second, engine])
        planner.move(fromOffsets: [0, 100], toOffset: 2)
        #expect(planner.activeGoals == [first, engine, second, lighter])
        #expect(planner.queue == [blazingLaurel, lighterM0])

        planner.updateGoals([lighter, second, first, engine], at: Self.now)
        let payload = try JSONEncoder().encode(planner)
        planner = try JSONDecoder().decode(PullPlanner.self, from: payload)
        #expect(planner.activeGoals == [lighter, second, first, engine])

        let selectedOriginal = planner.selectPlan(originalPlanID)
        #expect(selectedOriginal)
        #expect(throws: PullPlanError.goalNotQueued(second.id)) {
            try planner.markPulled(goalID: second.id, pityAtPull: 70, at: Self.now)
        }

        let selectedAlternate = planner.selectPlan(alternate.id)
        #expect(selectedAlternate)
        try planner.markPulled(goalID: second.id, pityAtPull: 70, at: Self.now)
        #expect(planner.activeGoals == [lighter, first, engine])
        #expect(planner.wallet?.limitedPulls == 76)
        #expect(planner.pity(on: .exclusive) == .fresh)
        #expect(planner.activePlan?.updatedAt == Self.now)

        try planner.markPulled(goalID: engine.id, pityAtPull: 15, at: Self.now)
        #expect(planner.activeGoals == [lighter, first])
        #expect(planner.queue == [lighterM0])
        #expect(planner.wallet?.limitedPulls == 73)

        let deletedAlternate = planner.deletePlan(alternate.id)
        #expect(deletedAlternate)
        #expect(planner.activePlanID == originalPlanID)
        #expect(planner.queue == [lighterM0, blazingLaurel, sunbringer])
    }

    @Test func reusedGenericValuesGetIndependentPlanIDs() throws {
        let sameGoal = PullGoal.generic(channel: .exclusive)
        var planner = PullPlanner()
        planner.updateGoals([sameGoal, sameGoal])
        let goals = planner.activeGoals
        #expect(goals.count == 2)
        #expect(goals.first == sameGoal)
        #expect(Set(goals.map(\.id)).count == 2)
        #expect(goals.map(\.kind) == [sameGoal.kind, sameGoal.kind])
        let payload = try JSONEncoder().encode(planner)
        #expect(try JSONDecoder().decode(PullPlanner.self, from: payload).activeGoals == goals)
    }

    @Test func migratesIDLessSavedGoalsAndPrefersThemToTheLegacyQueue() throws {
        let payload = Data("""
        {
          "pity": {},
          "queue": [{ "agent": 1161, "copy": { "mindscape": { "_0": 0 } } }],
          "plans": [{
            "id": "00000000-0000-0000-0000-000000000002",
            "name": "Two agents",
            "goals": [{ "kind": "generic", "channel": 2001 }, { "kind": "generic", "channel": 2001 }],
            "updatedAt": 0
          }]
        }
        """.utf8)
        let planner = try JSONDecoder().decode(PullPlanner.self, from: payload)
        #expect(planner.queue.isEmpty)
        #expect(planner.activePlan?.avatar == PlanAvatar.none)
        #expect(planner.activePlan?.archivedAt == nil)
        #expect(planner.activePlan?.archiveReceipt == nil)
        #expect(planner.activeGoals.count == 2)
        #expect(Set(planner.activeGoals.map(\.id)).count == 2)
        #expect(try JSONDecoder().decode(PullPlanner.self, from: payload).activeGoals == planner.activeGoals)
        #expect(planner.activeGoals.allSatisfy { $0.kind == .generic(channel: .exclusive, label: nil, isDuplicate: false) })
        #expect(try JSONDecoder().decode(PullPlanner.self, from: JSONEncoder().encode(planner)) == planner)
    }
}
