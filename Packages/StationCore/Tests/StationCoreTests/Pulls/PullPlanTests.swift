import Foundation
import Testing
@testable import StationCore

struct TargetPlanTests {
    let sunbringer = AgentID(1661)

    @Test(arguments: [("M0", ["M0"]), ("m0w1", ["M0", "W1"]), ("M1", ["M0", "M1"]), ("M2W1", ["M0", "M1", "M2", "W1"]),
                      ("W2", ["W1", "W2"]), ("M6W5", ["M0", "M1", "M2", "M3", "M4", "M5", "M6", "W1", "W2", "W3", "W4", "W5"])])
    func expandsGoalsIntoAnOrderedQueue(text: String, queue: [String]) throws {
        let plan = try #require(TargetPlan(agent: sunbringer, text))
        #expect(plan.targets.map(\.description) == queue)
        #expect(plan.targets.allSatisfy { $0.agent == sunbringer })
    }

    @Test(arguments: ["", "M7", "W0", "W6", "W1M0", "M", "M2W", "X1"])
    func rejectsGoalsTheGameCannotHave(text: String) {
        #expect(TargetPlan(agent: sunbringer, text) == nil)
    }

    @Test func targetsKnowTheirChannel() throws {
        let plan = try #require(TargetPlan(agent: sunbringer, "M0W1"))
        #expect(plan.targets.map(\.channel) == [.exclusive, .wEngine])
        #expect(PullTarget(agent: sunbringer, copy: .mindscape(7)) == nil)
    }

    @Test func orderingPresetsMoveOnlyTheFirstWEngineBeforeMindscapes() throws {
        let plan = try #require(TargetPlan(agent: sunbringer, "M2W3"))
        #expect(plan.targets(order: .engineFirst).map(\.description) == ["M0", "W1", "M1", "M2", "W2", "W3"])
        #expect(plan.targets(order: .mindscapesFirst).map(\.description) == ["M0", "M1", "M2", "W1", "W2", "W3"])
        #expect(plan.targets == plan.targets(order: .mindscapesFirst))
        let engines = try #require(TargetPlan(agent: sunbringer, "W2"))
        #expect(engines.targets(order: .engineFirst).map(\.description) == ["W1", "W2"])
    }
}

struct PullPlanTests {
    static let sunbringer = AgentID(1661)
    let m0 = PullTarget(agent: sunbringer, copy: .mindscape(0))!
    let m1 = PullTarget(agent: sunbringer, copy: .mindscape(1))!
    let w1 = PullTarget(agent: sunbringer, copy: .wEngine(refinement: 1))!

    var paperPlan: PullPlan {
        PullPlan(wallet: PullWallet(polychromes: 12_480, encryptedMasterTapes: 6, masterTapes: 14, boopons: 28)!,
                 pity: [.exclusive: GachaPity(pulls: 62, guaranteed: true), .wEngine: GachaPity(pulls: 12, guaranteed: false)],
                 queue: [m0, w1])
    }

    @Test(arguments: [(Int.max, 1), (1, Int.max)])
    func projectedWalletSaturatesEachCurrency(polychromes: Int, tapes: Int) throws {
        let wallet = try #require(PullWallet(polychromes: polychromes, encryptedMasterTapes: tapes))
        let projected = try #require(wallet.adding(polychromes: 160, encryptedMasterTapes: 2))
        #expect(projected.polychromes == (polychromes == .max ? .max : 161))
        #expect(projected.encryptedMasterTapes == (tapes == .max ? .max : 3))
    }

    @Test func walletCountsLimitedPullsOnly() {
        #expect(paperPlan.wallet.limitedPulls == 84)
        #expect(PullWallet(polychromes: 159, encryptedMasterTapes: 0)?.limitedPulls == 0)
        #expect(PullWallet(polychromes: -1, encryptedMasterTapes: 0) == nil)
    }

    @Test func paperQueueOnTodaysWallet() throws {
        let odds = try paperPlan.solve()
        #expect(odds.map(\.target) == [m0, w1])
        #expect(odds[0].probability == 1)
        #expect(odds[0].pullsNeeded == PullQuantiles(fifty: 15, eighty: 18, ninetyFive: 20))
        #expect(odds[0].shortfall == PullQuantiles(fifty: 0, eighty: 0, ninetyFive: 0))
        #expect(abs(odds[1].probability - 0.8049936594221508) < 1e-12)
        #expect(odds[1].pullsNeeded == PullQuantiles(fifty: 71, eighty: 83, ninetyFive: 139))
        #expect(odds[1].shortfall == PullQuantiles(fifty: 0, eighty: 0, ninetyFive: 55))
    }

    @Test(arguments: [(PatchIncomeCalculator.Plan.f2p, 134, 0.9249043800792471, 5),
                      (.interKnotPass, 151, 0.9995337122240947, 0), (.passAndCityFund, 157, 0.9999954988466927, 0)])
    func paperQueueForEachIncomePlanByDecember31(plan: PatchIncomeCalculator.Plan, pulls: Int, odds: Double,
                                                 shortfall: Int) throws {
        let at = { (text: String) in ISO8601DateFormatter().date(from: text)! }
        let schedule = PatchIncomeCalculator.Schedule(nextShiyuDefenseReset: at("2026-12-11T04:00:00-05:00"),
                                                      nextDeadlyAssaultReset: at("2026-12-05T04:00:00-05:00"),
                                                      nextPatchStart: at("2027-01-08T04:00:00-05:00"))
        let projection = PatchIncomeCalculator(region: .america)
            .project(plan, from: at("2026-12-04T09:41:00-05:00"), until: at("2026-12-31T23:59:59-05:00"),
                     schedule: schedule)
        let budget = projection.limitedPulls(startingFrom: paperPlan.wallet)
        #expect(budget == pulls)
        let solved = try paperPlan.solve(budget: budget)
        #expect(abs(solved[1].probability - odds) < 1e-12)
        #expect(solved[1].shortfall.ninetyFive == shortfall)
    }

    @Test(arguments: [(80, 0.7915267509574389, 3), (103, 0.8573190939311436, 0)])
    func paperShortfallBoardsOnAThirtyPullWallet(budget: Int, odds: Double, shortAtEighty: Int) throws {
        let solved = try paperPlan.solve(budget: budget)
        #expect(abs(solved[1].probability - odds) < 1e-12)
        #expect(solved[1].shortfall.eighty == shortAtEighty)
    }

    @Test(arguments: [(134, 0.2786789897288189), (151, 0.44651226690646223), (157, 0.512599091404947)])
    func paperThirdTargetOddsByDecember31(budget: Int, odds: Double) throws {
        let plan = PullPlan(wallet: paperPlan.wallet, pity: paperPlan.pity, queue: [m0, w1, m1])
        let solved = try plan.solve(budget: budget)
        #expect(abs(solved[2].probability - odds) < 1e-12)
        #expect(solved[2].pullsNeeded == PullQuantiles(fifty: 156, eighty: 217, ninetyFive: 248))
    }

    @Test func laterAgentCopiesStartFromAFreshFiftyFifty() throws {
        let plan = PullPlan(wallet: PullWallet(polychromes: 0, encryptedMasterTapes: 180)!, pity: [:], queue: [m0, m1])
        let odds = try plan.solve()
        #expect(abs(odds[1].probability - 0.4866845490695906) < 1e-12)
        #expect(odds[1].pullsNeeded == PullQuantiles(fifty: 183, eighty: 236, ninetyFive: 300))
        #expect(odds[1].shortfall == PullQuantiles(fifty: 3, eighty: 56, ninetyFive: 120))
        #expect(abs(odds[1].cumulativePulls.probabilities.reduce(0, +) - 1) < 1e-12)
    }

    @Test func impossiblePityIsATypedError() {
        let plan = PullPlan(wallet: .empty, pity: [.wEngine: GachaPity(pulls: 80, guaranteed: false)], queue: [w1])
        #expect(throws: PullPlanError.pityOutOfRange(.wEngine)) { try plan.solve() }
    }

    @Test func planRoundTripsThroughJSON() throws {
        let json = try JSONEncoder().encode(paperPlan)
        #expect(try JSONDecoder().decode(PullPlan.self, from: json) == paperPlan)
        let text = String(decoding: json, as: UTF8.self)
        #expect(text.contains(#""2001":{"#))
    }

    @Test func walletResidualSignalHelpersAndBackwardCompatibleJSON() throws {
        let wallet = try #require(PullWallet(polychromes: 3_200, encryptedMasterTapes: 5, masterTapes: 2, boopons: 4,
                                             residualSignal: 57))
        #expect(PullWallet.residualSignalPerPull == 20)
        #expect(wallet.limitedPulls == 25)
        #expect(wallet.residualSignalTapes == 2)
        #expect(wallet.residualSignalRemainder == 17)
        #expect(wallet.totalLimitedPullsWithResidualSignal == 27)
        #expect(PullWallet(polychromes: 0, encryptedMasterTapes: 0, residualSignal: -1) == nil)

        let added = try #require(wallet.adding(polychromes: 160, encryptedMasterTapes: 1))
        #expect(added.residualSignal == 57)
        let spent = try #require(wallet.spending(limitedPulls: 10))
        #expect(spent.residualSignal == 57)

        let roundTripped = try JSONDecoder().decode(PullWallet.self, from: JSONEncoder().encode(wallet))
        #expect(roundTripped == wallet)

        let legacyJSON = Data(#"{"polychromes":1600,"encryptedMasterTapes":3,"masterTapes":1,"boopons":2}"#.utf8)
        let decodedLegacy = try JSONDecoder().decode(PullWallet.self, from: legacyJSON)
        #expect(decodedLegacy.residualSignal == 0)
        #expect(decodedLegacy.limitedPulls == 13)
        #expect(decodedLegacy.totalLimitedPullsWithResidualSignal == 13)

        let negativeJSON = Data(#"{"polychromes":0,"encryptedMasterTapes":0,"masterTapes":0,"boopons":0,"residualSignal":-20}"#.utf8)
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(PullWallet.self, from: negativeJSON) }
    }

    @Test func pullGoalSupportsNamedAndLimitedGenericChannels() throws {
        let named = PullGoal.named(m0)
        #expect(named.channel == .exclusive)
        #expect(named.displayTitle == "M0")
        #expect(named.namedTarget == m0)

        let genericAgent = PullGoal.generic(channel: .exclusive, isDuplicate: true)
        #expect(genericAgent.channel == .exclusive)
        #expect(genericAgent.displayTitle == "Featured Agent")

        let labeledWeapon = PullGoal.generic(channel: .wEngine, label: "  Signature W-Engine  ")
        #expect(labeledWeapon.channel == .wEngine)
        #expect(labeledWeapon.displayTitle == "Signature W-Engine")

        #expect(LimitedSignalChannel(.stable) == nil)
        #expect(LimitedSignalChannel(.bangboo) == nil)
        #expect(genericAgent.kind == .generic(channel: .exclusive, label: nil, isDuplicate: true))

        let encoded = try JSONEncoder().encode([named, genericAgent, labeledWeapon])
        #expect(try JSONDecoder().decode([PullGoal].self, from: encoded) == [named, genericAgent, labeledWeapon])

        let badGenericJSON = Data(#"{"kind":"generic","channel":1001}"#.utf8)
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(PullGoal.self, from: badGenericJSON) }
    }

    @Test func identicalGenericGoalsHaveDistinctIdentities() {
        let goals: [PullGoal] = [.generic(channel: .exclusive), .generic(channel: .exclusive)]
        #expect(Set(goals.map(\.id)).count == 2)
    }

    @Test func rejectsInvalidSavedCopyLevels() {
        let target = Data(#"{"agent":1091,"copy":{"mindscape":{"_0":7}}}"#.utf8)
        let plan = Data(#"{"agent":1091,"mindscape":-1}"#.utf8)
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(PullTarget.self, from: target) }
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(TargetPlan.self, from: plan) }
    }
    @Test func negativeBudgetHasTheSameShortfallAsAnEmptyWallet() throws {
        #expect(try paperPlan.solve(budget: Int.min) == paperPlan.solve(budget: 0))
    }
}
