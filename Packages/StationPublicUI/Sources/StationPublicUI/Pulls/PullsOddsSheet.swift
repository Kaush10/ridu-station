import StationCore
import StationDesignKit
import SwiftUI

struct PullsOddsSheet: View {
    let board: PullsBoard
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        StationNavigationDrawer(heroHeight: 548) {
            ScrollView {
                if let odds = board.odds {
                    VStack(alignment: .leading, spacing: 16) {
                        summary(odds)
                        Text("THROUGH EACH GOAL").publicText(PullsStyle.kicker)
                        ForEach(odds.goals) { goal in
                            row(goal)
                        }
                        Text("Includes all goals above.").publicText(PullsStyle.detail)
                        NavigationLink {
                            explanation(odds)
                        } label: {
                            HStack {
                                Text("How odds work").publicText(PullsStyle.rowTitle)
                                Spacer()
                                Image(systemName: "chevron.right").foregroundStyle(PublicColor.detail)
                            }
                            .frame(minHeight: 44).contentShape(.rect)
                        }
                        .buttonStyle(EventsPressStyle(feel: PublicHaptics.glassKey))
                        PullsRefundsFace(refunds: odds.refunds, included: odds.includesCashback)
                            .publicSurface(.well())
                    }
                    .padding(22)
                }
            }
            .scrollIndicators(.hidden)
            .pullsPage("Odds by goal")
        }
    }

    private func row(_ goal: PullsBoard.Goal) -> some View {
        HStack(spacing: 12) {
            if let target = board.targets.first(where: { $0.target == goal.target }) {
                AgentsPortrait(name: target.name, art: target.art, attribute: target.attribute, radius: 22, monogram: 15)
                    .frame(width: 44, height: 44)
            } else {
                Image(systemName: "scope").foregroundStyle(PublicColor.detail)
                    .frame(width: 44, height: 44).publicSurface(.well())
            }
            VStack(alignment: .leading, spacing: 4) {
                let layout = typeSize.publicStacks
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                    : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
                layout {
                    Text("\(goal.name) \(goal.copy)").publicText(PullsStyle.rowTitle)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(PullsProbabilityScale.percent(goal.nowProbability))
                        .publicText(PullsStyle.scopeFigure).fixedSize()
                }
                let marks = goal.milestones
                Text("50% by \(marks.p50) · 75% by \(marks.p75) · 95% by \(marks.p95)")
                    .publicText(PullsStyle.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func summary(_ odds: PullsBoard.Odds) -> some View {
        HStack {
            VStack(alignment: .leading) {
                Text("\(odds.now.budget) PULLS").publicText(PullsStyle.kicker)
                Text(PullsProbabilityScale.percent(odds.now.probability)).publicText(PullsStyle.incomeFigure)
            }
            Spacer()
            VStack(alignment: .trailing) {
                Text(odds.includesCashback ? "Cashback on" : "Cashback off").publicText(PullsStyle.cardTitle)
                let curve = odds.includesCashback ? odds.raw : odds.cashback
                let chance = curve[min(odds.now.budget, curve.count - 1)]
                Text(PullsProbabilityScale.percent(chance) + (odds.includesCashback ? " without" : " with"))
                    .publicText(PullsStyle.detail)
            }
        }
        .padding(16).publicSurface(.well())
    }

    private func explanation(_ odds: PullsBoard.Odds) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                summary(odds)
                Text("Read the curve").publicText(PullsStyle.rowTitle)
                Text("Chance of finishing all remaining goals within each pull count.")
                    .publicText(PullsStyle.body)
                if let goal = odds.goals.last {
                    Text("Your chance reaches 50% at pull \(goal.milestones.p50). Milestones aren’t guarantees.")
                        .publicText(PullsStyle.body)
                }
                Text("Starting pity").publicText(PullsStyle.rowTitle)
                ForEach(board.dials, id: \.channel) { dial in
                    Text("\(dial.title) · \(dial.pity) of \(dial.hardPity) · \(dial.keyTitle)").publicText(PullsStyle.body)
                }
                Text("Soft pity and cashback are estimates from the model alone.")
                    .publicText(PullsStyle.detail)
                PullsOutcomes(odds: odds)
            }
            .padding(22)
        }
        .scrollIndicators(.hidden)
        .pullsPage("How odds work")
    }
}
