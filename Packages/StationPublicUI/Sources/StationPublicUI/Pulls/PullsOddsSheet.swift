import StationCore
import StationDesignKit
import SwiftUI

struct PullsOddsSheet: View {
    let board: PullsBoard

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
                        Text("Each chance includes every goal above it.").publicText(PullsStyle.detail)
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
            if let target = board.targets.first(where: { $0.name == goal.name }) {
                AgentsPortrait(name: target.name, art: target.art, attribute: target.attribute, radius: 22, monogram: 15)
                    .frame(width: 44, height: 44)
            } else {
                Image(systemName: "scope").foregroundStyle(PublicColor.detail)
                    .frame(width: 44, height: 44).publicSurface(.well())
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(goal.name).publicText(PullsStyle.rowTitle)
                Text(goal.detail).publicText(PullsStyle.muted)
            }
            Spacer(minLength: 0)
            Text(PullsProbabilityScale.percent(goal.nowProbability))
                .publicText(PullsStyle.rowTitle, color: PublicColor.lcdInk)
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
                Text("Each point gives the chance of finishing all remaining goals by that many pulls.")
                    .publicText(PullsStyle.body)
                if let goal = odds.goals.last {
                    Text("\(goal.milestones.p50) is the first budget to reach 50%. A milestone doesn’t guarantee a win.")
                        .publicText(PullsStyle.body)
                }
                Text("Starting pity").publicText(PullsStyle.rowTitle)
                ForEach(board.dials, id: \.channel) { dial in
                    Text("\(dial.title) · \(dial.pity) of \(dial.hardPity) · \(dial.keyTitle)").publicText(PullsStyle.body)
                }
                Text("Soft pity and cashback are estimates. These odds come from the model, independent of other players.")
                    .publicText(PullsStyle.detail)
                PullsOutcomes(odds: odds)
            }
            .padding(22)
        }
        .scrollIndicators(.hidden)
        .pullsPage("How odds work")
    }
}
