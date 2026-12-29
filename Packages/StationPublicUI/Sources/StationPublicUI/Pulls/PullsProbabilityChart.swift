import StationCore
import StationDesignKit
import SwiftUI

struct PullsProbabilityChart: View {
    let board: PullsBoard
    var draftOdds: PullsBoard.Odds?
    var forecast = false
    var breakdown: () -> Void = {}

    var body: some View {
        if let odds = draftOdds ?? board.odds, let finalGoal = odds.goals.last {
            ProbabilityInstrument(odds: odds, milestones: finalGoal.milestones,
                                  draft: draftOdds != nil, forecast: forecast, breakdown: breakdown)
                .id(board.simulation)
        }
    }
}

private struct ProbabilityInstrument: View {
    let odds: PullsBoard.Odds
    let milestones: PullMilestones
    let draft: Bool
    let forecast: Bool
    let breakdown: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var inspection: Int?
    @GestureState private var dragging: Int?

    private var budget: Int { odds.now.budget }
    private var projection: PullsBoard.Odds.Marker? { forecast ? odds.horizon : nil }
    private var selected: Int { dragging ?? inspection ?? projection?.budget ?? budget }
    private var inspecting: Bool { dragging != nil || inspection != nil }
    private var percent: String { PullsProbabilityScale.percent(odds.probability(at: selected)) }
    private var scale: PullsProbabilityScale { PullsProbabilityScale(odds: odds) }
    private var caption: String { inspecting ? "PREVIEW" : projection?.title ?? (draft ? "DRAFT" : "AT BUDGET") }

    var body: some View {
        VStack(spacing: 0) {
            Button(action: breakdown) {
                HStack(alignment: .top, spacing: 5) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("ALL GOALS").publicText(PullsStyle.kicker, color: PublicColor.detail)
                        ViewThatFits(in: .horizontal) {
                            HStack(alignment: .bottom, spacing: 3) {
                                StationDotMatrix(text: String(percent.dropLast()), metrics: PullsStyle.scopeNumeral,
                                                 height: 40, diamondZero: true)
                                Text("%").publicText(PublicTextStyle(24, .light, color: PublicColor.lcdInk, maxScale: 1.1))
                            }
                            Text(percent).publicText(PullsStyle.incomeFigure, color: PublicColor.lcdInk)
                        }
                        .contentTransition(.identity)
                    }
                    Spacer(minLength: 0)
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(caption).publicText(PullsStyle.kicker, color: inspecting ? PublicColor.lcdInk : PullsStyle.dialAmber)
                        Text("\(PullsFormat.number(selected)) pulls")
                            .publicText(PublicTextStyle(19, .semibold, tabular: true, maxScale: 1.15))
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.horizontal, 14)
                .padding(.top, 10)
                .contentShape(.rect)
            }
            .buttonStyle(EventsPressStyle(feel: PublicHaptics.glassKey))
            .accessibilityLabel("Odds by goal")
            .accessibilityValue("\(percent) with \(selected) pulls")
            plot
            PullsHairline().padding(.horizontal, 14)
            HStack(spacing: 0) {
                milestone(50, pulls: milestones.p50)
                milestone(80, pulls: milestones.p80)
                milestone(95, pulls: milestones.p95)
            }
            .padding(.horizontal, 6)
        }
        .padding(.bottom, 1)
    }

    private var plot: some View {
        GeometryReader { proxy in
            let size = CGSize(width: proxy.size.width, height: max(0, proxy.size.height - 30))
            let rect = PullsProbabilityScale.plot(in: size)
            ProbabilityTrace(scale: scale, curve: odds.selectedCurve, milestones: [milestones.p50, milestones.p80, milestones.p95])
                .equatable()
                .frame(height: size.height)
                .frame(height: proxy.size.height, alignment: .top)
                .overlay {
                    ProbabilityCursor(scale: scale, rect: rect, budget: budget, curve: odds.selectedCurve,
                                      position: Double(min(scale.end, selected)))
                        .animation(PublicMotion.unlessReduced(TodayMotion.pace(PublicMotion.tabSnap),
                                                              reduceMotion || dragging != nil), value: selected)
                }
                .contentShape(.rect)
                .onTapGesture { point in
                    let count = scale.pulls(at: point.x, in: rect)
                    let marker = scale.point(budget, probability: 0, in: rect)
                    inspection = abs(point.x - marker.x) <= 12 ? nil : count
                }
                .simultaneousGesture(DragGesture(minimumDistance: 6)
                    .updating($dragging) { drag, value, _ in
                        guard value != nil || DeckSwipe.horizontal(drag.translation) else { return }
                        value = scale.pulls(at: drag.location.x, in: rect)
                    }
                    .onChanged { drag in
                        if DeckSwipe.horizontal(drag.translation) { inspection = nil }
                    })
        }
        .padding(.horizontal, 6)
        .frame(minHeight: 106)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(odds.includesCashback ? "Chance with cashback" : "Chance without cashback")
        .accessibilityValue("\(percent) with \(selected) pulls, budget \(budget)")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: if selected < scale.end { inspection = selected + 1 }
            case .decrement: inspection = max(0, min(selected - 1, scale.end))
            @unknown default: break
            }
        }
        .accessibilityAction(named: "Return to budget") { inspection = nil }
        .sensoryFeedback(PublicHaptics.selection, trigger: selected) { old, new in
            inspecting && [milestones.p50, milestones.p80, milestones.p95].contains {
                (old < $0 && new >= $0) || (old > $0 && new <= $0)
            }
        }
    }

    private func milestone(_ chance: Int, pulls: Int) -> some View {
        Button { inspection = inspection == pulls ? nil : pulls } label: {
            HStack(spacing: 6) {
                Text("\(chance)%").publicText(PullsStyle.detail)
                Text(PullsFormat.number(pulls))
                    .publicText(PullsStyle.rowTitle, color: inspection == pulls ? PublicColor.lcdInk : PublicColor.text)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.64)
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(EventsPressStyle(feel: nil))
        .accessibilityLabel("\(chance)% chance by \(pulls) pulls")
        .accessibilityAddTraits(inspection == pulls ? .isSelected : [])
    }
}

private struct ProbabilityCursor: View, Animatable {
    let scale: PullsProbabilityScale
    let rect: CGRect
    let budget: Int
    let curve: [Double]
    var position: Double

    nonisolated var animatableData: Double {
        get { position }
        set { position = newValue }
    }

    var body: some View {
        let index = min(scale.end, max(0, Int(position.rounded())))
        Canvas { context, size in
            func point(_ n: Int) -> CGPoint {
                scale.point(n, probability: curve[min(n, curve.count - 1)], in: rect)
            }
            func line(_ start: CGPoint, _ end: CGPoint, color: Color, width: CGFloat = 1, dash: [CGFloat] = []) {
                var path = Path()
                path.move(to: start)
                path.addLine(to: end)
                context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, dash: dash))
            }
            func pin(_ p: CGPoint, _ ink: Color, _ radius: CGFloat) {
                line(CGPoint(x: p.x, y: rect.minY), CGPoint(x: p.x, y: rect.maxY), color: ink.opacity(0.85))
                let dot = Path(ellipseIn: CGRect(x: p.x - radius, y: p.y - radius, width: radius * 2, height: radius * 2))
                context.stroke(dot, with: .color(PublicColor.black), lineWidth: 2.5)
                context.fill(dot, with: .color(ink))
            }
            let actual = point(budget), current = point(index)
            let amber = PullsStyle.dialAmber, green = PublicColor.lcdInk
            let preview = index != min(budget, scale.end)
            let rail = size.height - 17
            line(CGPoint(x: rect.minX, y: rail), CGPoint(x: rect.maxX, y: rail), color: PublicColor.black, width: 4)
            line(CGPoint(x: rect.minX, y: rail - 2), CGPoint(x: rect.maxX, y: rail - 2), color: PublicColor.white.opacity(0.14))
            pin(actual, amber, preview ? 2.5 : 3.5)
            if preview {
                line(CGPoint(x: actual.x, y: rail - 8), CGPoint(x: actual.x, y: rail + 8), color: amber)
                line(CGPoint(x: rect.minX, y: current.y), current, color: PublicColor.detail, dash: [2, 3])
                pin(current, green, 3.5)
            }
            let thumb = CGRect(x: current.x - 14, y: rail - 8, width: 28, height: 16)
            context.fill(Path(roundedRect: thumb, cornerRadius: 5), with: .color(preview ? green : amber))
            for x in [current.x - 4, current.x, current.x + 4] {
                line(CGPoint(x: x, y: rail - 3), CGPoint(x: x, y: rail + 3), color: PublicColor.black.opacity(0.5))
            }
        }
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
        CGRect(x: 36, y: 8, width: max(1, size.width - 51), height: max(1, size.height - 32))
    }

    func pulls(at x: CGFloat, in rect: CGRect) -> Int {
        let fraction = min(1, max(0, (x - rect.minX) / rect.width))
        return Int((fraction * CGFloat(end)).rounded())
    }

    nonisolated func point(_ pulls: Int, probability: Double, in rect: CGRect) -> CGPoint {
        CGPoint(x: rect.minX + rect.width * CGFloat(min(pulls, end)) / CGFloat(end),
                y: rect.maxY - rect.height * probability)
    }
}

private struct ProbabilityTrace: View, Equatable {
    let scale: PullsProbabilityScale
    let curve: [Double]
    let milestones: [Int]
    @Environment(\.stationTypography) private var typography

    static func == (lhs: Self, rhs: Self) -> Bool {
        guard lhs.scale == rhs.scale, lhs.milestones == rhs.milestones, lhs.curve.count == rhs.curve.count else {
            return false
        }
        // CDF curves hold finite [0, 1] probabilities, so shared CoW buffer identity avoids scanning 1,800 Doubles at 120Hz.
        let sameCurve = !lhs.curve.isEmpty && lhs.curve.withUnsafeBufferPointer { l in
            rhs.curve.withUnsafeBufferPointer { r in l.baseAddress == r.baseAddress }
        }
        return sameCurve || lhs.curve == rhs.curve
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
            let ink = PublicColor.lcdInk
            context.fill(area, with: .linearGradient(Gradient(colors: [ink.opacity(0.085), ink.opacity(0.01)]),
                                                     startPoint: rect.origin, endPoint: CGPoint(x: rect.minX, y: rect.maxY)))
            context.stroke(trace, with: .color(ink.opacity(0.055)), style: StrokeStyle(lineWidth: 6, lineJoin: .round))
            context.stroke(trace, with: .color(ink), style: StrokeStyle(lineWidth: 2, lineJoin: .round))
            for count in milestones where curve.indices.contains(count) {
                let p = scale.point(count, probability: curve[count], in: rect)
                let dot = Path(ellipseIn: CGRect(x: p.x - 3, y: p.y - 3, width: 6, height: 6))
                context.fill(dot, with: .color(PublicColor.black))
                context.stroke(dot, with: .color(ink), lineWidth: 1.5)
            }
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
