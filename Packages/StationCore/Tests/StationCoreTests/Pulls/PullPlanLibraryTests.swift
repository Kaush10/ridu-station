import Foundation
import Testing
@testable import StationCore

struct PullPlanLibraryTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let agent = PullGoal.generic(channel: .exclusive, label: "Next agent")
    private let engine = PullGoal.generic(channel: .wEngine, label: "Signature")

    @Test func damagedProgressCannotOverflowWhenRecordingTheNextPull() throws {
        var planner = PullPlanner()
        planner.createPlan(name: "First", goals: [agent, engine], at: now)
        try planner.markPulled(goalID: agent.id, pityAtPull: 1, at: now)
        let encoded = String(decoding: try JSONEncoder().encode(planner), as: UTF8.self)
        func restored(spent: Int) throws -> PullPlanner {
            let damaged = encoded.replacingOccurrences(of: #""pullsSpent":1"#, with: #""pullsSpent":"# + String(spent))
            return try JSONDecoder().decode(PullPlanner.self, from: Data(damaged.utf8))
        }
        #expect(throws: DecodingError.self) { try restored(spent: -1) }
        var restoredPlanner = try restored(spent: .max)
        try restoredPlanner.markPulled(goalID: engine.id, pityAtPull: 1, at: now)
        #expect(restoredPlanner.archivedPlans.first?.archiveReceipt?.pullsSpent == .max)
    }

    @Test func restoresOutstandingGoalsAndKeepsTheSharedWalletAndPity() throws {
        var planner = PullPlanner(wallet: PullWallet(polychromes: 480, encryptedMasterTapes: 10))
        let first = planner.createPlan(name: "First", goals: [agent, engine], at: now)
        let second = planner.createPlan(name: "Second", goals: [.generic(channel: .exclusive)], select: false, at: now)
        try planner.markPulled(goalID: agent.id, pityAtPull: 4, at: now)

        let archived = planner.archivePlan(id: first.id, at: now)
        #expect(archived)
        #expect(planner.activePlanID == second.id)
        let paused = try #require(planner.archivedPlans.first)
        #expect(!paused.isCompleted)
        #expect(paused.archiveReceipt?.pullsSpent == 4)

        planner = try JSONDecoder().decode(PullPlanner.self, from: JSONEncoder().encode(planner))
        planner.setPity(GachaPity(pulls: 10, guaranteed: true), on: .wEngine, at: now)
        let balance = planner.wallet
        let restored = planner.restorePlan(first.id, at: now)
        #expect(restored)
        #expect(planner.activePlanID == first.id)
        #expect(planner.activeGoals == [engine])
        #expect(planner.wallet == balance)
        #expect(planner.pity(on: .wEngine) == GachaPity(pulls: 10, guaranteed: true))
        #expect(planner.archivedPlans.isEmpty)

        try planner.markPulled(goalID: engine.id, pityAtPull: 15, at: now)
        let completed = try #require(planner.archivedPlans.first)
        #expect(completed.archiveReceipt?.pullsSpent == 9)
        #expect(completed.completedGoals == [agent, engine])
    }

    @Test func duplicatesOutstandingGoalsAndReusesPersistedCompletedReceipts() throws {
        var planner = PullPlanner()
        let original = planner.createPlan(name: "Summer", goals: [agent, engine], at: now)
        try planner.markPulled(goalID: agent.id, pityAtPull: 1, at: now)

        let copied = planner.duplicatePlan(original.id, at: now)
        let duplicate = try #require(copied)
        #expect(duplicate.name == "Summer Copy")
        #expect(duplicate.goals.map(\.kind) == [engine.kind])
        #expect(duplicate.goals.first?.id != engine.id)
        #expect(duplicate.completedGoals.isEmpty)

        let selected = planner.selectPlan(original.id)
        #expect(selected)
        try planner.markPulled(goalID: engine.id, pityAtPull: 2, at: now)
        planner = try JSONDecoder().decode(PullPlanner.self, from: JSONEncoder().encode(planner))
        let receipt = try #require(planner.archivedPlans.first)
        #expect(receipt.isCompleted)
        let restored = planner.restorePlan(receipt.id, at: now)
        #expect(!restored)

        let reused = planner.duplicatePlan(receipt.id, at: now)
        let template = try #require(reused)
        #expect(template.goals.map(\.kind) == [agent.kind, engine.kind])
        #expect(Set(template.goals.map(\.id)).isDisjoint(with: [agent.id, engine.id]))
        #expect(template.archiveReceipt == nil)
        #expect(planner.archivedPlans == [receipt])
    }
}
