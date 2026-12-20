import StationCore
import StationDesignKit
import SwiftUI

struct PullsOutcomes: View {
    let odds: PullsBoard.Odds
    @State private var expanded = false

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 14) {
                PullsHairline()
                HStack(alignment: .top) {
                    marker(odds.now)
                    if let horizon = odds.horizon {
                        Spacer(minLength: 0)
                        marker(horizon)
                    }
                }
                if odds.includesCashback {
                    Text("Green pulls show median cashback.").publicText(PullsStyle.muted)
                }
                outcome
            }
            .padding(.bottom, 12)
        } label: {
            Text("Budget breakdown").publicText(PullsStyle.cardTitle).frame(minHeight: PublicMetric.tap)
        }
        .tint(PublicColor.detail)
        .padding(.horizontal, 16)
        .padding(.vertical, 4)
        .publicSurface(.slab())
        .sensoryFeedback(PublicHaptics.detent, trigger: expanded)
    }

    private func marker(_ marker: PullsBoard.Odds.Marker) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(marker.title).publicText(PullsStyle.kicker)
            HStack(spacing: 4) {
                Text("\(marker.budget)").publicText(PullsStyle.body)
                if marker.bonus > 0 {
                    Text("+\(marker.bonus)").publicText(PullsStyle.body.colored(PullsStyle.cashback))
                }
                Text("· \(PullsFormat.odds(marker.probability))").publicText(PullsStyle.detail)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var outcome: some View {
        VStack(alignment: .leading, spacing: 10) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 14) { outcomeStats }
                VStack(alignment: .leading, spacing: 8) { outcomeStats }
            }
            Text("Middle 50% to finish · \(odds.initialTapeRange.lowerBound)–\(odds.initialTapeRange.upperBound) initial tapes")
                .publicText(PullsStyle.muted)
            DisclosureGroup("Where you stop") {
                VStack(spacing: 7) {
                    ForEach(Array(odds.outcome.milestoneStopProbabilities.enumerated().reversed()), id: \.offset) { count, chance in
                        VStack(spacing: 4) {
                            HStack {
                                Text("\(count) of \(odds.goals.count) goals").publicText(PullsStyle.detail)
                                Spacer()
                                Text(PullsProbabilityScale.percent(chance)).publicText(PullsStyle.detail)
                            }
                            PullsMeter(fraction: chance, tone: count == odds.goals.count ? .green : .text)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(.top, 8)
            }
            .publicText(PullsStyle.detail)
            .tint(PublicColor.text)
        }
    }

    @ViewBuilder private var outcomeStats: some View {
        stat("Expected spent", value: PullsFormat.decimal(odds.outcome.expectedPullsSpent))
        stat("Left on success", value: odds.outcome.expectedRemainingOnSuccess.map(PullsFormat.decimal) ?? "—")
    }

    private func stat(_ name: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).publicText(PullsStyle.statFigure)
            Text(name).publicText(PullsStyle.muted).fixedSize()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}