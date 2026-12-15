import StationCore
import StationDesignKit
import SwiftUI

struct PullsMarkPulled: Hashable, Sendable {
    struct Change: Hashable, Sendable {
        let title: String
        let before: String
        let after: String
    }

    let planID: UUID
    let goal: PullGoal
    let archivesPlan: Bool
    let name: String
    let art: URL?
    let attribute: Attribute?
    let detail: String
    let copyLabel: String
    let range: ClosedRange<Int>
    let current: Int
    let medianPity: Int
    private let startingPity: GachaPity
    private let wallet: PullWallet?

    init?(_ inputs: PublicInputs, target: PullTarget, engine: GachaProbabilityEngine = GachaProbabilityEngine()) {
        let planner = inputs.archive.plans.planner(of: inputs.uid)
        guard let goal = planner.activeGoals.first(where: { $0.namedTarget == target }) else { return nil }
        self.init(inputs, goalID: goal.id, engine: engine)
    }

    init?(_ inputs: PublicInputs, goalID: UUID, engine: GachaProbabilityEngine = GachaProbabilityEngine()) {
        self.init(PullsContext(inputs, engine: engine), goalID: goalID)
    }

    init?(_ context: PullsContext, goalID: UUID) {
        let planner = context.planner
        guard let plan = planner.activePlan, let goal = plan.goals.first(where: { $0.id == goalID }) else { return nil }
        let channel = goal.channel
        let pity = planner.pity(on: channel)
        let range = PullPlanner.markablePity(from: pity, on: channel, engine: context.engine)
        guard (0..<range.upperBound).contains(pity.pulls) else { return nil }
        planID = plan.id
        self.goal = goal
        archivesPlan = planner.activeGoals.count == 1
        let target = goal.namedTarget
        name = target.map(context.name(of:)) ?? goal.displayTitle
        let agent = target.flatMap { context.catalog.agent($0.agent) }
        art = channel == .wEngine
            ? context.art(target.flatMap { context.catalog.signatureWEngine(of: $0.agent)?.icon })
            : context.art(agent?.circleIcon)
        attribute = agent?.attribute
        detail = (channel == .wEngine ? "W-Engine channel" : "Exclusive channel")
            + (pity.guaranteed ? " · guaranteed" : "")
        let level = (plan.completedGoals + plan.goals).levelLabel(for: goal)
        copyLabel = "\(channel == .wEngine ? "W-Engine" : "Agent") · \(level)"
        self.range = range
        current = pity.pulls
        let median = context.engine.pullsToNextS(on: channel, from: pity)?.pullsNeeded(confidence: 0.5) ?? 1
        medianPity = min(max(pity.pulls + median, range.lowerBound), range.upperBound)
        startingPity = pity
        wallet = planner.wallet
    }

    func caption(at pull: Int) -> (title: String, detail: String) {
        let after = pull - current
        return ("Got \(name) on pity", "\(after) \(after == 1 ? "pull" : "pulls") after \(current)")
    }

    func changes(at pull: Int) -> [Change] {
        var rows = [
            Change(title: pityLabel, before: "\(current)", after: "0"),
            Change(title: "Next S-rank", before: startingPity.guaranteed ? "Guaranteed" : resetOdds, after: resetOdds),
        ]
        if let budget = budgetChange(at: pull) { rows.append(budget) }
        return rows
    }

    var pityLabel: String { goal.channel == .wEngine ? "W-Engine pity" : "Agent pity" }
    var resetOdds: String { goal.channel == .wEngine ? "75/25" : "50/50" }

    func budgetChange(at pull: Int) -> Change? {
        if let wallet {
            let spent = min(pull - current, wallet.limitedPulls)
            return Change(title: "Pulls in hand", before: "\(wallet.limitedPulls)",
                          after: "\(wallet.limitedPulls - spent)")
        }
        return nil
    }

    func debits(at pull: Int) -> String? {
        guard let wallet else { return nil }
        let spent = min(pull - current, wallet.limitedPulls)
        guard spent > 0 else { return nil }
        let tapeCount = min(wallet.encryptedMasterTapes, spent)
        let polychromes = (spent - tapeCount) * PullWallet.polychromesPerPull
        let amounts = [
            tapeCount > 0 ? "\(PullsFormat.number(tapeCount)) \(tapeCount == 1 ? "tape" : "tapes")" : nil,
            polychromes > 0 ? "\(PullsFormat.number(polychromes)) Polychromes" : nil
        ].compactMap { $0 }
        return "Uses \(amounts.joined(separator: " and "))."
    }

    nonisolated func apply(to planner: inout PullPlanner, at date: Date, pityAtPull: Int) {
        guard planner.activePlanID == planID,
              planner.pity(on: goal.channel) == startingPity,
              planner.wallet == wallet else { return }
        try? planner.markPulled(goalID: goal.id, pityAtPull: pityAtPull, at: date)
    }
}

struct PullsMarkPulledSheet: View {
    let target: PullTarget?
    var goalID: UUID? = nil
    var body: some View {
        StationNavigationDrawer(heroHeight: 530) {
            PullsMarkPulledPage(target: target, goalID: goalID)
        }
    }
}

struct PullsMarkPulledPage: View {
    let target: PullTarget?
    let goalID: UUID?
    @State private var selectedGoalID: UUID?
    @State private var pull: Int?
    @Environment(PublicStation.self) private var station
    @Environment(\.dismiss) private var dismiss
    private var save = PullsSave()

    var body: some View {
        let context = PullsContext(station.inputs, engine: GachaProbabilityEngine())
        let choices = context.planner.activeGoals.compactMap {
            PullsMarkPulled(context, goalID: $0.id)
        }
        let requested = selectedGoalID ?? goalID
        let mark = choices.first { choice in
            if let requested { return choice.goal.id == requested }
            if let target { return choice.goal.namedTarget == target }
            return true
        }
        let value = mark.map { min($0.range.upperBound, max($0.range.lowerBound, pull ?? $0.medianPity)) }
        PullsLibraryPage {
            if let mark, let value {
                goalPicker(mark, choices: choices)
                pityControl(mark, value: value)
                preview(mark, value: value)
            } else {
                Text("The target is unavailable to mark.").publicText(PullsStyle.detail)
            }
        } footer: {
            if let mark, let value {
                PullsLibraryKey(title: "Mark \(mark.name) as pulled", running: save.running) {
                    let uid = station.inputs.uid
                    save.run {
                        let saved = await station.updatePlanner { planner, now in
                            mark.apply(to: &planner, at: now, pityAtPull: value)
                        }
                        guard saved, station.inputs.uid == uid,
                              let plan = station.libraryPlanner.plans.first(where: { $0.id == mark.planID })
                        else { return false }
                        return !plan.goals.contains { $0.id == mark.goal.id }
                    } then: {
                        dismiss()
                    }
                }
            }
        }
        .pullsPage("Mark a pull")
        .pullsSaveFeedback(save)
    }

    @ViewBuilder
    private func goalPicker(_ mark: PullsMarkPulled, choices: [PullsMarkPulled]) -> some View {
        if choices.count > 1 {
            Menu {
                ForEach(Array(choices.enumerated()), id: \.element.goal.id) { index, choice in
                    Button {
                        selectedGoalID = choice.goal.id
                        pull = nil
                    } label: {
                        if choice.goal.id == mark.goal.id {
                            Label("\(index + 1). \(choice.name) · \(choice.copyLabel)", systemImage: "checkmark")
                        } else {
                            Text("\(index + 1). \(choice.name) · \(choice.copyLabel)")
                        }
                    }
                }
            } label: {
                goalIdentity(mark, showsPicker: true)
            }
            .menuOrder(.fixed)
            .accessibilityLabel("Goal, \(mark.name), \(mark.copyLabel)")
        } else {
            goalIdentity(mark, showsPicker: false)
        }
    }

    private func goalIdentity(_ mark: PullsMarkPulled, showsPicker: Bool) -> some View {
        HStack(spacing: 12) {
            AgentsPortrait(name: mark.name, art: mark.art, attribute: mark.attribute, radius: 24, monogram: 16)
                .frame(width: 48, height: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text(mark.name).publicText(PullsStyle.rowTitle)
                HStack(spacing: 6) {
                    PublicRankChip("S", color: PublicColor.rankS)
                        .accessibilityLabel("S-rank")
                    Text(mark.copyLabel).publicText(PullsStyle.detail)
                }
            }
            Spacer(minLength: 4)
            if showsPicker {
                Image(systemName: "chevron.down")
                    .fixedPublicFont(.symbol(12, .semibold))
                    .foregroundStyle(PublicColor.detail)
            }
        }
        .contentShape(Rectangle())
    }

    private func pityControl(_ mark: PullsMarkPulled, value: Int) -> some View {
        VStack(spacing: 4) {
            Text("Pity at the S-rank").publicText(PullsStyle.detail)
            HStack(spacing: 12) {
                PullsStepKey(symbol: "minus", label: "One pull earlier", enabled: value > mark.range.lowerBound,
                             size: 44) { step(-1, from: value, in: mark.range) }
                PublicFigure("\(value)", style: PullsStyle.pullsFigure.colored(PullsStyle.green))
                    .publicRoll(number: Double(value))
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel("Pity at the S-rank")
                    .accessibilityValue("\(value)")
                    .accessibilityAdjustableAction { direction in
                        switch direction {
                        case .increment: step(1, from: value, in: mark.range)
                        case .decrement: step(-1, from: value, in: mark.range)
                        @unknown default: break
                        }
                    }
                PullsStepKey(symbol: "plus", label: "One pull later", enabled: value < mark.range.upperBound,
                             size: 44) { step(1, from: value, in: mark.range) }
            }
        }
        .padding(12)
        .publicSurface(.well(radius: 14))
    }

    private func preview(_ mark: PullsMarkPulled, value: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            previewRow("Pulls spent", "\(value) − \(mark.current) = \(value - mark.current)")
            PullsHairline()
            if let budget = mark.budgetChange(at: value) {
                previewRow("Budget", "\(budget.before) → \(budget.after) pulls")
                PullsHairline()
            }
            previewRow(mark.pityLabel, "0 · \(mark.resetOdds)")
            Text([mark.debits(at: value), "Imported History keeps its original records."].compactMap { $0 }
                .joined(separator: " "))
                .publicText(PullsStyle.detail)
                .padding(.top, 7)
        }
    }

    private func previewRow(_ title: String, _ detail: String) -> some View {
        PullsLibraryLine(title: title) { Text(detail).publicText(PullsStyle.detail) }
    }

    private func step(_ change: Int, from value: Int, in range: ClosedRange<Int>) {
        pull = min(range.upperBound, max(range.lowerBound, value + change))
    }
}
