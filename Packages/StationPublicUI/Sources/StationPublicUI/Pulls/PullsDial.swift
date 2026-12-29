import StationCore
import StationDesignKit
import SwiftUI

struct PullsDials: View {
    let dials: [PullsBoard.Dial]
    let diameter: CGFloat
    let edit: (PullsBoard.Dial) -> Void
    let step: (SignalChannel, Int) -> Void
    let toggle: (SignalChannel) -> Void

    var body: some View {
        VStack(spacing: 5) {
            Capsule().fill(PublicColor.detail.opacity(0.48)).frame(width: 38, height: 4)
                .accessibilityHidden(true)
            HStack(alignment: .top, spacing: 10) {
                ForEach(dials, id: \.channel) { dial in
                    PullsDialColumn(dial: dial, diameter: diameter, edit: { edit(dial) },
                                    step: { step(dial.channel, $0) }, toggle: { toggle(dial.channel) })
                }
            }
            .frame(maxWidth: 510)
        }
        .padding(.top, 7)
        .frame(maxWidth: .infinity)
    }
}

private struct PullsDialColumn: View {
    let dial: PullsBoard.Dial
    let diameter: CGFloat
    let edit: () -> Void
    let step: (Int) -> Void
    let toggle: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 8) {
            Text(dial.title).publicText(PullsStyle.cardTitle)
            PullsDial(dial: dial, step: step)
                .frame(width: diameter, height: diameter)
                .onTapGesture(perform: edit)
                .accessibilityAction(.default, edit)
                .accessibilityHint("Double tap to enter pity or swipe to adjust")
            if typeSize.publicStacks { guarantee }
            HStack(spacing: 4) {
                PullsStepKey(symbol: "minus", label: "One fewer \(dial.title) pull",
                             enabled: dial.pity > dial.range.lowerBound, size: 44) { step(-1) }
                if typeSize.publicStacks { Spacer() } else { guarantee }
                PullsStepKey(symbol: "plus", label: "One more \(dial.title) pull",
                             enabled: dial.pity < dial.range.upperBound, size: 44) { step(1) }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var guarantee: some View {
        Button(action: toggle) {
            VStack(spacing: 4) {
                Text(dial.keyTitle)
                    .publicText(dial.guaranteed ? PullsStyle.keyLabel : PullsStyle.keyLabelOff)
                    .lineLimit(1).minimumScaleFactor(0.65)
                    .contentTransition(reduceMotion ? .opacity : .numericText())
                Capsule().fill(dial.guaranteed ? PublicColor.lampGreen : PublicColor.unlit)
                    .frame(width: 26, height: 3)
                    .publicGlow(PublicColor.lampGreen.opacity(dial.guaranteed ? 0.5 : 0), radius: 4)
            }
            .padding(.horizontal, 3)
            .frame(maxWidth: .infinity, minHeight: 44)
            .publicSurface(.well())
            .publicChromeSink()
            .contentShape(.rect)
            .animation(PublicMotion.reducedToFade(PublicMotion.passLatch, reduceMotion), value: dial.guaranteed)
        }
        .buttonStyle(PublicChromePressStyle())
        .accessibilityLabel("\(dial.title) next S-rank")
        .accessibilityValue(dial.keyTitle)
        .accessibilityHint("Switches between guaranteed and \(dial.odds)")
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
            VStack(spacing: 2) {
                StationDotMatrix(text: "\(dial.pity)", metrics: PullsStyle.dialNumeral, height: 38, ink: ink,
                                 glow: dial.pity == 0 ? nil : glow.opacity(0.25), glowRadius: 7, diamondZero: true)
                Text(dial.caption)
                    .publicText(PullsStyle.dialCaption, color: warm ? PullsStyle.amber : PublicColor.muted)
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

final class PullsDialTicks {
    struct Scale: Equatable {
        let hard: Int
        let soft: Int

        func mark(at value: Double) -> Path {
            let last = Double(max(1, hard - 2))
            let radians = (225 + 270 * min(value, last) / last) * .pi / 180
            func point(_ radius: CGFloat) -> CGPoint {
                CGPoint(x: 74 + radius * sin(radians), y: 74 - radius * cos(radians))
            }
            return Path { path in
                path.move(to: point(value >= Double(soft) ? 46 : 49))
                path.addLine(to: point(58))
            }
        }
    }

    struct Paths {
        var unlit = Path()
        var soft = Path()
        var lit = Path()
    }

    private(set) var segments = StationLiveMemo<Scale, [Path]>()
    private var last: (scale: Scale, lit: Int, paths: Paths)?

    func paths(on scale: Scale, pity: Double) -> Paths {
        // The needle moves continuously, but a tick lights only after the needle passes it.
        let lit = Int((pity / 2).rounded(.up))
        if let last, last.scale == scale, last.lit == lit { return last.paths }
        let marks = segments.value(for: scale) {
            (0..<(scale.hard / 2)).map { scale.mark(at: Double($0 * 2)) }
        }
        var paths = Paths()
        for (index, mark) in marks.enumerated() {
            if index < lit { paths.lit.addPath(mark) }
            else if index * 2 >= scale.soft { paths.soft.addPath(mark) }
            else { paths.unlit.addPath(mark) }
        }
        last = (scale, lit, paths)
        return paths
    }
}

private struct PullsDialFace: View, Animatable {
    var pity: Double
    let hardPity: Int
    let softPityStart: Int
    let warm: Bool

    @State private var ticks = PullsDialTicks()

    nonisolated var animatableData: Double {
        get { pity }
        set { pity = newValue }
    }

    var body: some View {
        let dial = PullsDialTicks.Scale(hard: hardPity, soft: softPityStart)
        let paths = ticks.paths(on: dial, pity: pity)
        let needle = pity > 0 ? dial.mark(at: pity) : nil
        let warm = warm
        Canvas { context, size in
            let scale = min(size.width, size.height) / 148
            context.scaleBy(x: scale, y: scale)
            let lit = warm ? PullsStyle.amber : PublicColor.lampGreen
            let style = StrokeStyle(lineWidth: 2.4, lineCap: .round)
            context.stroke(paths.unlit, with: .color(Color(rgba: 0xFFFFFF1F)), style: style)
            context.stroke(paths.soft, with: .color(Color(rgba: 0xFFB54747)), style: style)
            var glow = context
            glow.addFilter(.shadow(color: lit.opacity(0.5), radius: 3))
            glow.stroke(paths.lit, with: .color(lit), style: style)
            guard let needle else { return }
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
