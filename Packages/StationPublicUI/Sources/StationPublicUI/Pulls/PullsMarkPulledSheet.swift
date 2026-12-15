import StationCore
import StationDesignKit
import SwiftUI

struct PullsMarkPulled: Hashable, Sendable {
    struct Change: Hashable, Sendable {
        let title: String
        let before: String
        let after: String
    }

    let goal: PullGoal
    let archivesPlan: Bool
    let name: String
    let art: URL?
    let attribute: Attribute?
    let detail: String
    let range: ClosedRange<Int>
    let current: Int
    let medianPity: Int
    private let guaranteed: Bool
    private let wallet: PullWallet?

    init?(_ inputs: PublicInputs, target: PullTarget, engine: GachaProbabilityEngine = GachaProbabilityEngine()) {
        let planner = inputs.archive.plans.planner(of: inputs.uid)
        guard let goal = planner.activeGoals.first(where: { $0.namedTarget == target }) else { return nil }
        self.init(inputs, goalID: goal.id, engine: engine)
    }

    init?(_ inputs: PublicInputs, goalID: UUID, engine: GachaProbabilityEngine = GachaProbabilityEngine()) {
        let context = PullsContext(inputs, engine: engine)
        let planner = context.planner
        guard let goal = planner.activeGoals.first(where: { $0.id == goalID }) else { return nil }
        let channel = goal.channel
        let pity = planner.pity(on: channel)
        self.goal = goal
        archivesPlan = planner.activeGoals.count == 1
        let target = goal.namedTarget
        name = target.map(context.name(of:)) ?? goal.displayTitle
        let agent = target.flatMap { inputs.catalog.agent($0.agent) }
        art = channel == .wEngine
            ? context.art(target.flatMap { inputs.catalog.signatureWEngine(of: $0.agent)?.icon })
            : context.art(agent?.circleIcon)
        attribute = agent?.attribute
        detail = (channel == .wEngine ? "W-Engine channel" : "Exclusive channel")
            + (pity.guaranteed ? " · guaranteed" : "")
        range = PullPlanner.markablePity(from: pity, on: channel, engine: engine)
        current = pity.pulls
        let median = engine.pullsToNextS(on: channel, from: pity)?.pullsNeeded(confidence: 0.5) ?? 1
        medianPity = min(max(pity.pulls + median, range.lowerBound), range.upperBound)
        guaranteed = pity.guaranteed
        wallet = planner.wallet
    }

    func caption(at pull: Int) -> (title: String, detail: String) {
        let after = pull - current
        return ("Got \(name) on pity", "\(after) \(after == 1 ? "pull" : "pulls") after \(current)")
    }

    func changes(at pull: Int) -> [Change] {
        let odds = goal.channel == .wEngine ? "75/25" : "50/50"
        var rows = [
            Change(title: goal.channel == .wEngine ? "W-Engine pity" : "Agent pity", before: "\(current)", after: "0"),
            Change(title: "Next S-rank", before: guaranteed ? "Guaranteed" : odds, after: odds),
        ]
        if let wallet {
            let spent = min(pull - current, wallet.limitedPulls)
            rows.append(Change(title: "Pulls in hand", before: "\(wallet.limitedPulls)",
                               after: "\(wallet.limitedPulls - spent)"))
        }
        return rows
    }
}

struct PullsMarkPulledSheet: View {
    let target: PullTarget?
    var goalID: UUID? = nil
    @State private var pull: Int?
    @Environment(PublicStation.self) private var station
    private var save = PullsSave()

    var body: some View {
        if let mark = goalID.flatMap({ PullsMarkPulled(station.inputs, goalID: $0) })
            ?? target.flatMap({ PullsMarkPulled(station.inputs, target: $0) }) {
            let pull = min(mark.range.upperBound, max(mark.range.lowerBound, pull ?? mark.medianPity))
            let caption = mark.caption(at: pull)
            StationDrawer(.heroPeek, dismissDisabled: save.running) {
                StationDrawerHeader("Mark pulled")
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 12) {
                        AgentsPortrait(name: mark.name, art: mark.art, attribute: mark.attribute, radius: 12,
                                       monogram: 16)
                            .frame(width: 48, height: 48)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(mark.name).publicText(PullsStyle.rowTitle)
                            Text(mark.detail).publicText(PullsStyle.muted)
                        }
                    }
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(caption.title).publicText(PullsStyle.cardTitle.colored(PublicColor.detail))
                            Text(caption.detail).publicText(PullsStyle.muted)
                        }
                        Spacer(minLength: 8)
                        PullsStepKey(symbol: "minus", label: "One pull earlier", enabled: pull > mark.range.lowerBound,
                                     size: 34) { self.pull = max(mark.range.lowerBound, pull - 1) }
                        PublicFigure("\(pull)", style: PullsStyle.pullsFigure)
                            .publicRoll(number: Double(pull))
                            .frame(minWidth: 54)
                            .accessibilityLabel("Pity at the pull")
                        PullsStepKey(symbol: "plus", label: "One pull later", enabled: pull < mark.range.upperBound,
                                     size: 34) { self.pull = min(mark.range.upperBound, pull + 1) }
                    }
                    .padding(12)
                    .publicSurface(.well(radius: 14))
                }
                .padding(14)
                .publicSurface(.drawerGroup(radius: 18))
                VStack(spacing: 0) {
                    ForEach(Array(mark.changes(at: pull).enumerated()), id: \.element) { index, change in
                        if index > 0 { PullsHairline() }
                        HStack(spacing: 10) {
                            Text(change.title).publicText(PullsStyle.body)
                            Spacer(minLength: 8)
                            Text(change.before).publicText(PullsStyle.detail)
                            Image(systemName: "arrow.right")
                                .fixedPublicFont(.symbol(11, .semibold))
                                .foregroundStyle(PublicColor.faint)
                            Text(change.after).publicText(PullsStyle.incomeAmount)
                                .frame(minWidth: 56, alignment: .trailing)
                                .publicRoll(change.after)
                        }
                        .frame(minHeight: 44)
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(.horizontal, 14)
                .publicSurface(.drawerGroup(radius: 18))
            } footer: {
                let title = mark.archivesPlan ? "Mark pulled & Archive Plan" : "Mark pulled"
                Button(save.running ? "Saving…" : title) {
                    save.run {
                        await station.markPulled(goalID: mark.goal.id, pityAtPull: pull)
                        let planner = station.inputs.archive.plans.planner(of: station.inputs.uid)
                        return !planner.activeGoals.contains { $0.id == mark.goal.id }
                    }
                }
                .buttonStyle(PullsStyle.sheetKey(.lit, working: save.running))
                .disabled(save.running)
                .padding(.horizontal, PublicMetric.gutter)
                .padding(.bottom, 8)
            }
            .pullsSaveFeedback(save)
        } else {
            StationDrawer(.heroPeek) {
                StationDrawerHeader("Mark pulled")
                Text("Nothing to mark: the target left the queue.").publicText(PullsStyle.detail)
            }
        }
    }
}
