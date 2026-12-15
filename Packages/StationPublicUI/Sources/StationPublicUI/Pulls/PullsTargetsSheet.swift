import StationCore
import StationDesignKit
import SwiftUI

struct PullsEditTargetsSheet: View {
    let board: PullsBoard
    let oddsUnavailable: Bool

    var body: some View {
        if let plan = board.plans.active {
            PullsPlanEditor(entry: .edit(plan.id), plan: plan)
        } else {
            PullsPlanEditor(entry: .new, plan: nil)
        }
    }
}

extension View {
    func goalListRow() -> some View {
        listRowInsets(EdgeInsets(top: 0, leading: 22, bottom: 0, trailing: 22))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }
}

struct PullsGoalRow: View {
    let goal: PullGoal
    let goals: [PullGoal]
    let editing: Bool

    var body: some View {
        let index = goals.firstIndex(of: goal) ?? 0
        let engine = goal.channel == .wEngine
        let subtitle = "\(engine ? "W-Engine" : "Agent") · \(goals.levelLabel(for: goal))"
        HStack(spacing: 8) {
            Text("\(index + 1)").publicText(PullsStyle.number.colored(PublicColor.detail))
                .frame(minWidth: 20, alignment: .leading)
            PullsGoalSubject(id: goal.namedTarget?.agent, engine: engine, fallback: goal.displayTitle,
                             detail: subtitle)
            if editing {
                Image(systemName: "chevron.right")
                    .foregroundStyle(PublicColor.detail)
                    .accessibilityHidden(true)
            }
        }
        .frame(minHeight: editing ? 70 : 74)
        .contentShape(.rect)
        .overlay(alignment: .bottom) {
            if editing { PullsHairline().padding(.leading, 88) }
        }
        .accessibilityElement(children: .combine)
    }
}

struct PullsGoalOrder: View {
    @State var goals: [PullGoal]
    let apply: ([PullGoal]) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(PublicStation.self) private var station
    @State private var moved: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("PULL FIRST").publicText(PullsStyle.kicker)
                .padding(.horizontal, 22)
                .padding(.vertical, 12)
            List {
                ForEach(goals) { goal in
                    PullsGoalRow(goal: goal, goals: goals, editing: false)
                        .goalListRow()
                        .accessibilityActions {
                            if let index = goals.firstIndex(of: goal) {
                                if index > 0 && canMove(index, to: index - 1) {
                                    Button("Move up") { move(IndexSet(integer: index), to: index - 1) }
                                }
                                if index + 1 < goals.count && canMove(index, to: index + 2) {
                                    Button("Move down") { move(IndexSet(integer: index), to: index + 2) }
                                }
                            }
                        }
                }
                .onMove(perform: move)
                VStack(alignment: .leading, spacing: 14) {
                    PullsHairline()
                    if let consequence { Text(consequence).publicText(PullsStyle.rowTitle) }
                    Text("Your budget goes to the first goal, then the next. Each copy follows its previous level.")
                        .publicText(PullsStyle.detail)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 20)
                .goalListRow()
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            #if os(iOS)
            .environment(\.editMode, .constant(.active))
            #endif
        }
        .pullsPage("Reorder goals")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") {
                    apply(goals)
                    dismiss()
                }
                .buttonStyle(.publicKey(.lit, compact: true))
            }
            .sharedBackgroundVisibility(.hidden)
        }
        .sensoryFeedback(PublicHaptics.selection, trigger: goals)
    }

    private func canMove(_ index: Int, to destination: Int) -> Bool {
        goals.moving(IndexSet(integer: index), to: destination) != goals
    }

    private func move(_ indices: IndexSet, to destination: Int) {
        let order = goals.moving(indices, to: destination)
        guard order != goals, let index = indices.first else { return }
        moved = goals[index].id
        goals = order
    }

    private var consequence: String? {
        guard goals.count > 1 else { return nil }
        let index = min(goals.firstIndex { $0.id == moved } ?? 0, goals.count - 2)
        let context = PullsContext(station.inputs, engine: GachaProbabilityEngine())
        func name(_ goal: PullGoal) -> String {
            goal.namedTarget.map(context.name(of:)) ?? goal.displayTitle
        }
        return "Pull \(name(goals[index])) before \(name(goals[index + 1]))"
    }
}
