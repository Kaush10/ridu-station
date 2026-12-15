import StationCore
import StationDesignKit
import SwiftUI

struct PullsProbabilityChart: View {
    let board: PullsBoard

    var body: some View {
        if let odds = board.odds, let finalGoal = odds.goals.last {
            ProbabilityInstrument(odds: odds, milestones: finalGoal.milestones)
                .id(board.simulation)
        }
    }
}

private struct ProbabilityInstrument: View {
    let odds: PullsBoard.Odds
    let milestones: PullMilestones
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var inspection: Int?
    @GestureState private var horizontal: Bool?

    private var budget: Int { odds.now.budget }
    private var selected: Int { inspection ?? budget }
    private var percent: String { PullsProbabilityScale.percent(odds.probability(at: selected)) }
    private var scale: PullsProbabilityScale { PullsProbabilityScale(odds: odds) }
    private var comparison: Bool { odds.includesCashback && odds.raw != odds.cashback }

    var body: some View {
        VStack(spacing: 8) {
            VStack(spacing: 8) {
                VStack(spacing: 12) {
                    readout
                    plot
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(odds.includesCashback ? "Chance to reach all goals with cashback"
                                    : "Chance to reach all goals without cashback")
                .accessibilityValue("\(percent) with \(selected) initial pulls, budget \(budget)")
                .accessibilityHint("Adjust to explore other budgets without changing your wallet.")
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .increment: if selected < scale.end { inspect(selected + 1) }
                    case .decrement: inspect(max(0, min(selected - 1, scale.end)))
                    @unknown default: break
                    }
                }
                .accessibilityAction(named: "Return to budget") { inspect(budget) }
                key
            }
            .padding(.horizontal, 14)
            .padding(.top, 14)
            .publicSurface(.instrumentWell())
            HStack(spacing: 0) {
                milestone(50, pulls: milestones.p50)
                divider
                milestone(80, pulls: milestones.p80)
                divider
                milestone(95, pulls: milestones.p95)
            }
        }
        .padding(9)
        .publicSurface(.slab())
    }

    private var readout: some View {
        VStack(spacing: 2) {
            HStack {
                Text("ALL GOALS")
                Spacer()
                Text(inspection == nil ? "BUDGET" : "PREVIEW")
            }
            .publicText(PullsStyle.kicker.colored(PublicColor.detail))
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(percent).publicText(PublicTextStyle(37, .bold, tracking: -0.025, tabular: true,
                                                         color: PublicColor.lcdInk, maxScale: 1.2))
                Spacer(minLength: 0)
                if selected > 999_999 {
                    Text(PullsFormat.number(selected))
                        .publicText(PullsStyle.detail.colored(PullsStyle.dialAmber))
                        .multilineTextAlignment(.trailing)
                        .lineLimit(2)
                } else {
                    Text(PullsFormat.number(selected))
                        .publicText(PublicTextStyle(32, .bold, tabular: true, color: PullsStyle.dialAmber, maxScale: 1.2))
                    Text(selected == 1 ? "pull" : "pulls").publicText(PullsStyle.detail)
                }
            }
            .frame(minHeight: 46, alignment: .top)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.65)
    }

    private var plot: some View {
        GeometryReader { proxy in
            let rect = PullsProbabilityScale.plot(in: proxy.size)
            ProbabilityTrace(scale: scale, curve: odds.selectedCurve, baseline: comparison ? odds.raw : nil)
                .equatable()
                .overlay {
                    Canvas { context, _ in
                        let point = scale.point(selected, probability: odds.probability(at: selected), in: rect)
                        let amber = PullsStyle.dialAmber
                        if inspection != nil {
                            let actual = scale.point(budget, probability: odds.now.probability, in: rect)
                            let ring = CGRect(x: actual.x - 3, y: actual.y - 3, width: 6, height: 6)
                            context.stroke(Path(ellipseIn: ring), with: .color(amber), lineWidth: 1.5)
                        }
                        var rule = Path()
                        rule.move(to: CGPoint(x: point.x, y: rect.minY))
                        rule.addLine(to: CGPoint(x: point.x, y: rect.maxY))
                        context.stroke(rule, with: .color(amber.opacity(0.85)), lineWidth: 1)
                        let dot = CGRect(x: point.x - 4, y: point.y - 4, width: 8, height: 8)
                        context.fill(Path(ellipseIn: dot.insetBy(dx: -4, dy: -4)), with: .color(amber.opacity(0.18)))
                        context.stroke(Path(ellipseIn: dot), with: .color(PublicColor.lcdGlass), lineWidth: 3)
                        context.fill(Path(ellipseIn: dot), with: .color(amber))
                    }
                }
                .contentShape(.rect)
                .onTapGesture { inspect(scale.pulls(at: $0.x, in: rect)) }
                .simultaneousGesture(DragGesture(minimumDistance: 12)
                    .updating($horizontal) { drag, axis, _ in
                        if axis == nil { axis = DeckSwipe.horizontal(drag.translation) }
                    }
                    .onChanged { drag in
                        guard horizontal ?? DeckSwipe.horizontal(drag.translation) else { return }
                        inspect(scale.pulls(at: drag.location.x, in: rect))
                    })
        }
        .frame(height: 162)
        .sensoryFeedback(PublicHaptics.selection, trigger: selected) { old, new in
            [budget, milestones.p50, milestones.p80, milestones.p95].contains {
                (old < $0 && new >= $0) || (old > $0 && new <= $0)
            }
        }
    }

    private func inspect(_ pulls: Int) {
        inspection = pulls == budget ? nil : pulls
    }

    private var key: some View {
        HStack(spacing: 6) {
            Capsule().fill(PublicColor.liveGreen).frame(width: 14, height: 2)
            Text(odds.includesCashback ? "Cashback" : "No cashback")
            if comparison {
                HStack(spacing: 2) {
                    ForEach(0..<3) { _ in Rectangle().fill(PublicColor.detail).frame(width: 4, height: 1) }
                }
                Text("Base")
            }
            Spacer(minLength: 2)
            if inspection == nil {
                Text("Drag to inspect").accessibilityHidden(true)
            } else {
                Button {
                    withAnimation(PublicMotion.unlessReduced(PublicMotion.wellReduced, reduceMotion)) { inspect(budget) }
                } label: {
                    Label(budget > 9999 ? "Budget" : "Budget \(budget)", systemImage: "arrow.uturn.backward")
                        .foregroundStyle(PullsStyle.dialAmber)
                        .frame(minHeight: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Return to budget, \(budget) pulls")
            }
        }
        .publicText(PullsStyle.caption.colored(PublicColor.detail))
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .frame(minHeight: 44)
    }

    private var divider: some View {
        Rectangle().fill(PublicColor.white.opacity(0.12)).frame(width: 1, height: 30)
    }

    private func milestone(_ chance: Int, pulls: Int) -> some View {
        Button { inspect(pulls) } label: {
            VStack(spacing: 3) {
                Text("\(chance)%").publicText(PullsStyle.kicker.colored(PublicColor.detail))
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(PullsFormat.number(pulls)).publicText(PublicType.figureCard)
                    Text(pulls == 1 ? "pull" : "pulls").publicText(PullsStyle.muted)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(EventsPressStyle(feel: nil))
        .accessibilityLabel("\(chance)% chance by \(pulls) initial pulls")
        .accessibilityHint("Inspect this milestone")
    }
}

// The CDF ends at hard pity. Group larger wallets at the final tick so the changing part stays legible.
struct PullsProbabilityScale: Equatable {
    let end: Int
    let budgetBeyondCap: Bool

    init(odds: PullsBoard.Odds) {
        end = max(1, odds.raw.count - 1)
        budgetBeyondCap = odds.now.budget > end
    }

    var ticks: [Int] {
        let unit = end >= 2_000 ? 100 : end >= 200 ? 10 : 1
        let step = max(1, Int((Double(end) / 4 / Double(unit)).rounded())) * unit
        return Array(stride(from: 0, to: end - step / 2, by: step)) + [end]
    }

    static func percent(_ probability: Double) -> String {
        if probability > 0 && probability < 0.001 { return "<0.1%" }
        if probability < 1 && probability > 0.999 { return ">99.9%" }
        return PullsFormat.odds(probability)
    }

    static func plot(in size: CGSize) -> CGRect {
        CGRect(x: 36, y: 8, width: max(1, size.width - 48), height: max(1, size.height - 32))
    }

    func pulls(at x: CGFloat, in rect: CGRect) -> Int {
        let fraction = min(1, max(0, (x - rect.minX) / rect.width))
        return Int((fraction * CGFloat(end)).rounded())
    }

    func point(_ pulls: Int, probability: Double, in rect: CGRect) -> CGPoint {
        CGPoint(x: rect.minX + rect.width * CGFloat(min(pulls, end)) / CGFloat(end),
                y: rect.maxY - rect.height * probability)
    }
}

private struct ProbabilityTrace: View, Equatable {
    let scale: PullsProbabilityScale
    let curve: [Double]
    let baseline: [Double]?
    @Environment(\.stationTypography) private var typography

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.scale == rhs.scale && lhs.curve == rhs.curve && lhs.baseline == rhs.baseline
    }

    var body: some View {
        Canvas { context, size in
            let rect = PullsProbabilityScale.plot(in: size)
            axes(&context, in: rect)
            let trace = path(curve, in: rect)
            var area = trace
            area.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            area.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
            area.closeSubpath()
            let ink = PublicColor.liveGreen
            context.fill(area, with: .linearGradient(Gradient(colors: [ink.opacity(0.20), ink.opacity(0.02)]),
                                                     startPoint: rect.origin, endPoint: CGPoint(x: rect.minX, y: rect.maxY)))
            if let baseline {
                context.stroke(path(baseline, in: rect), with: .color(PublicColor.figureDim.opacity(0.65)),
                               style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
            }
            context.stroke(trace, with: .color(ink.opacity(0.10)), style: StrokeStyle(lineWidth: 6, lineJoin: .round))
            context.stroke(trace, with: .color(ink), style: StrokeStyle(lineWidth: 2, lineJoin: .round))
        }
    }

    private func axes(_ context: inout GraphicsContext, in rect: CGRect) {
        let font = typography.font(PullsStyle.rulerLabel)
        func label(_ value: String) -> Text {
            Text(value).font(font).foregroundStyle(PublicColor.detail)
        }
        var grid = Path()
        for level in 0...4 {
            let y = rect.maxY - rect.height * CGFloat(level) / 4
            grid.move(to: CGPoint(x: rect.minX, y: y))
            grid.addLine(to: CGPoint(x: rect.maxX, y: y))
            context.draw(label("\(level * 25)%"), at: CGPoint(x: rect.minX - 8, y: y), anchor: .trailing)
        }
        for count in scale.ticks {
            let origin = scale.point(count, probability: 0, in: rect)
            grid.move(to: origin)
            grid.addLine(to: CGPoint(x: origin.x, y: rect.minY))
            let last = count == scale.end
            let tick = "\(count)" + (last && scale.budgetBeyondCap ? "+" : "")
            context.draw(label(tick), at: CGPoint(x: origin.x, y: origin.y + 8),
                         anchor: last ? UnitPoint(x: 0.7, y: 0) : .top)
        }
        context.stroke(grid, with: .color(PublicColor.detail.opacity(0.22)), lineWidth: 0.5)
    }

    private func path(_ values: [Double], in rect: CGRect) -> Path {
        Path { path in
            for (count, value) in values.enumerated() {
                let point = scale.point(count, probability: value, in: rect)
                if count == 0 {
                    path.move(to: point)
                } else {
                    path.addLine(to: scale.point(count, probability: values[count - 1], in: rect))
                    path.addLine(to: point)
                }
            }
        }
    }
}
