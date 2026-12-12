import StationCore
import StationDesignKit
import SwiftUI

struct PullsDials: View {
    let dials: [PullsBoard.Dial]
    let step: (SignalChannel, Int) -> Void
    let toggle: (SignalChannel) -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    // Both columns change arrangement together, including when just one channel is guaranteed.
    private var separateKeys: Bool {
        typeSize.isAccessibilitySize || (typeSize > .large && dials.contains(where: \.guaranteed))
    }

    var body: some View {
        Grid(horizontalSpacing: 10, verticalSpacing: 12) {
            GridRow(alignment: .top) {
                ForEach(dials, id: \.channel) { PullsDialHeader(dial: $0) }
            }
            GridRow {
                ForEach(dials, id: \.channel) { dial in
                    PullsDial(dial: dial) { step(dial.channel, $0) }
                }
            }
            GridRow {
                ForEach(dials, id: \.channel) { dial in
                    PullsDialKeys(dial: dial, separate: separateKeys, step: { step(dial.channel, $0) }, toggle: { toggle(dial.channel) })
                }
            }
        }
        .padding(EdgeInsets(top: 16, leading: 12, bottom: 14, trailing: 12))
        .frame(maxWidth: .infinity)
        .publicSurface(.slab())
    }
}

private struct PullsDialHeader: View {
    let dial: PullsBoard.Dial

    @Environment(\.dynamicTypeSize) private var typeSize

    /// W‑Engine with a non-breaking hyphen, so large text never splits it as W- / Engine.
    private var title: some View {
        Text(dial.title.replacing("-", with: "\u{2011}")).publicText(PullsStyle.cardTitle).fixedSize()
    }

    private var hardPity: some View {
        Text("Hard \(dial.hardPity)").publicText(PullsStyle.muted).fixedSize()
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            if !typeSize.isAccessibilitySize {
                HStack(alignment: .firstTextBaseline) {
                    title
                    Spacer(minLength: 4)
                    hardPity
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                title
                hardPity
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity)
    }
}

private struct PullsDialKeys: View {
    let dial: PullsBoard.Dial
    let separate: Bool
    let step: (Int) -> Void
    let toggle: () -> Void
    @State private var flips = 0

    var body: some View {
        VStack(spacing: 8) {
            if separate { guarantee }
            HStack(spacing: 6) {
                PullsStepKey(symbol: "minus", label: "One fewer pull", enabled: dial.pity > dial.range.lowerBound) {
                    step(-1)
                }
                if separate { Spacer() } else { guarantee }
                PullsStepKey(symbol: "plus", label: "One more pull", enabled: dial.pity < dial.range.upperBound) {
                    step(1)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var guarantee: some View {
        Button {
            flips += 1
            toggle()
        } label: {
            HStack(spacing: 6) {
                PullsDot(color: dial.guaranteed ? PullsStyle.green : PublicColor.unlit)
                Text(dial.keyTitle)
                    .publicText(dial.guaranteed ? PullsStyle.keyLabel : PullsStyle.keyLabelOff)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, minHeight: 30)
            .publicSurface(.metalKey())
            .contentShape(.capsule)
        }
        .buttonStyle(PullsPressStyle())
        .sensoryFeedback(PublicHaptics.metalKey, trigger: flips)
        .accessibilityLabel("\(dial.title) next S-rank")
        .accessibilityValue(dial.keyTitle)
        .accessibilityHint("Switches between guaranteed and \(dial.odds)")
    }
}

struct PullsDial: View {
    let dial: PullsBoard.Dial
    let step: (Int) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let warm = dial.verdict != .calm
        let ink = dial.pity == 0 ? PublicColor.faint : PublicColor.text
        let glow = warm ? PullsStyle.amber : PublicColor.lcdInk
        ZStack {
            PullsScopeWell(circle: true, tint: PullsStyle.dialLight, center: UnitPoint(x: 0.5, y: 0.42), glow: 0x39D35314)
            PullsDialFace(pity: Double(dial.pity), hardPity: dial.hardPity, softPityStart: dial.softPityStart,
                          warm: warm)
                .animation(PublicMotion.unlessReduced(PublicMotion.land, reduceMotion), value: dial.pity)
            VStack(spacing: 4) {
                StationDotMatrix(text: "\(dial.pity)", metrics: PullsStyle.dialNumeral, height: 38, ink: ink,
                                 glow: dial.pity == 0 ? nil : glow.opacity(0.25), glowRadius: 7, diamondZero: true)
                Text(dial.caption)
                    .publicText(PullsStyle.dialCaption, color: warm ? PullsStyle.amber : PublicColor.muted)
            }
            .padding(.top, 4)
        }
        .frame(width: 148, height: 148)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(dial.title) pity")
        .accessibilityValue("\(dial.pity) of \(dial.hardPity), \(dial.caption), " + (dial.guaranteed ? "guaranteed" : dial.odds))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: if dial.pity < dial.range.upperBound { step(1) }
            case .decrement: if dial.pity > dial.range.lowerBound { step(-1) }
            @unknown default: break
            }
        }
    }
}

private struct PullsDialFace: View, Animatable {
    var pity: Double
    let hardPity: Int
    let softPityStart: Int
    let warm: Bool

    nonisolated var animatableData: Double {
        get { pity }
        set { pity = newValue }
    }

    var body: some View {
        let pity = pity, hard = hardPity, soft = softPityStart, warm = warm
        Canvas { context, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let ticks = hard / 2, last = Double(max(1, hard - 2))
            func point(_ degrees: Double, _ radius: CGFloat) -> CGPoint {
                let radians = degrees * .pi / 180
                return CGPoint(x: center.x + radius * sin(radians), y: center.y - radius * cos(radians))
            }
            func angle(_ value: Double) -> Double { 225 + 270 * min(value, last) / last }
            let lit = warm ? PullsStyle.amber : PublicColor.lampGreen
            var unlitPath = Path(), softPath = Path(), litPath = Path()
            for index in 0..<ticks {
                let value = Double(index * 2)
                let inSoft = index * 2 >= soft
                let degrees = angle(value)
                let segment = Path { path in
                    path.move(to: point(degrees, inSoft ? 46 : 49))
                    path.addLine(to: point(degrees, 58))
                }
                if value < pity { litPath.addPath(segment) } else if inSoft { softPath.addPath(segment) }
                else { unlitPath.addPath(segment) }
            }
            let style = StrokeStyle(lineWidth: 2.4, lineCap: .round)
            context.stroke(unlitPath, with: .color(Color(rgba: 0xFFFFFF1F)), style: style)
            context.stroke(softPath, with: .color(Color(rgba: 0xFFB54747)), style: style)
            var glow = context
            glow.addFilter(.shadow(color: lit.opacity(0.5), radius: 3))
            glow.stroke(litPath, with: .color(lit), style: style)
            guard pity > 0 else { return }
            let needle = Path { path in
                path.move(to: point(angle(pity), Int(pity) >= soft ? 46 : 49))
                path.addLine(to: point(angle(pity), 58))
            }
            glow.stroke(needle, with: .color(warm ? PullsStyle.dialAmber : PublicColor.lcdInk),
                        style: StrokeStyle(lineWidth: 3, lineCap: .round))
        }
        .accessibilityHidden(true)
    }
}

struct PullsStepKey: View {
    let symbol: String
    let label: String
    var enabled = true
    var size: CGFloat = 30
    let action: () -> Void
    @State private var taps = 0

    var body: some View {
        Button {
            taps += 1
            action()
        } label: {
            Image(systemName: symbol)
                .fixedPublicFont(.symbol(size * 0.42, .semibold))
                .foregroundStyle(enabled ? PublicColor.text : PublicColor.faint)
                .frame(width: size, height: size)
                .publicSurface(.glass())
                .contentShape(.rect.inset(by: min(0, (size - 44) / 2)))
        }
        .buttonStyle(PullsPressStyle())
        .buttonRepeatBehavior(.enabled)
        .disabled(!enabled)
        .sensoryFeedback(PublicHaptics.selection, trigger: taps)
        .accessibilityLabel(label)
    }
}

struct PullsPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.publicPressed(configuration.isPressed)
    }
}

struct PullsBangbooBay: View {
    let bangboo: PullsBoard.Bangboo

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                PullsBooponGlyph()
                    .padding(8)
                    .frame(width: 40, height: 40)
                    .publicSurface(.well(radius: 11))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Bangboo Channel").publicText(PullsStyle.cardTitle)
                    Text("Pity \(bangboo.pity) of \(bangboo.hardPity)").publicText(PullsStyle.muted)
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 2) {
                    PublicFigure("\(bangboo.percent)", unit: "%", style: PullsStyle.percent,
                                 unitStyle: PullsStyle.percentUnit, color: PullsStyle.color(bangboo.tone))
                        .publicRoll(number: Double(bangboo.percent))
                    Text(bangboo.caption).publicText(PullsStyle.muted)
                }
            }
            PullsBangbooMeter(pity: bangboo.pityFraction, boopons: bangboo.booponFraction)
        }
        .padding(14)
        .publicSurface(.slab())
        .accessibilityElement(children: .combine)
    }
}

private struct PullsBangbooMeter: View {
    let pity: Double
    let boopons: Double

    var body: some View {
        Canvas { context, size in
            let radius = size.height / 2
            PublicDraw.surface(&context, in: CGRect(origin: .zero, size: size), shape: .rounded(radius),
                               paints: [.solid(PullsStyle.well)], shadows: [.inset(0, 1, 2, 0, 0x000000BF)])
            var inside = context
            inside.clip(to: PublicShape.rounded(radius).path(in: CGRect(origin: .zero, size: size)))
            let silver = CGRect(x: 0, y: 0, width: size.width * pity, height: size.height)
            let green = CGRect(x: silver.maxX, y: 0, width: size.width * boopons, height: size.height)
            PublicDraw.surface(&inside, in: silver, shape: .rounded(0), paints: [PullsMeter.paint(.text)])
            PublicDraw.surface(&inside, in: green, shape: .rounded(0), paints: [PullsMeter.paint(.green)])
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }
}

struct PullsPityNoteCard: View {
    let note: PullsBoard.PityNote

    var body: some View {
        switch note {
        case .soft(let target, let title, let detail):
            PullsCallout(target: target, title: title, detail: detail)
        case .hard(let target, let title, let detail):
            PullsCallout(target: target, title: title, detail: detail, urgent: true)
        case .coldStart:
            EmptyView()
        }
    }
}

struct PullsCallout: View {
    let target: PullsBoard.Target?
    let title: String
    let detail: String
    var urgent = false

    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: 12) {
                if let target {
                    AgentsPortrait(name: target.name, art: target.art, attribute: target.attribute, radius: 12,
                                   monogram: 15)
                        .frame(width: 44, height: 44)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).publicText(PullsStyle.rowTitle)
                    Text(detail).publicText(urgent ? PullsStyle.detail.colored(PullsStyle.amber) : PullsStyle.detail)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
        }
        .padding(.vertical, 14)
        .padding(.horizontal, 16)
        .publicSurface(.slab())
    }
}
