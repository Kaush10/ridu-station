import StationDesignKit
import SwiftUI

struct CodeRewardDisplay: View {
    let amount: Int
    let caption: String
    var compact = false
    var countOnly = false
    /// Receipts reserve a line for Mail until the last answer arrives.
    enum Mail { case omitted, reserved, visible }
    var mail: Mail = .omitted
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: compact ? 2 : 4) {
                Text(caption.uppercased())
                    .publicText(EventsStyle.posterKicker, color: PublicColor.figureDim)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(EventsFormat.number(amount))
                        .publicText(compact ? EventsStyle.bundleFigure : EventsStyle.heroFigure)
                        .lineLimit(1).minimumScaleFactor(0.62)
                        .publicRoll(amount)
                    Text(countOnly ? (amount == 1 ? "code" : "codes") : "Polychrome")
                        .publicText(EventsStyle.bundleUnit)
                        .lineLimit(1).minimumScaleFactor(0.8)
                }
                if !countOnly, mail != .omitted {
                    Text("Check in-game Mail")
                        .publicText(PublicType.detail, color: PublicColor.figureDim)
                        .opacity(mail == .visible ? 1 : 0)
                        .accessibilityHidden(mail != .visible)
                }
            }
            .layoutPriority(1)
            Spacer(minLength: 0)
            if !countOnly {
                CodeFilm()
                    .frame(maxWidth: compact ? 94 : 128)
                    .frame(height: compact ? 64 : 92)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, compact ? 16 : 20)
        .padding(.vertical, compact ? 8 : 12)
        .frame(maxWidth: .infinity, minHeight: compact ? 82 : 116, alignment: .leading)
        .background {
            LinearGradient(colors: [EventsStyle.filmBlack, EventsStyle.filmGround, EventsStyle.filmEdge],
                           startPoint: .leading, endPoint: .trailing)
            if !countOnly {
                RadialGradient(colors: [EventsStyle.filmPink.opacity(0.28), .clear],
                               center: UnitPoint(x: 0.89, y: 0.73), startRadius: 0, endRadius: 99)
                RadialGradient(colors: [EventsStyle.filmBlue.opacity(0.25), .clear],
                               center: UnitPoint(x: 0.67, y: 0.35), startRadius: 0, endRadius: 92)
            }
        }
        .clipShape(.rect(cornerRadius: 18))
        .crtGlass(radius: 18, depth: .card)
        .accessibilityElement(children: .combine)
        .animation(PublicMotion.unlessReduced(PublicMotion.number, reduceMotion), value: amount)
    }
}

private struct CodeFilm: View {
    /// A canvas can't draw outside its own layer, and the front frame's corner and shadow fall below this view's frame.
    /// The layer reaches the card's edges instead, where the card clips it.
    private static let bleed: CGFloat = 20

    var body: some View {
        Canvas { context, size in
            let scale = min((size.width - Self.bleed * 2) / 132, (size.height - Self.bleed * 2) / 96)
            context.translateBy(x: size.width / 2, y: size.height / 2)
            context.scaleBy(x: scale, y: scale)
            for index in (0...2).reversed() {
                var c = context
                c.translateBy(x: CGFloat(1 - index) * 10, y: CGFloat(1 - index) * 6)
                c.rotate(by: .degrees(Double(index) * 13 - 14))
                Self.frame(in: &c, rear: index > 0)
            }
        }
        .padding(-Self.bleed)
        .allowsHitTesting(false)
    }

    private static func frame(in c: inout GraphicsContext, rear: Bool) {
        let bounds = CGRect(x: -47, y: -33, width: 94, height: 66)
        let shell = Path(roundedRect: bounds, cornerRadius: 9)
        let glass = Path(roundedRect: CGRect(x: -39, y: -18, width: 78, height: 36), cornerRadius: 3)
        c.drawLayer { layer in
            layer.addFilter(.shadow(color: .black.opacity(0.65), radius: 5, y: 5))
            layer.fill(shell.offsetBy(dx: 0, dy: 3), with: .color(EventsStyle.filmSide))
        }
        let metal = Gradient(colors: [EventsStyle.filmSteel, .white, EventsStyle.filmSilver, .white, EventsStyle.filmShade])
        c.fill(shell, with: .linearGradient(metal, startPoint: CGPoint(x: -30, y: -39), endPoint: CGPoint(x: 21, y: 39)))
        c.stroke(shell, with: .color(.white.opacity(0.75)), lineWidth: 0.8)
        for i in -3...3 {
            for y in [-25, 25] {
                let rect = CGRect(x: i * 11 - 3, y: y - 2, width: 6, height: 4)
                c.fill(Path(roundedRect: rect, cornerRadius: 1.3), with: .color(EventsStyle.filmHole))
            }
        }
        c.stroke(glass, with: .color(EventsStyle.filmWindow), lineWidth: 3)
        c.drawLayer { layer in
            layer.clip(to: glass)
            let colors = EventsStyle.filmStripes
            for i in 0..<3 {
                let x = CGFloat(i * 28 - 41)
                var stripe = Path()
                stripe.move(to: CGPoint(x: x + 7, y: -18))
                stripe.addLine(to: CGPoint(x: x + 36, y: -18))
                stripe.addLine(to: CGPoint(x: x + 22, y: 18))
                stripe.addLine(to: CGPoint(x: x - 7, y: 18))
                stripe.closeSubpath()
                layer.fill(stripe, with: .color(colors[i]))
            }
            layer.fill(glass, with: .linearGradient(Gradient(colors: [.white.opacity(0.46), .clear, .black.opacity(0.14)]),
                                                    startPoint: CGPoint(x: 0, y: -18), endPoint: CGPoint(x: 0, y: 18)))
        }
        if rear { c.fill(shell, with: .color(.black.opacity(0.39))) }
    }
}
