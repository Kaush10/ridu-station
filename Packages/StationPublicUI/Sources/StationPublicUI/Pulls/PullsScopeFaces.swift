import StationCore
import StationDesignKit
import SwiftUI

/// The Table face: each goal's odds now and the pulls that reach 50, 75 and 95%, the run's expected spend, and where a
/// run of the wallet stops. Every line sits in a fixed line box (`pullsLineBox`), so the rows keep the board's pitch.
struct PullsTableFace: View {
    let odds: PullsBoard.Odds

    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1
    private var nowWidth: CGFloat { 60 * min(max(1, scale), PullsStyle.scopeFigure.maxScale) }
    private static let column: CGFloat = 38

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    PullsTabular("TARGET", size: 10, tracking: 0.08).frame(maxWidth: .infinity, alignment: .leading)
                    PullsTabular("NOW", size: 10, tracking: 0.08, color: PullsStyle.scopeMarker)
                        .frame(width: nowWidth, alignment: .trailing)
                    ForEach(["50%", "75%", "95%"], id: \.self) { level in
                        PullsTabular(level, size: 10, tracking: 0.08,
                                  color: level == "75%" ? PullsStyle.scopeGreen : PullsStyle.scopeLabel)
                            .frame(width: Self.column, alignment: .trailing)
                    }
                }
                .pullsLineBox(12)
                .accessibilityHidden(true)
                ForEach(Array(odds.goals.enumerated()), id: \.element.id) { index, goal in
                    row(goal, index: index)
                }
            }
            PullsScopeRule()
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 12) { stats(flexible: true) }
                VStack(alignment: .leading, spacing: 10) { stats(flexible: false) }
            }
            PullsScopeRule()
            VStack(alignment: .leading, spacing: 6) {
                PullsTabular("WHERE YOU STOP", size: 10, tracking: 0.08).pullsLineBox(12).accessibilityAddTraits(.isHeader)
                ForEach(odds.stops, id: \.self) { stop in
                    HStack(spacing: 10) {
                        Text(stop.title)
                            .publicText(PullsStyle.scopeRow.colored(stop.isComplete ? PullsStyle.scopeBody : PullsStyle.scopeLegend))
                            .fixedSize(horizontal: false, vertical: true)
                            .pullsLineBox(18, maxScale: PullsStyle.scopeRow.maxScale)
                            .frame(width: 112, alignment: .leading)
                        PullsScopeBar(fraction: stop.probability,
                                      fill: stop.isComplete ? .tone(odds.now.verdict.tone)
                                          : .flat(stop.isEmpty ? PullsStyle.barMid : PullsStyle.scopeLabel))
                        PullsTabular(PullsFormat.odds(stop.probability), size: 12, weight: stop.isComplete ? .semibold : .regular,
                                  color: stop.isComplete ? PullsStyle.scopeInk : PullsStyle.scopeLegend)
                            .pullsLineBox(18)
                            .frame(width: 46, alignment: .trailing)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(stop.title)
                    .accessibilityValue(PullsFormat.odds(stop.probability))
                }
            }
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 16)
    }

    private func row(_ goal: PullsBoard.Goal, index: Int) -> some View {
        let milestones = [goal.milestones.p50, goal.milestones.p75, goal.milestones.p95]
        let maxScale = PullsStyle.scopeName.maxScale
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .trailing, spacing: 2))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 6))
        return layout {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text((index > 0 ? "+ " : "") + goal.rowName).publicText(PullsStyle.scopeName).publicLineLimit()
                    .pullsLineBox(20, maxScale: maxScale)
                if let copy = goal.copy { PullsTabular(copy, size: 11, weight: .medium).pullsLineBox(20) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                // A certainty has no fractional part. Keep it in the same column at the same type size.
                let oddsLabel = PullsFormat.odds(goal.nowProbability)
                Text(oddsLabel == "100.0%" ? "100%" : oddsLabel)
                    .publicText(PullsStyle.scopeFigure.colored(PullsStyle.color(goal.nowTone)))
                    .lineLimit(1)
                    .pullsLineBox(20, maxScale: maxScale)
                    .frame(width: nowWidth, alignment: .trailing)
                ForEach(Array(milestones.enumerated()), id: \.offset) { _, pulls in
                    let reached = pulls <= odds.now.budget
                    PullsTabular(PullsFormat.number(pulls), size: 13, weight: reached ? .regular : .semibold,
                              color: reached ? PullsStyle.scopeLabel : PullsStyle.scopeInk)
                        .pullsLineBox(20)
                        .frame(width: Self.column, alignment: .trailing)
                }
            }
        }
        // The mixed baselines occupy 22 pt across Paper’s 20 pt line boxes, then an 8 pt gap.
        .pullsLineBox(22, maxScale: maxScale)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(goal.name + (goal.copy.map { " " + $0 } ?? ""))
        .accessibilityValue("\(PullsFormat.odds(goal.nowProbability)) now, 50% by \(milestones[0]), 75% by "
                            + "\(milestones[1]), 95% by \(milestones[2]) pulls")
    }

    /// Expected spend, what is left on success and the middle half, at one size and on one baseline. When the three
    /// will not fit side by side they stack.
    @ViewBuilder private func stats(flexible: Bool) -> some View {
        stat(PullsFormat.decimal(odds.outcome.expectedPullsSpent), "Expected spent", flexible: flexible)
        stat(odds.outcome.expectedRemainingOnSuccess.map(PullsFormat.decimal) ?? "—", "Left on success", flexible: flexible)
        stat("\(odds.initialTapeRange.lowerBound)–\(odds.initialTapeRange.upperBound)", "Middle 50%", flexible: flexible)
    }

    private func stat(_ value: String, _ title: String, flexible: Bool) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            // The board seats the 20 pt figure 2/3 pt lower in its 24 pt line than SwiftUI centres it (measured at @3x).
            Text(value).publicText(PullsStyle.scopeStat).fixedSize()
                .offset(y: 2.0 / 3)
                .pullsLineBox(24, maxScale: PullsStyle.scopeStat.maxScale)
            Text(title).publicText(PullsStyle.scopeCaption).fixedSize()
                .pullsLineBox(15, maxScale: PullsStyle.scopeCaption.maxScale)
        }
        .frame(maxWidth: flexible ? .infinity : nil, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// The Refunds face: the median Signal cashback a run of the wallet pays back, its spread, and the payout rates.
struct PullsRefundsFace: View {
    let refunds: PullsBoard.Odds.Refunds

    var body: some View {
        let peak = refunds.bars.map(\.probability).max() ?? 0
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .bottom, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    PullsTabular("MEDIAN REFUND AT \(PullsFormat.number(refunds.budget))", size: 10, tracking: 0.08)
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        // Paper sets the figure in a 34 pt line box; SF Pro's natural leading is about 6.5 pt taller.
                        Text("+\(PullsFormat.number(refunds.median))").publicText(PullsStyle.refundFigure)
                            .padding(.vertical, -3.25)
                        Text("pulls").publicText(PullsStyle.refundUnit)
                    }
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 3) {
                    Text("+\(PullsFormat.number(refunds.signal)) Signal").publicText(PullsStyle.refundSignal)
                    PullsTabular("P10–P90 · +\(refunds.low) to +\(refunds.high)", size: 10)
                }
                .padding(.bottom, 3)
                .accessibilityElement(children: .combine)
            }
            VStack(spacing: 6) {
                HStack(alignment: .bottom, spacing: 5) {
                    ForEach(refunds.bars, id: \.pulls) { column($0, peak: peak) }
                }
                .frame(height: 38, alignment: .bottom)
                .overlay(alignment: .bottom) { PublicColor.white.opacity(0.22).frame(height: 1) }
                HStack(spacing: 5) {
                    ForEach(refunds.bars, id: \.pulls) { bar in
                        let median = bar.pulls == refunds.median
                        PullsTabular("+\(bar.pulls)", size: 9.5, weight: median ? .bold : .regular,
                                  color: median ? PullsStyle.cashback : PublicColor.faint)
                            .frame(maxWidth: .infinity)
                    }
                }
            }
            .accessibilityHidden(true)
            PullsScopeRule()
            PullsTabular("\(ResidualSignalPayout.sRankNonM6) per S-rank · \(ResidualSignalPayout.aRankNonM6)–"
                      + "\(ResidualSignalPayout.aRankM6) per A-rank · \(ResidualSignalPayout.perTape) = 1 tape",
                      size: 10, tracking: 0.02)
                .padding(.top, -2)
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 16)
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

/// A hairline across an oscilloscope face.
struct PullsScopeRule: View {
    var body: some View {
        PublicColor.white.opacity(0.06).frame(height: 1)
    }
}

/// A recessed bar in the scope's ink: lit in its verdict's colour for the outcome that matters, flat grey otherwise.
struct PullsScopeBar: View {
    enum Fill: Hashable {
        case tone(PullOddsTone)
        case flat(Color)
    }

    let fraction: Double
    let fill: Fill
    var height: CGFloat = 6
    var ticks = false

    var body: some View {
        let fraction = fraction.isFinite ? min(max(fraction, 0), 1) : 0, fill = fill, ticks = ticks
        Canvas { context, size in
            let inset: CGFloat = ticks ? 1 : 0
            let track = CGRect(x: 0, y: (size.height - height) / 2, width: size.width, height: height)
            PublicDraw.surface(&context, in: track, shape: .rounded(height / 2), paints: [.solid(PullsStyle.scopeTrack)],
                               shadows: [.inset(0, 1, 2, 0, 0x000000E6)] + (ticks ? [.inset(0, 0, 0, 1, 0x00000099)] : [])
                                   + [.outer(0, 1, 0, 0, 0xFFFFFF12)])
            let width = ((track.width - inset * 2) * fraction).rounded()
            if width > 0 {
                let bar = CGRect(x: inset, y: track.minY + inset, width: max(width, height - inset * 2),
                                 height: height - inset * 2)
                let path = Path(roundedRect: bar, cornerRadius: bar.height / 2)
                switch fill {
                case .tone(let tone):
                    let base = PullsStyle.color(tone), edge = PullsStyle.edge(tone)
                    var lit = context
                    lit.addFilter(.shadow(color: base.opacity(0.55), radius: 4))
                    lit.fill(path, with: .linearGradient(
                        Gradient(stops: [.init(color: edge, location: 0), .init(color: base, location: 0.45),
                                         .init(color: base, location: 0.6), .init(color: edge, location: 1)]),
                        startPoint: CGPoint(x: 0, y: bar.minY), endPoint: CGPoint(x: 0, y: bar.maxY)))
                    if ticks {
                        context.fill(Path(CGRect(x: bar.minX + 1, y: bar.minY, width: max(0, bar.width - 2), height: 1)),
                                     with: .color(PublicColor.white.opacity(0.35)))
                    }
                case .flat(let color):
                    context.fill(path, with: .color(color))
                }
            }
            guard ticks else { return }
            for (level, opacity) in [(0.5, 0.35), (0.75, 0.6), (0.95, 0.35)] {
                let mark = CGRect(x: (size.width * level).rounded(), y: track.minY - 2, width: 1, height: height + 4)
                context.fill(Path(mark), with: .color(PullsStyle.scopeInk.opacity(opacity)))
            }
        }
        .frame(height: ticks ? height + 4 : height)
        .accessibilityHidden(true)
    }
}
