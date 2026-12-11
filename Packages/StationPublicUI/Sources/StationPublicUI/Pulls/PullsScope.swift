import StationCore
import StationDesignKit
import SwiftUI

/// The hero oscilloscope: a bezel with the face switch and the cashback key over one recessed well that holds the whole
/// reading, as a curve, a table or the refunds.
struct PullsScope: View {
    enum Face: String, CaseIterable {
        case curve = "Curve", table = "Table", refunds = "Refunds"
    }

    let odds: PullsBoard.Odds
    let avatar: PullsBoard.Avatar
    let editAvatar: () -> Void
    let setCashback: @MainActor @Sendable (Bool) -> Void
    @State private var face = Face.curve

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                StationSegments(title: "Oscilloscope", options: Face.allCases.map { .init(value: $0, title: $0.rawValue) },
                                selection: $face)
                PullsCashbackKey(isOn: odds.includesCashback, set: setCashback)
            }
            Group {
                switch face {
                case .curve: PullsCurveFace(odds: odds, avatar: avatar, editAvatar: editAvatar)
                case .table: PullsTableFace(odds: odds)
                case .refunds: PullsRefundsFace(refunds: odds.refunds)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .clipShape(.rect(cornerRadius: PullsScopeWell.radius))
            .background { PullsScopeWell() }
        }
        .padding(12)
        .publicSurface(.slab())
    }
}

/// The hardware key that counts Signal cashback in, lit while it does.
private struct PullsCashbackKey: View {
    let isOn: Bool
    let set: @MainActor @Sendable (Bool) -> Void
    @State private var flips = 0

    var body: some View {
        Button {
            flips += 1
            set(!isOn)
        } label: {
            HStack(spacing: 6) {
                PullsDot(color: isOn ? PullsStyle.cashback : PublicColor.unlit)
                Text("Cashback").publicText(isOn ? PullsStyle.keyLabel : PullsStyle.keyLabelOff).lineLimit(1)
            }
            .padding(.horizontal, 12)
            .frame(height: 32)
            .publicSurface(.metalKey())
            .contentShape(.capsule)
        }
        .buttonStyle(PullsPressStyle())
        .fixedSize()
        .sensoryFeedback(PublicHaptics.metalKey, trigger: flips)
        .accessibilityLabel("Signal cashback")
        .accessibilityValue(isOn ? "On" : "Off")
        .accessibilityAddTraits(.isToggle)
    }
}

/// The recessed CRT well under every oscilloscope face and inside each pity dial: two machined rings outside, a
/// faint phosphor tint inside.
struct PullsScopeWell: View {
    static let radius: CGFloat = 16

    var circle = false
    var tint = PullsStyle.scopeTint
    var center = UnitPoint(x: 0.4, y: 0.3)
    var glow: UInt32 = 0x39D3530A

    var body: some View {
        let shape: PublicShape = circle ? .rounded(999) : .rounded(Self.radius)
        let clip = circle ? AnyShape(.circle) : AnyShape(.rect(cornerRadius: Self.radius))
        ZStack {
            PublicSurface(shape: shape, paints: [.solid(PullsStyle.scopeGround)],
                          shadows: [.outer(0, 0, 0, 3, 0x1F2124FF), .outer(0, 0, 0, 4, 0x000000CC),
                                    .outer(0, 2, 0, 4, 0xFFFFFF12)])
            EllipticalGradient(stops: [.init(color: tint, location: 0), .init(color: PullsStyle.scopeGround, location: 0.6),
                                       .init(color: PullsStyle.scopeEdge, location: 1)],
                               center: center, endRadiusFraction: 1.1)
                .clipShape(clip)
            PublicSurface(shape: shape, paints: [],
                          shadows: [.inset(0, 3, 10, 0, 0x000000F2), .inset(0, 0, 0, 1, 0xFFFFFF0D),
                                    .inset(0, 0, 40, 0, glow)])
        }
        .accessibilityHidden(true)
    }
}

private struct PullsCurveFace: View {
    let odds: PullsBoard.Odds
    let avatar: PullsBoard.Avatar
    let editAvatar: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 12) {
                    HStack(alignment: .lastTextBaseline, spacing: 3) {
                        StationDotMatrix(text: String(PullsFormat.odds(odds.now.probability).dropLast()),
                                         metrics: PullsStyle.scopeNumeral, ink: PullsStyle.scopeInk, diamondZero: true)
                        Text("%").publicText(PullsStyle.scopeUnit)
                    }
                    PullsStatusLED(tone: odds.now.verdict.tone)
                }
                .frame(height: 56)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(PullsFormat.odds(odds.now.probability) + " now")
                Text(odds.now.verdict.headline).publicText(PullsStyle.scopeVerdict)
                    .fixedSize(horizontal: false, vertical: true)
                    .pullsLineBox(22, maxScale: PullsStyle.scopeVerdict.maxScale)
                    .padding(.trailing, 84)
                cashbackLine.publicText(PullsStyle.scopeNote).fixedSize(horizontal: false, vertical: true)
                    .pullsLineBox(18, maxScale: PullsStyle.scopeNote.maxScale)
            }
            .padding(EdgeInsets(top: 14, leading: 16, bottom: 8, trailing: 16))
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .topTrailing) {
                Button(action: editAvatar) { PullsPlanAvatar(avatar: avatar, size: 78) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Edit plan avatar, \(avatar.title)")
                    .padding(.top, 12)
                    .padding(.trailing, 14)
            }
            PullsScopePlot(odds: odds)
            legend
        }
    }

    private var cashbackLine: Text {
        let refund = Text("+\(PullsFormat.number(odds.now.refund)) pulls").foregroundStyle(PullsStyle.cashback)
            .fontWeight(.semibold)
        let other = Text(PullsFormat.odds(odds.now.alternate)).foregroundStyle(PullsStyle.scopeDim).fontWeight(.semibold)
        return odds.includesCashback ? Text("Signal cashback adds \(refund) · \(other) without it")
            : Text("Cashback off · \(other) with \(refund)")
    }

    private var legend: some View {
        HStack(spacing: 12) {
            PullsLegendKey(title: odds.includesCashback ? "CASHBACK" : "RAW", dashed: false,
                           color: odds.includesCashback ? PullsStyle.cashback : PullsStyle.scopeInk)
            PullsLegendKey(title: odds.includesCashback ? "RAW" : "CASHBACK", dashed: true,
                           color: odds.includesCashback ? PullsStyle.scopeLabel : PullsStyle.cashback)
            Spacer(minLength: 0)
        }
        .pullsLineBox(12)
        .padding(EdgeInsets(top: 7, leading: 16, bottom: 12, trailing: 16))
        .overlay(alignment: .top) { PublicColor.white.opacity(0.04).frame(height: 1) }
        .accessibilityHidden(true)
    }
}

/// The verdict lamp beside the percentage, set in its own small well.
private struct PullsStatusLED: View {
    let tone: PullOddsTone

    var body: some View {
        PullsDot(color: PullsStyle.color(tone), size: 8)
            .frame(width: 16, height: 16)
            .background {
                PublicSurface(shape: .rounded(999), paints: [.solid(PullsStyle.scopeTrack)],
                              shadows: [.inset(0, 1, 2, 0, 0x000000E6), .outer(0, 1, 0, 0, 0xFFFFFF14)])
            }
    }
}

private struct PullsLegendKey: View {
    let title: String
    let dashed: Bool
    let color: Color

    var body: some View {
        HStack(spacing: 6) {
            Canvas { context, size in
                let line = Path { path in
                    path.move(to: CGPoint(x: 0, y: size.height / 2))
                    path.addLine(to: CGPoint(x: size.width, y: size.height / 2))
                }
                context.stroke(line, with: .color(color.opacity(dashed ? 0.8 : 1)),
                               style: StrokeStyle(lineWidth: 2, dash: dashed ? [4, 2] : []))
            }
            .frame(width: 14, height: 2)
            .publicGlow(dashed ? .clear : color.opacity(0.5), radius: 2)
            PullsTabular(title, size: 10, tracking: 0.06, color: PullsStyle.scopeLegend)
        }
    }
}

/// SF Pro with tabular digits for the instrument readouts. Tracking is in em.
struct PullsTabular: View {
    let text: String
    let size: CGFloat
    var weight = Font.Weight.regular
    var tracking: CGFloat = 0
    var color = PullsStyle.scopeLabel

    init(_ text: String, size: CGFloat, weight: Font.Weight = .regular, tracking: CGFloat = 0,
         color: Color = PullsStyle.scopeLabel) {
        self.text = text
        self.size = size
        self.weight = weight
        self.tracking = tracking
        self.color = color
    }

    var body: some View {
        Text(text)
            .fixedPublicFont(.text(size, weight, tabular: true))
            .tracking(size * tracking)
            .foregroundStyle(color)
            .lineLimit(1)
            .fixedSize()
    }
}

/// The plot's frame on a well of a given width: the y axis keeps 34 pt on the left for its labels, the trace runs from
/// 24 pt (certain) down to 146 pt (never), and the badges and the farmed bracket sit below.
private struct PullsPlotFrame: Hashable {
    static let left: CGFloat = 34
    static let right: CGFloat = 12
    static let top: CGFloat = 24
    static let floor: CGFloat = 146

    let width: CGFloat
    let axisEnd: Int

    var plotWidth: CGFloat { max(1, width - Self.left - Self.right) }

    func x(_ budget: Int) -> CGFloat {
        Self.left + plotWidth * CGFloat(min(max(budget, 0), axisEnd)) / CGFloat(axisEnd)
    }

    func y(_ probability: Double) -> CGFloat { Self.floor - (Self.floor - Self.top) * probability }

    func fraction(_ x: CGFloat) -> Double { Double((x - Self.left) / plotWidth) }

    /// The axis's fifths, less any that would sit under a badge.
    func ticks(avoiding badges: [CGFloat]) -> [Int] {
        let values = (0...5).map { Int((Double(axisEnd) * Double($0) / 5).rounded()) }
        return values.reduce(into: [Int]()) { kept, value in
            if !kept.contains(value), !badges.contains(where: { abs($0 - x(value)) < 28 }) { kept.append(value) }
        }
    }
}

private struct PullsScopePlot: View {
    let odds: PullsBoard.Odds
    @State private var scrubbed: Int?

    var body: some View {
        GeometryReader { proxy in
            let frame = PullsPlotFrame(width: proxy.size.width, axisEnd: odds.axisEnd)
            ZStack(alignment: .topLeading) {
                PullsScopeTraces(odds: odds, frame: frame).equatable()
                labels(frame)
                if let scrubbed { scrub(scrubbed, frame: frame) }
            }
            .contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 6).onChanged {
                scrubbed = odds.budget(at: frame.fraction($0.location.x))
            })
        }
        .frame(height: odds.horizon == nil ? 172 : 204)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Odds by initial pulls")
        .accessibilityValue("\(min(scrubbed ?? odds.now.budget, odds.axisEnd)) pulls, "
                            + PullsFormat.odds(odds.probability(at: scrubbed ?? odds.now.budget)))
        .accessibilityAdjustableAction { direction in
            let current = scrubbed ?? odds.now.budget
            switch direction {
            case .increment: scrubbed = min(odds.axisEnd - 1, current) + 1
            case .decrement: scrubbed = max(0, current - 1)
            @unknown default: break
            }
        }
    }

    @ViewBuilder private func labels(_ frame: PullsPlotFrame) -> some View {
        let nowX = frame.x(odds.now.budget)
        let horizonX = odds.horizon.map { frame.x($0.budget) }
        ForEach([0.5, 0.75, 0.95, 0], id: \.self) { level in
            PullsTabular("\(Int(level * 100))", size: 9.5, color: level == 0.75 ? PullsStyle.scopeGreen : PullsStyle.scopeLabel)
                .frame(width: 26, alignment: .trailing)
                .position(x: 14, y: frame.y(level))
        }
        ForEach(frame.ticks(avoiding: [nowX] + (horizonX.map { [$0] } ?? [])), id: \.self) { value in
            PullsTabular("\(value)", size: 9.5).position(x: frame.x(value), y: 157)
        }
        marker(odds.now, x: nowX, leading: nowX < 96, frame: frame)
        PullsBadge(value: odds.now.budget, lit: true).position(x: nowX, y: 156)
        if let horizon = odds.horizon, let horizonX {
            marker(horizon, title: odds.horizonDay, x: horizonX, leading: horizonX < frame.width - 84, frame: frame)
            PullsBadge(value: horizon.budget, lit: false).position(x: horizonX, y: 156)
            PullsTabular("\(PullsFormat.signed(horizon.budget - odds.now.budget)) farmed", size: 9.5, weight: .semibold,
                      tracking: 0.03, color: PullsStyle.scopeBody)
                .position(x: (nowX + horizonX) / 2, y: 191)
        }
    }

    /// NOW 48.0%, set beside its line on whichever side has room.
    private func marker(_ marker: PullsBoard.Odds.Marker, title: String? = nil, x: CGFloat, leading: Bool,
                        frame: PullsPlotFrame) -> some View {
        let label = HStack(spacing: 0) {
            PullsTabular((title ?? marker.title) + " ", size: 9.5, weight: .semibold, tracking: 0.06,
                      color: PullsStyle.scopeMarker)
            PullsTabular(PullsFormat.odds(marker.probability), size: 9.5, weight: .semibold, tracking: 0.06,
                      color: PullsStyle.color(marker.verdict.tone))
        }
        return label
            .frame(width: 120, alignment: leading ? .leading : .trailing)
            .position(x: leading ? x + 5 + 60 : x - 5 - 60, y: 19)
    }

    private func scrub(_ budget: Int, frame: PullsPlotFrame) -> some View {
        let selected = min(budget, odds.axisEnd)
        let x = frame.x(selected), y = frame.y(odds.probability(at: selected))
        return ZStack(alignment: .topLeading) {
            Canvas { context, _ in
                context.stroke(Path { $0.move(to: CGPoint(x: x, y: PullsPlotFrame.top))
                    $0.addLine(to: CGPoint(x: x, y: PullsPlotFrame.floor + 2)) },
                               with: .color(PublicColor.white), lineWidth: 1)
                context.stroke(Path { $0.move(to: CGPoint(x: x - 4, y: y)); $0.addLine(to: CGPoint(x: x + 4, y: y)) },
                               with: .color(PublicColor.white), lineWidth: 2)
            }
            PullsTabular("\(selected) · \(PullsFormat.odds(odds.probability(at: selected)))", size: 9.5, weight: .bold,
                      color: PullsStyle.scopeGround)
                .padding(.horizontal, 5)
                .frame(height: 14)
                .background(PullsStyle.scopeInk, in: .capsule)
                .position(x: min(frame.width - 44, max(44, x)), y: 6)
        }
        .allowsHitTesting(false)
    }
}

/// The NOW and horizon budgets under the axis: a caret up to the line and a small pill, lit for now.
private struct PullsBadge: View {
    let value: Int
    let lit: Bool

    var body: some View {
        VStack(spacing: 0) {
            Canvas { context, size in
                context.fill(Path { path in
                    path.move(to: CGPoint(x: size.width / 2, y: 0.6))
                    path.addLine(to: CGPoint(x: size.width - 0.6, y: size.height - 0.4))
                    path.addLine(to: CGPoint(x: 0.6, y: size.height - 0.4))
                    path.closeSubpath()
                }, with: .color(PullsStyle.scopeInk.opacity(lit ? 1 : 0.65)))
            }
            .frame(width: 9, height: 6)
            PullsTabular(PullsFormat.number(value), size: 9.5, weight: .bold,
                      color: lit ? PullsStyle.scopeGround : PullsStyle.scopeInk)
                .padding(.horizontal, 5)
                .frame(height: 14)
                .background {
                    PublicSurface(shape: .rounded(4), paints: [.solid(lit ? PullsStyle.scopeInk : PullsStyle.scopeGround)],
                                  shadows: lit ? [.outer(0, 0, 0, 1.5, 0x0E0F12FF)]
                                      : [.inset(0, 0, 0, 1, 0xF4F6FAA6), .outer(0, 0, 0, 1.5, 0x0E0F12FF)])
                }
        }
        .accessibilityHidden(true)
    }
}

private struct PullsScopeTraces: View, Equatable {
    let odds: PullsBoard.Odds
    let frame: PullsPlotFrame

    var body: some View {
        let odds = odds, frame = frame
        Canvas { context, _ in
            let left = PullsPlotFrame.left, top = PullsPlotFrame.top, floor = PullsPlotFrame.floor
            let right = left + frame.plotWidth
            let nowX = frame.x(odds.now.budget), horizonX = odds.horizon.map { frame.x($0.budget) }
            func line(_ from: CGPoint, _ to: CGPoint) -> Path {
                Path { $0.move(to: from); $0.addLine(to: to) }
            }

            var grid = line(CGPoint(x: left, y: top), CGPoint(x: right, y: top))
            for column in 0...10 {
                let x = left + frame.plotWidth * CGFloat(column) / 10
                grid.addPath(line(CGPoint(x: x, y: top), CGPoint(x: x, y: floor)))
            }
            context.stroke(grid, with: .color(PublicColor.white.opacity(0.05)), lineWidth: 1)
            if let horizonX {
                context.fill(Path(CGRect(x: min(nowX, horizonX), y: top, width: abs(horizonX - nowX), height: floor - top)),
                             with: .color(PullsStyle.scopeInk.opacity(0.03)))
            }
            context.stroke(line(CGPoint(x: left, y: floor), CGPoint(x: right, y: floor)),
                           with: .color(PublicColor.white.opacity(0.22)), lineWidth: 1)
            var stubs = Path()
            for value in frame.ticks(avoiding: [nowX] + (horizonX.map { [$0] } ?? [])) {
                stubs.addPath(line(CGPoint(x: frame.x(value), y: floor), CGPoint(x: frame.x(value), y: floor + 4)))
            }
            context.stroke(stubs, with: .color(PublicColor.white.opacity(0.3)), lineWidth: 1)
            let dash = StrokeStyle(lineWidth: 1, dash: [2, 3])
            for level in [0.5, 0.95] {
                context.stroke(line(CGPoint(x: left, y: frame.y(level)), CGPoint(x: right, y: frame.y(level))),
                               with: .color(PublicColor.white.opacity(0.18)), style: dash)
            }
            context.stroke(line(CGPoint(x: left, y: frame.y(0.75)), CGPoint(x: right, y: frame.y(0.75))),
                           with: .color(PullsStyle.green.opacity(0.4)), style: dash)

            let primary = odds.includesCashback ? PullsStyle.cashback : PullsStyle.scopeInk
            let secondary = odds.includesCashback ? PullsStyle.scopeLabel : PullsStyle.cashback
            let selected = odds.selectedCurve, other = odds.includesCashback ? odds.raw : odds.cashback
            var area = Self.trace(selected, frame: frame, through: odds.now.budget)
            area.addLine(to: CGPoint(x: nowX, y: floor))
            area.addLine(to: CGPoint(x: left, y: floor))
            area.closeSubpath()
            context.fill(area, with: .color(primary.opacity(0.08)))
            context.stroke(Self.trace(other, frame: frame), with: .color(secondary.opacity(0.55)),
                           style: StrokeStyle(lineWidth: 1.4, lineCap: .round, dash: [4, 3]))
            let trace = Self.trace(selected, frame: frame)
            context.stroke(trace, with: .color(primary.opacity(0.16)),
                           style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
            context.stroke(trace, with: .color(primary), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))

            context.stroke(line(CGPoint(x: nowX, y: 18), CGPoint(x: nowX, y: floor)),
                           with: .color(PullsStyle.scopeInk.opacity(0.55)), lineWidth: 1)
            let bracket = PullsStyle.scopeMarker.opacity(0.65)
            if let horizon = odds.horizon, let horizonX {
                context.stroke(line(CGPoint(x: horizonX, y: 18), CGPoint(x: horizonX, y: floor)),
                               with: .color(PullsStyle.scopeInk.opacity(0.55)), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                context.stroke(line(CGPoint(x: nowX, y: 170), CGPoint(x: nowX, y: 182)), with: .color(bracket), lineWidth: 1.2)
                context.stroke(line(CGPoint(x: nowX, y: 176), CGPoint(x: horizonX, y: 176)), with: .color(bracket),
                               lineWidth: 1.2)
                context.stroke(line(CGPoint(x: horizonX, y: 170), CGPoint(x: horizonX, y: 182)), with: .color(bracket),
                               style: StrokeStyle(lineWidth: 1.2, dash: [2, 2]))
                Self.point(&context, CGPoint(x: horizonX, y: frame.y(horizon.probability)),
                           color: PullsStyle.color(horizon.verdict.tone))
            }
            let otherNow = other[min(max(odds.now.budget, 0), max(0, other.count - 1))]
            let hollow = Path(ellipseIn: CGRect(x: nowX - 2.6, y: frame.y(otherNow) - 2.6, width: 5.2, height: 5.2))
            context.fill(hollow, with: .color(PullsStyle.scopeGround))
            context.stroke(hollow, with: .color(secondary), lineWidth: 1.3)
            Self.point(&context, CGPoint(x: nowX, y: frame.y(odds.now.probability)),
                       color: PullsStyle.color(odds.now.verdict.tone))
        }
        .accessibilityHidden(true)
    }

    private static func point(_ context: inout GraphicsContext, _ center: CGPoint, color: Color) {
        let dot = Path(ellipseIn: CGRect(x: center.x - 4.5, y: center.y - 4.5, width: 9, height: 9))
        context.fill(dot, with: .color(color))
        context.stroke(dot, with: .color(PullsStyle.scopeGround), lineWidth: 2)
    }

    /// The curve from 0 pulls, up to `through` pulls when given, held flat to the axis end past its last value.
    private static func trace(_ values: [Double], frame: PullsPlotFrame, through: Int? = nil) -> Path {
        Path { path in
            guard !values.isEmpty else { return }
            let last = min(values.count - 1, through ?? values.count - 1)
            for index in 0...last {
                let point = CGPoint(x: frame.x(index), y: frame.y(values[index]))
                if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            if let through, through > last {
                path.addLine(to: CGPoint(x: frame.x(through), y: frame.y(values[last])))
            } else if through == nil {
                path.addLine(to: CGPoint(x: frame.x(frame.axisEnd), y: frame.y(values[last])))
            }
        }
    }
}
