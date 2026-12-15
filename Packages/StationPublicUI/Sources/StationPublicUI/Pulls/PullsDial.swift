import StationCore
import StationDesignKit
import SwiftUI

struct PullsDials: View {
    let dials: [PullsBoard.Dial]
    let step: (SignalChannel, Int) -> Void
    let toggle: (SignalChannel) -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            ForEach(dials, id: \.channel) { dial in
                PullsDialColumn(dial: dial, step: { step(dial.channel, $0) }, toggle: { toggle(dial.channel) })
            }
        }
        .padding(EdgeInsets(top: 16, leading: 12, bottom: 14, trailing: 12))
        .frame(maxWidth: .infinity)
        .publicSurface(.slab())
    }
}

private struct PullsDialColumn: View {
    let dial: PullsBoard.Dial
    let step: (Int) -> Void
    let toggle: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 7) {
            HStack(alignment: .firstTextBaseline) {
                Text(dial.title).publicText(PullsStyle.cardTitle)
                Spacer(minLength: 4)
                Text("Hard \(dial.hardPity)").publicText(PullsStyle.muted)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .padding(.horizontal, 4)
            PullsDial(dial: dial, step: step)
            HStack(spacing: 0) {
                PullsStepKey(symbol: "minus", label: "One fewer pull", enabled: dial.pity > dial.range.lowerBound) {
                    step(-1)
                }
                .frame(width: 39, height: PublicMetric.tap)
                Button(action: toggle) {
                    HStack(spacing: 4) {
                        PullsDot(color: dial.guaranteed ? PullsStyle.green : PublicColor.unlit)
                            .publicPop(.medalPop, trigger: dial.guaranteed)
                        ViewThatFits(in: .horizontal) {
                            Text(dial.keyTitle).lineLimit(1).minimumScaleFactor(0.78)
                                .frame(width: dial.guaranteed ? 70 : 40)
                            Text(dial.guaranteed ? "100%" : dial.odds).lineLimit(1).minimumScaleFactor(0.7)
                        }
                        .publicText(dial.guaranteed ? PullsStyle.keyLabel : PullsStyle.keyLabelOff)
                        .contentTransition(reduceMotion ? .opacity : .numericText())
                    }
                    .padding(.horizontal, 4)
                    .frame(maxWidth: .infinity, minHeight: 32)
                    .publicSurface(.metalKey())
                    .publicChromeSink()
                    .frame(minHeight: PublicMetric.tap)
                    .contentShape(.rect)
                    .animation(PublicMotion.reducedToFade(PublicMotion.passLatch, reduceMotion), value: dial.guaranteed)
                }
                .buttonStyle(PublicChromePressStyle())
                .accessibilityLabel("\(dial.title) next S-rank")
                .accessibilityValue(dial.guaranteed ? "Guaranteed" : dial.odds)
                .accessibilityHint("Switches between guaranteed and \(dial.odds)")
                PullsStepKey(symbol: "plus", label: "One more pull", enabled: dial.pity < dial.range.upperBound) {
                    step(1)
                }
                .frame(width: 39, height: PublicMetric.tap)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

struct PullsDial: View {
    let dial: PullsBoard.Dial
    let step: (Int) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @GestureState private var travel: CGFloat?

    var body: some View {
        let preview = dial.scrubbed(by: travel ?? 0)
        face(preview)
            .scaleEffect(travel != nil && !reduceMotion ? 1.035 : 1)
            .animation(PublicMotion.unlessReduced(PublicMotion.tabSnap, reduceMotion), value: travel != nil)
            .contentShape(.circle)
            .simultaneousGesture(scrub)
            .sensoryFeedback(PublicHaptics.selection, trigger: preview.pity / 5) { _, _ in travel != nil }
            .sensoryFeedback(PublicHaptics.engageCheckpoint, trigger: dial.verdict) { _, new in new != .calm }
    }

    private var scrub: some Gesture {
        DragGesture(minimumDistance: 12)
            .updating($travel) { drag, points, _ in
                guard DeckSwipe.horizontal(drag.translation) else { return }
                points = drag.translation.width
            }
            .onEnded { drag in
                // GestureState can already have reset when SwiftUI delivers the last sample.
                guard DeckSwipe.horizontal(drag.translation) else { return }
                let change = dial.scrubbed(by: drag.translation.width).pity - dial.pity
                if change != 0 { step(change) }
            }
    }

    private func face(_ dial: PullsBoard.Dial) -> some View {
        let warm = dial.verdict != .calm
        let ink = dial.pity == 0 ? PublicColor.faint : PublicColor.text
        let glow = warm ? PullsStyle.amber : PublicColor.lcdInk
        return ZStack {
            Circle()
                .fill(RadialGradient(stops: [.init(color: PullsStyle.dialLight, location: 0),
                                             .init(color: PublicColor.lcdGlass, location: 0.62),
                                             .init(color: PullsStyle.dialShade, location: 1)],
                                     center: .center, startRadius: 0, endRadius: 74))
                .overlay(Circle().strokeBorder(PublicColor.black.opacity(0.7), lineWidth: 1))
                .background { Circle().fill(PublicColor.white.opacity(0.07)).offset(y: 1) }
            PullsDialFace(pity: Double(dial.pity), hardPity: dial.hardPity, softPityStart: dial.softPityStart,
                          warm: warm)
                .animation(PublicMotion.unlessReduced(TodayMotion.pace(PublicMotion.tabSnap),
                                                      reduceMotion || travel != nil), value: dial.pity)
            VStack(spacing: 0) {
                Text("\(dial.pity)")
                    .publicText(PullsStyle.dialFigure, color: ink)
                    .publicGlow(glow.opacity(dial.pity == 0 ? 0 : 0.25), radius: 14)
                    .publicRoll(number: Double(dial.pity))
                    .transaction { if travel != nil { $0.animation = nil } }
                Text(dial.caption)
                    .publicText(PullsStyle.muted, color: warm ? PullsStyle.amber : PublicColor.muted)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .frame(maxWidth: 164)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(dial.title) pity")
        .accessibilityValue("\(dial.pity) of \(dial.hardPity), \(dial.caption), " + (dial.guaranteed ? "guaranteed" : dial.odds))
        .accessibilityHint("Swipe left or right on the dial to change pity")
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
            let scale = min(size.width, size.height) / 148
            context.scaleBy(x: scale, y: scale)
            let center = CGPoint(x: 74, y: 74)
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
                .stationInteractiveGlass(in: Circle())
                .contentShape(.rect.inset(by: min(0, (size - 44) / 2)))
        }
        .buttonStyle(EventsPressStyle(feel: nil))
        .buttonRepeatBehavior(.enabled)
        .disabled(!enabled)
        .sensoryFeedback(PublicHaptics.selection, trigger: taps)
        .accessibilityLabel(label)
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
