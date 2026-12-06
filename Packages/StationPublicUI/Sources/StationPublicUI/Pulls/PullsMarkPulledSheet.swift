import StationCore
import StationDesignKit
import SwiftUI

struct PullsMarkPulled: Hashable, Sendable {
    struct Change: Hashable, Sendable {
        let title: String
        let before: String
        let after: String
    }

    let target: PullTarget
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
        guard planner.queue.contains(target) else { return nil }
        let context = PullsContext(inputs, engine: engine)
        let channel = target.channel
        let pity = planner.pity(on: channel)
        self.target = target
        name = context.name(of: target)
        let agent = inputs.catalog.agent(target.agent)
        art = channel == .wEngine ? context.art(inputs.catalog.signatureWEngine(of: target.agent)?.icon)
            : context.art(agent?.portrait)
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
        let odds = target.channel == .wEngine ? "75/25" : "50/50"
        var rows = [
            Change(title: target.channel == .wEngine ? "W-Engine pity" : "Agent pity", before: "\(current)", after: "0"),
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
    @State private var pull: Int?
    @Environment(PublicStation.self) private var station
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        if let target, let mark = PullsMarkPulled(station.inputs, target: target) {
            let pull = pull ?? mark.medianPity
            let caption = mark.caption(at: pull)
            StationDrawer(.fitted) {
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
                Button("Mark pulled") {
                    Task {
                        await station.markPulled(target, pityAtPull: pull)
                        dismiss()
                    }
                }
                .buttonStyle(PullsStyle.sheetKey(.lit))
                Text("Your next Signal Search import replaces this with the real record.")
                    .publicText(PullsStyle.muted)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            }
        } else {
            StationDrawer(.fitted) {
                StationDrawerHeader("Mark pulled")
                Text("Nothing to mark: the target left the queue.").publicText(PullsStyle.detail)
            }
        }
    }
}
