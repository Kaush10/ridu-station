import StationCore
import StationDesignKit
import SwiftUI

struct PullsMarkPulled: Hashable, Sendable {
    struct Change: Hashable, Sendable {
        let title: String
        let before: String
        let after: String
    }

    /// What the S-rank turned out to be. A loss leaves the goal in the plan and guarantees the next S-rank.
    enum Outcome: Hashable, Sendable {
        case got, lost
    }

    struct Entry: Hashable, Sendable {
        let mark: PullsMarkPulled
        let outcome: Outcome
        let pull: Int
    }

    private let uid: GameUID?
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
        self.init(PullsContext(inputs, engine: engine), uid: inputs.uid, goalID: goalID)
    }

    init?(_ context: PullsContext, uid: GameUID?, goalID: UUID) {
        let planner = context.planner
        guard let plan = planner.activePlan, let goal = plan.goals.first(where: { $0.id == goalID }) else { return nil }
        let channel = goal.channel
        let pity = planner.pity(on: channel)
        let range = PullPlanner.markablePity(from: pity, on: channel, engine: context.engine)
        guard (0..<range.upperBound).contains(pity.pulls) else { return nil }
        self.uid = uid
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

    func changes(at pull: Int, outcome: Outcome = .got) -> [Change] {
        var rows = [
            Change(title: pityLabel, before: "\(current)", after: "0"),
            Change(title: "Next S-rank", before: startingPity.guaranteed ? Self.guaranteed : resetOdds,
                   after: outcome == .lost ? Self.guaranteed : resetOdds),
        ]
        if let budget = budgetChange(at: pull) { rows.append(budget) }
        return rows
    }

    func goalChange(_ outcome: Outcome) -> Change {
        Change(title: "Goal", before: "In plan",
               after: outcome == .lost ? "In plan" : archivesPlan ? "Plan complete" : "Pulled")
    }

    static let guaranteed = "Guaranteed"
    /// A guaranteed S-rank is always the goal, so only an open 50/50 or 75/25 can be lost.
    var canLose: Bool { PullPlanner.canLose(from: startingPity, on: goal.channel) }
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

    /// What the save takes from the wallet, and how far the wallet falls short of the pulls spent.
    func debits(at pull: Int) -> String? {
        guard let wallet else { return nil }
        let pulls = pull - current
        let spent = min(pulls, wallet.limitedPulls)
        let tapeCount = min(wallet.encryptedMasterTapes, spent)
        let polychromes = (spent - tapeCount) * PullWallet.polychromesPerPull
        let amounts = [
            tapeCount > 0 ? "\(PullsFormat.number(tapeCount)) \(tapeCount == 1 ? "tape" : "tapes")" : nil,
            polychromes > 0 ? "\(PullsFormat.number(polychromes)) Polychromes" : nil
        ].compactMap { $0 }
        let lines = [
            amounts.isEmpty ? nil : "Uses \(amounts.joined(separator: " and ")).",
            spent < pulls ? "Your budget covers \(spent) of \(pulls) pulls." : nil
        ].compactMap { $0 }
        return lines.isEmpty ? nil : lines.joined(separator: " ")
    }

    /// Every Proxy's first queue uses the same default plan ID, so the plan alone can't say whose result this is.
    nonisolated func apply(to archive: inout PublicArchive, at date: Date, pityAtPull: Int,
                           outcome: Outcome) throws(PublicArchiveError) {
        guard archive.profiles.selectedUID == uid else { throw .pullAccountChanged }
        try archive.plans.update(for: uid) { (planner: inout PullPlanner) throws(PublicArchiveError) in
            try apply(to: &planner, at: date, pityAtPull: pityAtPull, outcome: outcome)
        }
    }

    private nonisolated func apply(to planner: inout PullPlanner, at date: Date, pityAtPull: Int,
                                   outcome: Outcome) throws(PublicArchiveError) {
        guard planner.activePlanID == planID, planner.activeGoals.contains(goal),
              planner.pity(on: goal.channel) == startingPity,
              planner.wallet == wallet else { throw .pullPityReviewChanged }
        do {
            switch outcome {
            case .got: try planner.markPulled(goalID: goal.id, pityAtPull: pityAtPull, at: date)
            case .lost: try planner.markLost(goalID: goal.id, pityAtPull: pityAtPull, at: date)
            }
        } catch {
            throw .pullPityReviewChanged
        }
    }
}

extension PublicStation {
    func recordResult(_ result: PullsMarkPulled.Entry) async -> Bool {
        let date = now()
        return await write { (archive: inout PublicArchive) throws(PublicArchiveError) in
            try result.mark.apply(to: &archive, at: date, pityAtPull: result.pull, outcome: result.outcome)
        }
    }
}

struct PullsMarkPulledSheet: View {
    let target: PullTarget?
    var goalID: UUID? = nil

    var body: some View {
        PullsResultSource(target: target, goalID: goalID, pushed: false)
    }
}

/// The same form as a step inside the plan editor, which owns the sheet and the back button.
struct PullsMarkPulledPage: View {
    let target: PullTarget?
    let goalID: UUID?

    var body: some View {
        PullsResultSource(target: target, goalID: goalID, pushed: true)
    }
}

// Separate the slider from the probability work used to seed a result.
private struct PullsResultSource: View {
    let target: PullTarget?
    let goalID: UUID?
    let pushed: Bool
    @Environment(PublicStation.self) private var station

    var body: some View {
        let context = PullsContext(station.inputs, engine: GachaProbabilityEngine())
        let choices = context.planner.activeGoals.compactMap {
            PullsMarkPulled(context, uid: station.inputs.uid, goalID: $0.id)
        }
        let first = choices.first { target == nil || $0.goal.namedTarget == target }
        PullsResultForm(choices: choices, opening: goalID ?? first?.goal.id, pushed: pushed)
    }
}

private struct PullsResultForm: View {
    let choices: [PullsMarkPulled]
    let opening: UUID?
    let pushed: Bool
    @State private var selectedGoalID: UUID?
    @State private var outcome = PullsMarkPulled.Outcome.got
    @State private var pull: Int?
    /// The result being saved stays up until the sheet closes, so the saved plan can't rewrite it on the way out.
    @State private var submitted: PullsMarkPulled.Entry?
    @State private var scrubbing = false
    @Environment(PublicStation.self) private var station
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    private var save = PullsSave()

    var body: some View {
        let result = submitted ?? current(in: choices)
        Group {
            if pushed {
                PullsLibraryPage {
                    form(result, choices: choices)
                } footer: {
                    if let result {
                        saveKey(result)
                            .padding(.horizontal, PublicMetric.gutter)
                            .padding(.vertical, 8)
                    }
                }
                .pullsPage("Record S-rank")
            } else {
                StationDrawer(.fitted, spacing: 14, dismissDisabled: save.running) {
                    StationDrawerHeader("Record S-rank") {
                        MetalKey(result == nil ? "Done" : "Cancel", compact: true) { dismiss() }
                    }
                    form(result, choices: choices)
                    if let result { saveKey(result) }
                }
            }
        }
        .pullsSaveFeedback(save)
    }

    private func current(in choices: [PullsMarkPulled]) -> PullsMarkPulled.Entry? {
        let requested = selectedGoalID ?? opening
        let mark = choices.first { $0.goal.id == requested }
        return mark.map { mark in
            PullsMarkPulled.Entry(mark: mark, outcome: mark.canLose ? outcome : .got,
                                  pull: min(mark.range.upperBound, max(mark.range.lowerBound, pull ?? mark.medianPity)))
        }
    }

    @ViewBuilder
    private func form(_ result: PullsMarkPulled.Entry?, choices: [PullsMarkPulled]) -> some View {
        if let result {
            goalPicker(result.mark, choices: choices)
            VStack(spacing: 14) {
                outcomeControl(result)
                pityControl(result)
            }
            .padding(12)
            .publicSurface(.slab())
            ledger(result)
            Text([result.mark.debits(at: result.pull), "Imported History stays unchanged."].compactMap { $0 }
                .joined(separator: " "))
                .publicText(PullsStyle.muted)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            Text("This goal isn’t in your active plan.").publicText(PullsStyle.detail)
        }
    }

    @ViewBuilder
    private func goalPicker(_ mark: PullsMarkPulled, choices: [PullsMarkPulled]) -> some View {
        if choices.count > 1 {
            Menu {
                Picker("Goal", selection: Binding(get: { mark.goal.id }, set: { if $0 != mark.goal.id { choose($0, from: mark) } })) {
                    ForEach(Array(choices.enumerated()), id: \.element.goal.id) { index, choice in
                        Text("\(index + 1). \(choice.name) · \(choice.copyLabel)").tag(choice.goal.id)
                    }
                }
            } label: {
                goalIdentity(mark, showsPicker: true)
            }
            .menuOrder(.fixed)
            .accessibilityLabel("Goal, \(mark.name), \(mark.copyLabel)")
        } else {
            goalIdentity(mark, showsPicker: false)
                .accessibilityElement(children: .combine)
        }
    }

    private func choose(_ id: UUID, from mark: PullsMarkPulled) {
        selectedGoalID = id
        outcome = .got
        if choices.first(where: { $0.goal.id == id })?.goal.channel != mark.goal.channel { pull = nil }
    }

    private func goalIdentity(_ mark: PullsMarkPulled, showsPicker: Bool) -> some View {
        HStack(spacing: 12) {
            AgentsPortrait(name: mark.name, art: mark.art, attribute: mark.attribute, radius: 24, monogram: 16)
                .frame(width: 48, height: 48)
            VStack(alignment: .leading, spacing: 3) {
                Text(mark.name).publicText(PullsStyle.rowTitle)
                HStack(spacing: 6) {
                    PublicRankChip("S", color: PublicColor.rankS)
                        .accessibilityLabel("S-rank")
                    Text(mark.copyLabel).publicText(PullsStyle.detail)
                }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 4)
            if showsPicker {
                Image(systemName: "chevron.up.chevron.down")
                    .fixedPublicFont(.symbol(12, .semibold))
                    .foregroundStyle(PublicColor.detail)
            }
        }
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private func outcomeControl(_ result: PullsMarkPulled.Entry) -> some View {
        if result.mark.canLose {
            Picker("Result", selection: Binding(get: { result.outcome }, set: { outcome = $0 })) {
                Text("Got it").tag(PullsMarkPulled.Outcome.got)
                Text("Lost \(result.mark.resetOdds)").tag(PullsMarkPulled.Outcome.lost)
            }
            .pickerStyle(.segmented)
            .sensoryFeedback(PublicHaptics.segment, trigger: outcome)
        } else {
            Text("This S-rank is guaranteed.")
                .publicText(PullsStyle.detail.colored(PullsStyle.green))
                .frame(maxWidth: .infinity)
        }
    }

    private func pityControl(_ result: PullsMarkPulled.Entry) -> some View {
        let range = result.mark.range
        let value = result.pull
        let tint = result.outcome == .got ? PullsStyle.green : PublicColor.text
        return VStack(spacing: 6) {
            Text("S-rank landed at pity").publicText(PullsStyle.detail).accessibilityHidden(true)
            HStack(spacing: 12) {
                PullsStepKey(symbol: "minus", label: "One pull earlier", enabled: value > range.lowerBound,
                             size: PublicMetric.tap) { step(-1, from: value, in: range) }
                PublicFigure("\(value)", style: PullsStyle.pullsFigure, color: tint)
                    .publicRoll(number: Double(value))
                    .transaction { if scrubbing { $0.disablesAnimations = true } }
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel("S-rank landed at pity")
                    .accessibilityValue("\(value)")
                    .accessibilityAdjustableAction { direction in
                        switch direction {
                        case .increment: step(1, from: value, in: range)
                        case .decrement: step(-1, from: value, in: range)
                        @unknown default: break
                        }
                    }
                PullsStepKey(symbol: "plus", label: "One pull later", enabled: value < range.upperBound,
                             size: PublicMetric.tap) { step(1, from: value, in: range) }
            }
            // The figure starts on the typical landing, so it reads as an estimate until the player sets it.
            Text(result.mark.caption(at: value).detail + (pull == nil && range.count > 1 ? " · estimate" : ""))
                .publicText(PullsStyle.detail)
            if range.lowerBound < range.upperBound {
                Slider(value: Binding(get: { Double(value) }, set: { pull = Int($0.rounded()) }),
                       in: Double(range.lowerBound)...Double(range.upperBound),
                       onEditingChanged: { scrubbing = $0 })
                    .tint(tint)
                    .sensoryFeedback(PublicHaptics.selection, trigger: value) { _, _ in scrubbing }
                    .accessibilityHidden(true)
            }
        }
        .animation(PublicMotion.light, value: result.outcome)
    }

    private func step(_ change: Int, from value: Int, in range: ClosedRange<Int>) {
        pull = min(range.upperBound, max(range.lowerBound, value + change))
    }

    private func ledger(_ result: PullsMarkPulled.Entry) -> some View {
        let rows = [result.mark.goalChange(result.outcome)]
            + result.mark.changes(at: result.pull, outcome: result.outcome)
        return VStack(spacing: 0) {
            ForEach(rows, id: \.title) { row in
                if row.title != rows.first?.title { PullsHairline() }
                ledgerRow(row)
            }
        }
        .padding(.horizontal, 12)
        .publicSurface(.well(radius: 12))
        .animation(PublicMotion.light, value: result.outcome)
    }

    /// An arrow marks what the save changes. A value it leaves alone stands by itself.
    private func ledgerRow(_ row: PullsMarkPulled.Change) -> some View {
        let changed = row.before != row.after
        let layout = typeSize.publicStacks
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(spacing: 12))
        let ink = !changed ? PublicColor.detail
            : row.after == PullsMarkPulled.guaranteed ? PullsStyle.green : PublicColor.text
        return layout {
            Text(row.title)
                .publicText(PullsStyle.detail)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 7) {
                if changed {
                    Text(row.before).publicText(PullsStyle.detail)
                    Image(systemName: "arrow.right")
                        .fixedPublicFont(.symbol(10, .semibold))
                        .foregroundStyle(PublicColor.detail)
                }
                Text(row.after)
                    .publicText(PullsStyle.detail.colored(ink))
                    .contentTransition(.opacity)
            }
            .fixedSize()
        }
        .padding(.vertical, 6)
        .frame(minHeight: 36)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.title)
        .accessibilityValue(changed ? "\(row.before) to \(row.after)" : row.after)
    }

    private func saveKey(_ result: PullsMarkPulled.Entry) -> some View {
        let title = result.outcome == .got
            ? "Save \(result.mark.name) pull" : "Save \(result.mark.resetOdds) loss"
        return Button(save.running ? "Saving…" : title) { record(result) }
            .buttonStyle(PullsStyle.sheetKey(.lit, working: save.running))
    }

    private func record(_ result: PullsMarkPulled.Entry) {
        submitted = result
        save.run {
            let saved = await station.recordResult(result)
            if !saved { submitted = nil }
            return saved
        } then: {
            dismiss()
        }
    }
}
