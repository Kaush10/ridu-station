import StationDesignKit
import SwiftUI

struct PullsInstrument: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let overview: PullsBoard.Overview
    let expanded: Bool
    let open: (PullsBoard.Destination) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let now = overview.now {
                PublicFigure(PullsProbabilityScale.percent(now.probability),
                             style: PublicTextStyle(36, .bold, tabular: true, maxScale: 1.2))
                    .publicRoll(number: now.probability * 100)
                Text(now.verdict.headline).publicText(PullsStyle.detail)
            }
            budgetRuler
            Text(overview.pity).publicText(PullsStyle.muted)
            ForEach(overview.rows(expanded: expanded)) { row in
                PullsHairline()
                Button { open(row.destination) } label: {
                    HStack {
                        Text(row.destination.title).publicText(PullsStyle.cardTitle)
                        Spacer()
                        Text(PullsFormat.number(row.count)).publicText(PullsStyle.muted)
                        Image(systemName: "chevron.right").foregroundStyle(PublicColor.faint)
                    }
                    .frame(minHeight: 44)
                    .contentShape(.rect)
                }
                .buttonStyle(EventsPressStyle(feel: PublicHaptics.glassKey))
            }
        }
        .padding(EdgeInsets(top: 18, leading: 18, bottom: 10, trailing: 18))
    }

    private var budgetRuler: some View {
        let now = overview.now
        let future = overview.horizon
        let current = overview.budget
        let maximum = max(1, future?.budget ?? current)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Text("NOW \(current)").publicText(PullsStyle.kicker)
                if let now, now.bonus > 0 {
                    Text("+\(now.bonus)").publicText(PullsStyle.kicker.colored(PullsStyle.cashback))
                }
                Spacer()
                if let future {
                    Text("\(future.title) \(future.budget)").publicText(PullsStyle.kicker)
                    if future.bonus > 0 {
                        Text("+\(future.bonus)").publicText(PullsStyle.kicker.colored(PullsStyle.cashback))
                    }
                }
            }
            let fraction = CGFloat(current) / CGFloat(maximum)
            Capsule().fill(PublicColor.faint)
                .overlay {
                    Capsule().fill(PublicColor.detail)
                        .scaleEffect(x: fraction, anchor: .leading)
                        .animation(PublicMotion.unlessReduced(PublicMotion.chamberFill, reduceMotion), value: fraction)
                }
                .frame(height: 4)
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
    }
}
