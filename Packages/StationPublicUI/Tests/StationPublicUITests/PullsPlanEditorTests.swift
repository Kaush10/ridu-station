import Foundation
import StationCore
import Testing
@testable import StationPublicUI

@MainActor
struct PullsPlanEditorTests {
    @Test func newGoalIdentityAloneDoesNotBlockDismissal() {
        var draft = PullsPlanEditor.Draft(entry: .new, plan: nil)
        #expect(!draft.isDirty)
        draft.name = "Save for next patch"
        #expect(draft.isDirty)
        draft.name = ""
        #expect(!draft.isDirty)
        draft.mode = .catalog
        draft.agent = AgentID(1161)
        #expect(draft.isDirty)
        draft.mode = .empty
        #expect(!draft.isDirty)
        draft.firstGoal.kind = .both
        #expect(draft.isDirty)
    }

    @Test func newPlanFollowsTheCurrentChoiceWithoutRewritingTheName() {
        var draft = PullsPlanEditor.Draft(entry: .new, plan: nil)
        #expect(draft.canSave)
        #expect(draft.avatar == .none)
        #expect(draft.initialGoals().map(\.kind) == [.generic(channel: .exclusive, label: nil, isDuplicate: false)])

        draft.mode = .catalog
        #expect(!draft.canSave)
        draft.agent = AgentID(1161)
        #expect(draft.canSave)
        #expect(draft.defaultName(in: .bundled) == "Lighter")
        draft.name = "My savings"
        draft.firstGoal.kind = .both
        draft.agent = AgentID(1601)
        #expect(draft.initialGoals().compactMap(\.namedTarget) == TargetPlan(agent: AgentID(1601), "M0W1")?.targets)

        for mode in [PullsPlanEditor.Mode.empty, .chibi] {
            draft.mode = mode
            #expect(draft.initialGoals().allSatisfy { $0.namedTarget == nil })
            #expect(draft.defaultName(in: .bundled) == nil)
            #expect(draft.name == "My savings")
        }
        draft.mode = .catalog
        draft.generic = true
        #expect(draft.avatar == .agent(AgentID(1601)))
        #expect(draft.initialGoals().allSatisfy { $0.namedTarget == nil })
        draft.firstGoal.kind = .engine
        #expect(draft.initialGoals().map(\.channel) == [.wEngine])
        draft.firstGoal.engineCopies = 0
        #expect(!draft.canSave)
    }

    @Test func unreleasedPlanKeepsItsLabeledGenericGoals() {
        var draft = PullsPlanEditor.Draft(entry: .unreleased, plan: nil)
        #expect(!draft.canSave)
        draft.name = "  Future agent "
        draft.firstGoal.kind = .both
        draft.stickerID = "sticker"
        draft.stickerLabel = "  Proxy "
        #expect(draft.canSave)
        #expect(draft.avatar == .riduStroll(stickerID: "sticker", customLabel: "Proxy"))
        #expect(draft.initialGoals().map(\.displayTitle) == ["Future agent", "Future agent's W-Engine"])
    }

    @Test func copiesKeepTheirPriorityAndCountsWhenSwitchingKinds() throws {
        var draft = PullsGoalDraft()
        draft.choose(AgentID(1161))
        draft.kind = .both
        draft.agentCopies = 3
        draft.engineCopies = 2
        #expect(draft.levels == [.mindscape(0), .wEngine(refinement: 1), .mindscape(1), .mindscape(2),
                                 .wEngine(refinement: 2)])
        draft.kind = .engine
        #expect(draft.makeGoals().compactMap(\.namedTarget).map(\.description) == ["W1", "W2"])
        draft.choose(nil)
        #expect(draft.makeGoals().allSatisfy { $0.channel == .wEngine && $0.namedTarget == nil })
        draft.kind = .both
        draft.priority = .mindscapesFirst
        #expect(draft.makeGoals().map(\.channel) == [.exclusive, .exclusive, .exclusive, .wEngine, .wEngine])
        draft.agentCopies = 7
        draft.engineCopies = 5
        #expect(draft.makeGoals().count == 12)
        draft.agentCopies = 8
        #expect(!draft.valid)
        draft.agentCopies = 1
        draft.engineCopies = 6
        #expect(!draft.valid)
    }

    @Test func reorderAndEditPreserveInterleavedIDsAndBlockCopyInversions() {
        let queue = PullsPlanPreset.goals(agent: AgentID(1161), label: nil, mindscape: 1, engine: 1)
        let reordered = queue.moving(IndexSet(integer: 2), to: 1)
        #expect(reordered == [queue[0], queue[2], queue[1]])
        #expect(reordered.moving(IndexSet(integer: 2), to: 0) == reordered)
        let other = PullGoal.generic(channel: .exclusive)
        let interleaved = [queue[0], other, queue[2], queue[1]]
        #expect(interleaved.removing(queue[0]) == [other, queue[2], queue[0]])
        var edit = PullsGoalDraft(queue: interleaved, editing: queue[2])
        #expect(edit.applying(to: interleaved) == interleaved)
        edit.agentCopies = 3
        let updated = edit.applying(to: interleaved)
        #expect(Array(updated.prefix(4)) == interleaved)
        #expect(updated.last?.namedTarget?.description == "M2")
        var next = PullsGoalDraft(queue: updated)
        next.choose(AgentID(1161))
        #expect(next.makeGoals().first?.namedTarget?.description == "M3")
    }

    @Test func renamingAndResizingAfterAPullKeepsProgressAndRejectsStaleEdits() async throws {
        let station = try await openScene(.pullsColdStart)
        let goals = PullsPlanPreset.goals(agent: AgentID(1161), label: nil, mindscape: 1, engine: 1)
        let saved = await station.savePlan(id: nil, name: "Original", goals: goals, avatar: .none)
        #expect(saved)
        let before = try #require(station.libraryPlanner.activePlan)
        await station.markPulled(goalID: goals[0].id, pityAtPull: 5)
        let current = try #require(station.libraryPlanner.activePlan)
        let stale = await station.saveGoalChanges(to: before, name: "Stale", avatar: .none, goals: goals)
        #expect(!stale)
        var edit = PullsGoalDraft(queue: current.goals, editing: goals[1], completed: current.completedGoals)
        edit.agentCopies = 2
        edit.priority = .mindscapesFirst
        let updated = edit.applying(to: current.goals)
        #expect(updated.compactMap(\.namedTarget).map(\.description) == ["M1", "M2", "W1"])
        let committed = await station.saveGoalChanges(to: current, name: " Winter ", avatar: .none, goals: updated)
        #expect(committed)
        let final = try #require(station.libraryPlanner.activePlan)
        #expect(final.name == "Winter")
        #expect(final.id == before.id)
        #expect(final.completedGoals == [goals[0]])
        #expect(final.goals == updated)
    }

    @Test func quickStartAndOptionalAgentEditsKeepTheOriginalPlanAndWallet() async throws {
        let station = try await openScene(.pullsColdStart)
        await station.setWallet(PullWallet(polychromes: 1_600, encryptedMasterTapes: 12, residualSignal: 32)!)
        await station.stepPity(on: .exclusive, by: 20)
        let before = station.pullsBoard().simulation.planner
        let started = await station.startGenericPlan()
        #expect(started)
        let plan = try #require(station.pullsBoard().plans.active)
        #expect(plan.avatar == .none)
        #expect(plan.goals.count == 1)
        #expect(plan.goals.first?.namedTarget == nil)
        var edit = PullsPlanEditor.Draft(entry: .edit(plan.id), plan: plan)
        edit.mode = .catalog
        edit.agent = AgentID(1161)
        edit.name = "  Winter fund  "
        #expect(edit.initialGoals().isEmpty)
        let saved = await station.savePlan(id: edit.planID, name: edit.name, goals: edit.initialGoals(),
                                           avatar: edit.avatar)
        #expect(saved)
        let updated = station.pullsBoard().simulation.planner
        #expect(updated.activePlanID == plan.id)
        #expect(updated.activePlan?.name == "Winter fund")
        #expect(updated.activePlan?.avatar == .agent(AgentID(1161)))
        #expect(updated.activeGoals == plan.goals)
        #expect(updated.wallet == before.wallet)
        #expect(updated.pity == before.pity)
    }
}
