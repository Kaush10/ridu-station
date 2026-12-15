import Foundation
import StationCore
import Testing
@testable import StationPublicUI

@MainActor
struct PullsPlanEditorTests {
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
        draft.engine = 1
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
        draft.mindscape = nil
        #expect(draft.initialGoals().map(\.channel) == [.wEngine])
        draft.engine = nil
        #expect(!draft.canSave)
    }

    @Test func unreleasedPlanKeepsItsLabeledGenericGoals() {
        var draft = PullsPlanEditor.Draft(entry: .unreleased, plan: nil)
        #expect(!draft.canSave)
        draft.name = "  Future agent "
        draft.engine = 1
        draft.stickerID = "sticker"
        draft.stickerLabel = "  Proxy "
        #expect(draft.canSave)
        #expect(draft.avatar == .riduStroll(stickerID: "sticker", customLabel: "Proxy"))
        #expect(draft.initialGoals().map(\.displayTitle) == ["Future agent", "Future agent's W-Engine"])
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
