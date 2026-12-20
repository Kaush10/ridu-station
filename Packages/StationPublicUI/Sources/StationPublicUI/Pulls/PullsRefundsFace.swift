import StationCore
import StationDesignKit
import SwiftUI

/// The solver counts both the starting Signal balance and cashback earned while pulling.
struct PullsRefundsFace: View {
    let refunds: PullsBoard.Odds.Refunds
    let included: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(included ? "SIGNAL CASHBACK" : "IF CASHBACK WERE ON")
                .publicText(PullsStyle.kicker)
                .accessibilityAddTraits(.isHeader)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .bottom, spacing: 12) {
                    median
                    Spacer(minLength: 0)
                    spread
                }
                VStack(alignment: .leading, spacing: 6) {
                    median
                    spread
                }
            }
            histogram
            Text("Includes saved Signal. \(ResidualSignalPayout.perTape) Signal funds 1 tape.")
                .publicText(PullsStyle.muted)
        }
        .padding(16)
    }

    private var median: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Median extra pulls").publicText(PullsStyle.detail)
            Text("+\(PullsFormat.number(refunds.median))").publicText(PullsStyle.refundFigure)
        }
        .fixedSize()
        .accessibilityElement(children: .combine)
    }

    private var spread: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("\(PullsFormat.number(refunds.signal)) Signal").publicText(PullsStyle.cardTitle)
            Text("Middle 80% · +\(refunds.low) to +\(refunds.high)").publicText(PullsStyle.detail)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }

    private var histogram: some View {
        let peak = refunds.bars.map(\.probability).max() ?? 0
        return VStack(spacing: 5) {
            HStack(alignment: .bottom, spacing: 5) {
                ForEach(refunds.bars, id: \.pulls) { bar in
                    column(bar, peak: peak)
                        .frame(height: 38, alignment: .bottom)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(bar.pulls) extra pulls")
                        .accessibilityValue(PullsProbabilityScale.percent(bar.probability))
                }
            }
            .overlay(alignment: .bottom) { PublicColor.white.opacity(0.22).frame(height: 1) }
            HStack(spacing: 4) {
                ForEach(refunds.bars.indices.filter { $0.isMultiple(of: 4) }, id: \.self) { index in
                    if index != 0 { Spacer(minLength: 0) }
                    let value = refunds.bars[index].pulls
                    Text("+\(value)")
                        .publicText(PullsStyle.caption, color: value == refunds.median ? PullsStyle.cashback : PublicColor.detail)
                }
            }
            .accessibilityHidden(true)
        }
    }

    private func column(_ bar: PullsBoard.Odds.Refunds.Bar, peak: Double) -> some View {
        let ratio = peak > 0 ? bar.probability / peak : 0
        let shape = UnevenRoundedRectangle(topLeadingRadius: 2, topTrailingRadius: 2)
        return Group {
            if bar.pulls == refunds.median {
                shape.fill(LinearGradient(stops: [.init(color: PullsStyle.cashbackHigh, location: 0),
                                                  .init(color: PullsStyle.cashback, location: 0.55),
                                                  .init(color: PullsStyle.cashbackLow, location: 1)],
                                          startPoint: .top, endPoint: .bottom))
                    .publicGlow(PullsStyle.cashback.opacity(0.4), radius: 5)
            } else {
                shape.fill(ratio < 0.2 ? PullsStyle.barLow : ratio < 0.65 ? PullsStyle.barMid : PullsStyle.barHigh)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: ratio > 0 ? max(2, 38 * ratio) : 0)
    }
}
