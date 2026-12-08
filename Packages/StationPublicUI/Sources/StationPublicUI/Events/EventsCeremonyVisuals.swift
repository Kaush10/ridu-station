import StationCore
import StationDesignKit
import SwiftUI

struct EventsMiniEnvelopeView: View {
    let codes: [String]

    var body: some View {
        let shown = Array(codes.prefix(3))
        ZStack(alignment: .topLeading) {
            if shown.count >= 3 {
                miniTicket(shown[2])
                    .rotationEffect(.degrees(3), anchor: .topLeading)
                    .offset(x: 36, y: -1)
            }
            if shown.count >= 2 {
                miniTicket(shown[1])
                    .rotationEffect(.degrees(-1.5), anchor: .topLeading)
                    .offset(x: 22, y: 16)
            }
            if let first = shown.first {
                miniTicket(first)
                    .rotationEffect(.degrees(-4), anchor: .topLeading)
                    .offset(x: 10, y: 32)
            }
            ZStack {
                EventsStyle.miniEnvelopeBody.equatable()
                Canvas { context, size in
                    var flap = Path()
                    flap.move(to: .zero)
                    flap.addLine(to: CGPoint(x: size.width / 2, y: 40))
                    flap.addLine(to: CGPoint(x: size.width, y: 0))
                    context.fill(flap, with: .color(EventsStyle.envelopeFlapFill))
                    context.stroke(flap, with: .color(EventsStyle.envelopeFlapStroke), lineWidth: 1.5)
                    var creases = Path()
                    creases.move(to: CGPoint(x: 0, y: size.height))
                    creases.addLine(to: CGPoint(x: 52, y: 36))
                    creases.move(to: CGPoint(x: size.width, y: size.height))
                    creases.addLine(to: CGPoint(x: 84, y: 36))
                    context.stroke(creases, with: .color(EventsStyle.envelopeCrease), lineWidth: 1.2)
                }
            }
            .frame(width: 136, height: 76)
            .clipShape(.rect(cornerRadius: 12))
            .offset(x: 0, y: 48)

            ZStack {
                EventsStyle.miniSealMedallion.equatable()
                PolychromeGlyph()
                    .frame(width: 24, height: 24)
            }
            .frame(width: 36, height: 36)
            .offset(x: 50, y: 66)
        }
        .frame(width: 136, height: 124, alignment: .topLeading)
        .accessibilityHidden(true)
    }

    private func miniTicket(_ code: String) -> some View {
        Text(code)
            .publicText(EventsStyle.ceremonyTicketMiniCode, color: EventsStyle.ticketInk)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .padding(.top, 4)
            .padding(.horizontal, 9)
            .frame(width: 96, height: 62, alignment: .topLeading)
            .publicSurface(EventsStyle.miniPeekTicket)
    }
}

struct EventsSealedEnvelopeView: View {
    let tickets: [EventsCeremony.Ticket]
    let holdProgress: Double
    let breaking: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shown = Array(tickets.prefix(3))
        let countLabel = "\(tickets.count) \(tickets.count == 1 ? "CODE" : "CODES") · SEALED"
        let tremble: Double = (holdProgress > 0 && !breaking && !reduceMotion)
            ? sin(holdProgress * 14 * .pi)
            : 0
        ZStack(alignment: .topLeading) {
            if shown.count >= 3 {
                peekTicket(shown[2], offset: CGPoint(x: 100, y: breaking ? -24 : 0),
                           angle: breaking ? 1.5 : 3)
            }
            if shown.count >= 2 {
                peekTicket(shown[1], offset: CGPoint(x: 60, y: breaking ? 20 : 46),
                           angle: breaking ? -0.5 : -1.5)
            }
            if let first = shown.first {
                peekTicket(first, offset: CGPoint(x: 24, y: breaking ? 64 : 92),
                           angle: breaking ? -1 : -5)
            }

            ZStack(alignment: .bottomLeading) {
                EventsStyle.envelopeBody.equatable()
                Canvas { context, size in
                    var flapFill = Path()
                    flapFill.move(to: .zero)
                    flapFill.addLine(to: CGPoint(x: size.width / 2, y: 86))
                    flapFill.addLine(to: CGPoint(x: size.width, y: 0))
                    flapFill.closeSubpath()
                    context.fill(flapFill, with: .color(EventsStyle.envelopeFlapFill))

                    var flapStroke = Path()
                    flapStroke.move(to: .zero)
                    flapStroke.addLine(to: CGPoint(x: size.width / 2, y: 86))
                    flapStroke.addLine(to: CGPoint(x: size.width, y: 0))
                    context.stroke(flapStroke, with: .color(EventsStyle.envelopeFlapStroke), lineWidth: 2)

                    var highlight = Path()
                    highlight.move(to: CGPoint(x: 1, y: 3))
                    highlight.addLine(to: CGPoint(x: size.width / 2, y: 88.5))
                    highlight.addLine(to: CGPoint(x: size.width - 1, y: 3))
                    context.stroke(highlight, with: .color(EventsStyle.envelopeFlapHighlight), lineWidth: 1)

                    var creases = Path()
                    creases.move(to: CGPoint(x: 0, y: size.height))
                    creases.addLine(to: CGPoint(x: 128, y: 74))
                    creases.move(to: CGPoint(x: size.width, y: size.height))
                    creases.addLine(to: CGPoint(x: 202, y: 74))
                    context.stroke(creases, with: .color(EventsStyle.envelopeCrease), lineWidth: 1.5)
                }
                Text(countLabel)
                    .publicText(EventsStyle.envelopeCaption)
                    .padding(.leading, 18)
                    .padding(.bottom, 14)
            }
            .frame(width: 330, height: 168)
            .clipShape(.rect(cornerRadius: 20))
            .offset(x: 12, y: breaking && !reduceMotion ? 210 : 152)
            .opacity(breaking ? 0 : 1)

            ZStack {
                EventsStyle.sealMedallion.equatable()
                Circle()
                    .strokeBorder(PublicColor.black.opacity(0.12), lineWidth: 1.5)
                    .frame(width: 56, height: 56)
                PolychromeGlyph()
                    .frame(width: 40, height: 40)
            }
            .frame(width: 68, height: 68)
            .background {
                if holdProgress > 0 {
                    Self.holdHalo.equatable().opacity(0.35 * (1 - holdProgress))
                    Self.fullHalo.equatable().opacity(0.7 * holdProgress)
                } else {
                    Self.restHalo.equatable().opacity(0.12)
                }
            }
            .rotationEffect(.degrees(breaking ? 22 : tremble))
            .scaleEffect(breaking && !reduceMotion ? 0.72 : (1 + holdProgress * 0.04))
            .offset(x: 143, y: breaking && !reduceMotion ? 264 : 204)
            .opacity(breaking ? 0 : 1)
        }
        .frame(width: 354, height: 324, alignment: .topLeading)
        .animation(reduceMotion ? PublicMotion.ceremonySealReducedFade : PublicMotion.ceremonySealBreak, value: breaking)
        .accessibilityHidden(true)
    }

    private static let restHalo = PublicSurface(shape: .capsule, paints: [], shadows: [.outer(0, 0, 20, 0, PublicColor.white)])
    private static let holdHalo = PublicSurface(shape: .capsule, paints: [], shadows: [.outer(0, 0, 36, 0, PublicColor.white)])
    private static let fullHalo = PublicSurface(shape: .capsule, paints: [], shadows: [.outer(0, 0, 60, 0, PublicColor.white)])

    private func peekTicket(_ ticket: EventsCeremony.Ticket, offset: CGPoint, angle: Double) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(ticket.code)
                .publicText(EventsStyle.ceremonyTicketPeekCode, color: EventsStyle.ticketInk)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Spacer(minLength: 4)
            Text(ticket.indexLabel)
                .publicText(EventsStyle.ceremonyTicketIndex, color: EventsStyle.ticketMuted)
        }
        .padding(.top, 9)
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
        .frame(width: 240, height: 132, alignment: .topLeading)
        .publicSurface(EventsStyle.peekTicket)
        .rotationEffect(.degrees(reduceMotion ? 0 : angle), anchor: .topLeading)
        .offset(x: offset.x, y: offset.y)
    }
}

struct EventsHoldToRedeemKey: View {
    let title: String
    @Binding var progress: Double
    var enabled = true
    var onCommit: () -> Void
    @State private var holding = false
    @State private var holdTask: Task<Void, Never>?
    @State private var tickCount = 0
    @State private var committedCount = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            PublicSurface.litKey().equatable()
            GeometryReader { box in
                Capsule()
                    .fill(PublicColor.onLit.opacity(0.08))
                    .frame(width: box.size.width * progress)
            }
            .clipShape(Capsule())
            HStack(spacing: 10) {
                holdRing
                Text(title)
                    .publicText(EventsStyle.bigKey, color: PublicColor.onLit)
                    .lineLimit(1)
            }
            .padding(.horizontal, 22)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 56)
        .contentShape(Capsule())
        .publicPressed(holding)
        .opacity(enabled ? 1 : 0.5)
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    guard enabled, !holding else { return }
                    startHold()
                }
                .onEnded { _ in
                    cancelHold()
                }
        )
        .onDisappear { cancelHold() }
        .sensoryFeedback(PublicHaptics.selection, trigger: tickCount)
        .sensoryFeedback(PublicHaptics.ceremonySealBreak, trigger: committedCount)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityHint("Hold to start redeeming, or activate to redeem")
        .accessibilityAddTraits(.isButton)
        .disabled(!enabled)
        .accessibilityAction {
            guard enabled else { return }
            commit()
        }
    }

    private var holdRing: some View {
        ZStack {
            Circle()
                .stroke(PublicColor.onLit.opacity(0.2), lineWidth: 2.2)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(PublicColor.onLit, style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Circle()
                .fill(PublicColor.onLit)
                .frame(width: 6.4, height: 6.4)
        }
        .frame(width: 22, height: 22)
        .accessibilityHidden(true)
    }

    private func startHold() {
        holding = true
        holdTask?.cancel()
        let start = ContinuousClock.now
        let total = EventsCeremony.holdDuration
        holdTask = Task {
            var firedFirst = false
            var firedSecond = false
            while !Task.isCancelled {
                let components = (ContinuousClock.now - start).components
                let elapsed = Double(components.seconds) + Double(components.attoseconds) * 1e-18
                let fraction = min(max(elapsed / total, 0), 1)
                progress = fraction
                if !firedFirst, elapsed >= 0.2 {
                    firedFirst = true
                    tickCount += 1
                }
                if !firedSecond, elapsed >= 0.4 {
                    firedSecond = true
                    tickCount += 1
                }
                if fraction >= 1 {
                    holding = false
                    commit()
                    return
                }
                try? await Task.sleep(for: .milliseconds(16))
            }
        }
    }

    private func cancelHold() {
        holdTask?.cancel()
        holdTask = nil
        holding = false
        withAnimation(PublicMotion.unlessReduced(PublicMotion.ceremonyHoldReset, reduceMotion)) {
            progress = 0
        }
    }

    private func commit() {
        holdTask?.cancel()
        holdTask = nil
        holding = false
        committedCount += 1
        onCommit()
    }
}

struct EventsCeremonyTicketView: View {
    enum Appearance: Equatable {
        case lit
        case warming
        case waitingPeek
        case unlitMetal
    }

    let ticket: EventsCeremony.Ticket
    let appearance: Appearance
    let stampDate: String
    var animateStamp = false
    @State private var stamped = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var surface: PublicSurface {
        switch appearance {
        case .lit: EventsStyle.ticketLit
        case .warming: EventsStyle.ticketWarming
        case .waitingPeek: EventsStyle.ticketWaiting
        case .unlitMetal: EventsStyle.ticketUsed
        }
    }

    private var isUnlit: Bool { appearance == .unlitMetal }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if appearance == .waitingPeek {
                VStack(alignment: .leading, spacing: 4) {
                    Text(ticket.indexLabel)
                        .publicText(EventsStyle.ceremonyTicketIndex, color: EventsStyle.faint)
                }
                .padding(.vertical, 16)
                .padding(.horizontal, 18)
                .frame(width: 286, height: 164, alignment: .topLeading)
            } else {
                fullTicketBody
            }
        }
        .frame(width: 286, height: 164)
        .publicSurface(surface)
        .overlay(alignment: .topLeading) {
            if appearance != .waitingPeek {
                notches
            }
        }
        .overlay(alignment: .topLeading) {
            stampOverlay
        }
        .onAppear {
            if animateStamp {
                stamped = false
                withAnimation(reduceMotion ? PublicMotion.ceremonyReducedFade : PublicMotion.ceremonyStamp) {
                    stamped = true
                }
            } else {
                stamped = true
            }
        }
        .onChange(of: ticket.outcome) { _, outcome in
            guard outcome.isAccepted || outcome.isSkipped else { return }
            if reduceMotion {
                withAnimation(PublicMotion.ceremonyReducedFade) { stamped = true }
            } else {
                stamped = false
                withAnimation(PublicMotion.ceremonyStamp) { stamped = true }
            }
        }
    }

    private var fullTicketBody: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 3) {
                Text(ticket.kicker)
                    .publicText(EventsStyle.ceremonyTicketIndex,
                                color: isUnlit ? PublicColor.detail : EventsStyle.ticketMuted)
                    .lineLimit(1)
                Text(ticket.code)
                    .publicText(EventsStyle.ceremonyTicketCode,
                                color: isUnlit ? EventsStyle.ticketUsedCode : EventsStyle.ticketInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .padding(.bottom, 12)
                ForEach(Array(rewardLines.prefix(2).enumerated()), id: \.offset) { _, line in
                    Text(line)
                        .publicText(EventsStyle.ceremonyTicketReward,
                                    color: isUnlit ? EventsStyle.ticketUsedReward : EventsStyle.ticketReward)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 16)
            .padding(.leading, 18)
            .padding(.trailing, 8)
            .frame(maxWidth: .infinity, alignment: .leading)

            Canvas { context, size in
                var line = Path()
                line.move(to: CGPoint(x: 1, y: 14))
                line.addLine(to: CGPoint(x: 1, y: size.height - 14))
                let dashInk = isUnlit ? EventsStyle.ticketUsedReward : EventsStyle.ticketDash
                context.stroke(line, with: .color(dashInk),
                               style: StrokeStyle(lineWidth: 2, dash: [4, 4]))
            }
            .frame(width: 2)

            VStack(spacing: 4) {
                PolychromeGlyph()
                    .frame(width: 28, height: 28)
                    .saturation(isUnlit ? 0 : 1)
                    .opacity(isUnlit ? 0.45 : 1)
                Text("\(ticket.polychromes)")
                    .publicText(EventsStyle.ceremonyTicketStubCount,
                                color: isUnlit ? PublicColor.detail : EventsStyle.ticketInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .padding(.top, 18)
            .frame(width: 72)
            .frame(maxHeight: .infinity, alignment: .top)
        }
    }

    private var notches: some View {
        ZStack(alignment: .topLeading) {
            Circle()
                .fill(EventsStyle.ticketNotch)
                .frame(width: 18, height: 18)
                .offset(x: 205, y: -9)
            Circle()
                .fill(EventsStyle.ticketNotch)
                .frame(width: 18, height: 18)
                .offset(x: 205, y: 155)
        }
        .allowsHitTesting(false)
    }

    @ViewBuilder private var stampOverlay: some View {
        if case .accepted = ticket.outcome {
            let scale: CGFloat = stamped || reduceMotion ? 1.0 : 1.3
            let angle: Double = stamped || reduceMotion ? -14 : -24
            ZStack {
                Circle()
                    .strokeBorder(EventsStyle.stampGreen, lineWidth: 3)
                    .frame(width: 80, height: 80)
                Circle()
                    .strokeBorder(EventsStyle.stampGreenInner, lineWidth: 1.5)
                    .frame(width: 66, height: 66)
                VStack(spacing: 0) {
                    Text("MAIL")
                        .publicText(EventsStyle.ceremonyStampSub, color: EventsStyle.stampGreen)
                    Text("SENT")
                        .publicText(EventsStyle.ceremonyStampMain, color: EventsStyle.stampGreen)
                    Text(stampDate)
                        .publicText(EventsStyle.ceremonyStampSub, color: EventsStyle.stampGreen)
                }
            }
            .opacity(stamped ? 0.95 : 0)
            .scaleEffect(scale)
            .rotationEffect(.degrees(angle))
            .offset(x: 194, y: 74)
            .allowsHitTesting(false)
        } else if ticket.outcome.isSkipped {
            let (headline, subline) = skippedCopy(ticket.outcome)
            let scale: CGFloat = stamped || reduceMotion ? 1.0 : 1.25
            let angle: Double = stamped || reduceMotion ? -7 : -14
            VStack(spacing: 1) {
                Text(headline)
                    .publicText(EventsStyle.ceremonyUsedMain, color: EventsStyle.ticketUsedStamp)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(subline)
                    .publicText(EventsStyle.ceremonyStampSub, color: EventsStyle.ticketUsedStamp)
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .frame(width: 188, height: 48)
            .overlay {
                RoundedRectangle(cornerRadius: PublicRadius.lcd)
                    .strokeBorder(EventsStyle.ticketUsedStamp, lineWidth: 2.5)
            }
            .opacity(stamped ? 1 : 0)
            .scaleEffect(scale)
            .rotationEffect(.degrees(angle))
            .offset(x: 40, y: 98)
            .allowsHitTesting(false)
        }
    }

    private func skippedCopy(_ outcome: EventsCeremony.TicketOutcome) -> (String, String) {
        switch outcome {
        case .alreadyUsed: ("ALREADY USED", "ON THIS ACCOUNT")
        case .expired: ("EXPIRED", "CODE ENDED")
        case .invalid: ("INVALID", "CODE NOT FOUND")
        case .ineligible: ("NOT ELIGIBLE", "FOR THIS UID")
        default: ("SKIPPED", "NOT APPLIED")
        }
    }

    private var rewardLines: [String] {
        if ticket.rewards.isEmpty {
            return ["In-game Mail rewards"]
        }
        return ticket.rewards.map { reward in
            if let count = reward.count {
                return "\(reward.name) ×\(count.formatted(.number.locale(EventsFormat.locale)))"
            }
            return reward.name
        }
    }
}

struct EventsCeremonyBulbsView: View {
    let bulbs: [EventsCeremony.BulbState]

    var body: some View {
        let linkWidth: CGFloat = bulbs.count > 4 ? 10 : 20
        HStack(spacing: 0) {
            ForEach(Array(bulbs.enumerated()), id: \.offset) { index, bulb in
                if index > 0 {
                    Rectangle()
                        .fill(linkColor(previous: bulbs[index - 1], current: bulb))
                        .frame(width: linkWidth, height: 2)
                }
                bulbDot(bulb)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(bulbs.count { $0 == .lit }) of \(bulbs.count) codes accepted")
    }

    private func linkColor(previous: EventsCeremony.BulbState, current: EventsCeremony.BulbState) -> Color {
        if previous == .lit, current == .lit || current == .arming {
            return PublicColor.lampGreenDim
        }
        if previous == .lit, current == .skipped {
            return EventsStyle.bulbSkippedLink
        }
        return PublicColor.unlit
    }

    private func bulbDot(_ state: EventsCeremony.BulbState) -> some View {
        let surface: PublicSurface = switch state {
        case .lit:
            PublicSurface(shape: .capsule, paints: [.solid(PublicColor.lampGreen)],
                          shadows: [.inset(0, 1, 0, 0, 0xFFFFFF80), .outer(0, 0, 0, 2, 0x1C1D20FF),
                                    .outer(0, 0, 8, 0, 0x39D3538C)])
        case .arming:
            PublicSurface(shape: .capsule, paints: [.solid(EventsStyle.bulbArming)],
                          shadows: [.inset(0, 1, 0, 0, 0xFFFFFF80), .outer(0, 0, 0, 2, 0x1C1D20FF),
                                    .outer(0, 0, 8, 0, 0xFFFFFF40)])
        case .skipped:
            PublicSurface(shape: .capsule, paints: [.solid(EventsStyle.bulbSkipped)],
                          shadows: [.inset(0, 1, 0, 0, 0xFFFFFF33), .outer(0, 0, 0, 2, 0x1C1D20FF)])
        case .unlit:
            PublicSurface(shape: .capsule, paints: [.solid(PublicColor.unlit)],
                          shadows: [.inset(0, 1, 0, 0, 0xFFFFFF1A), .outer(0, 0, 0, 2, 0x1C1D20FF)])
        }
        return surface.equatable()
            .frame(width: 12, height: 12)
            .animation(PublicMotion.light, value: state)
    }
}

struct EventsCooldownLCD: View {
    let kicker: String
    let valueText: String
    let unitSuffix: String?
    let remainingFraction: Double
    let footnote: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let cellCount = 11

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(kicker)
                        .fixedPublicFont(.lcd(10, .medium))
                        .tracking(1.2)
                        .foregroundStyle(PublicColor.lcdInk.opacity(0.7))
                        .publicGlow(EventsStyle.lcdCellGlow, radius: 3)
                        .lineLimit(1)
                    HStack(alignment: .lastTextBaseline, spacing: 3) {
                        EventsDotMatrixLCD(text: valueText)
                            .frame(height: 44)
                        if let unitSuffix {
                            Text(unitSuffix)
                                .fixedPublicFont(.lcd(12, .medium))
                                .foregroundStyle(PublicColor.lcdInk.opacity(0.7))
                                .publicGlow(EventsStyle.lcdCellGlow, radius: 3)
                        }
                    }
                }
                .frame(width: 108, alignment: .leading)

                drainBar
            }
            .padding(.horizontal, 18)
            .frame(maxWidth: .infinity)
            .frame(height: 92)
            .publicSurface(EventsStyle.cooldownBay)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(kicker.lowercased()), \(valueText)\(unitSuffix.map { " \($0.lowercased())" } ?? "")")

            if let footnote {
                Text(footnote)
                    .publicText(EventsStyle.note)
                    .multilineTextAlignment(.center)
            }
        }
    }

    private var drainBar: some View {
        let clamped = min(max(remainingFraction, 0), 1)
        let exact = clamped * Double(cellCount)
        let full = min(cellCount, Int(exact.rounded(.down)))
        let half = !reduceMotion && full < cellCount && (exact - Double(full)) >= 0.15
        return HStack(spacing: 3) {
            ForEach(0..<cellCount, id: \.self) { index in
                Group {
                    if index < full {
                        EventsStyle.lcdCellFull
                    } else if half && index == full {
                        EventsStyle.lcdCellHalf
                    } else {
                        EventsStyle.lcdCellEmpty
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 30)
                .clipShape(.rect(cornerRadius: 3))
            }
        }
    }
}

struct EventsDotMatrixLCD: View, Equatable {
    let text: String

    private static let glyphs: [Character: [UInt8]] = [
        "0": [0b01110, 0b10001, 0b10011, 0b10101, 0b11001, 0b10001, 0b01110],
        "1": [0b00100, 0b01100, 0b00100, 0b00100, 0b00100, 0b00100, 0b01110],
        "2": [0b01110, 0b10001, 0b00001, 0b00110, 0b01000, 0b10000, 0b11111],
        "3": [0b01110, 0b10001, 0b00001, 0b00110, 0b00001, 0b10001, 0b01110],
        "4": [0b00010, 0b00110, 0b01010, 0b10010, 0b11111, 0b00010, 0b00010],
        "5": [0b11111, 0b10000, 0b11110, 0b00001, 0b00001, 0b10001, 0b01110],
        "6": [0b00110, 0b01000, 0b10000, 0b11110, 0b10001, 0b10001, 0b01110],
        "7": [0b11111, 0b00001, 0b00010, 0b00100, 0b01000, 0b01000, 0b01000],
        "8": [0b01110, 0b10001, 0b10001, 0b01110, 0b10001, 0b10001, 0b01110],
        "9": [0b01110, 0b10001, 0b10001, 0b01111, 0b00001, 0b00010, 0b01100],
        "/": [0b00001, 0b00010, 0b00010, 0b00100, 0b01000, 0b01000, 0b10000],
    ]

    var body: some View {
        let chars = Array(text)
        let dot: CGFloat = 4.6
        let step: CGFloat = 6.0
        let charGap: CGFloat = 6.0
        let totalWidth: CGFloat = chars.enumerated().reduce(0) { acc, item in
            let w: CGFloat = item.element == "." ? step * 1.4 : step * 5
            return acc + w + (item.offset > 0 ? charGap : 0)
        }
        Canvas { context, size in
            let yOrigin = (size.height - step * 7) / 2
            var cursor: CGFloat = 0
            var path = Path()
            for (index, ch) in chars.enumerated() {
                if index > 0 { cursor += charGap }
                if ch == "." {
                    let dotSize = dot * 1.35
                    let rect = CGRect(x: cursor + (step * 1.4 - dotSize) / 2,
                                      y: yOrigin + step * 5.8,
                                      width: dotSize, height: dotSize)
                    path.addEllipse(in: rect)
                    cursor += step * 1.4
                    continue
                }
                if let rows = Self.glyphs[ch] {
                    for (rowIndex, bits) in rows.enumerated() {
                        for col in 0..<5 {
                            if (bits & (1 << (4 - col))) != 0 {
                                let rect = CGRect(x: cursor + CGFloat(col) * step,
                                                  y: yOrigin + CGFloat(rowIndex) * step,
                                                  width: dot, height: dot)
                                path.addRoundedRect(in: rect, cornerSize: CGSize(width: 1.4, height: 1.4))
                            }
                        }
                    }
                }
                cursor += step * 5
            }
            var glowing = context
            glowing.addFilter(.shadow(color: EventsStyle.lcdNumeralGlow, radius: 5))
            glowing.fill(path, with: .color(PublicColor.lcdInk))
        }
        .frame(width: max(20, totalWidth), height: 44)
        .accessibilityHidden(true)
    }
}

struct EventsKeepsakeShareCard: View {
    static let width: CGFloat = 370

    let afterglow: EventsCeremony.AfterglowState
    let stampDate: String
    let stickerImage: Image?

    var body: some View {
        VStack(spacing: 18) {
            HStack {
                BrushWordmark(.events).frame(height: 22)
                Spacer()
                Text("MAIL SENT · \(stampDate)")
                    .publicText(EventsStyle.ceremonyTicketIndex, color: PublicColor.muted)
            }
            VStack(spacing: 2) {
                HStack(spacing: 10) {
                    PolychromeGlyph().frame(width: 40, height: 40)
                    Text(afterglow.totalPolychromes.formatted(.number.locale(EventsFormat.locale)))
                        .publicText(EventsStyle.ceremonyTallyAfterglow)
                        .publicGlow(PublicColor.white.opacity(0.15), radius: 16)
                }
                Text("Polychromes sent to your in-game Mail")
                    .publicText(PublicTextStyle(14, color: PublicColor.figureDim))
                Text("\(Text("≈\(afterglow.formattedPulls) pulls").foregroundStyle(PublicColor.text).fontWeight(.semibold))  at 160 each")
                    .publicText(EventsStyle.ceremonyPullsUnit)
                    .padding(.top, 4)
            }
            ZStack(alignment: .topLeading) {
                let shown = Array(afterglow.tickets.prefix(3))
                if shown.count >= 2 {
                    EventsCeremonyTicketView(ticket: shown[1], appearance: .lit, stampDate: stampDate)
                        .rotationEffect(.degrees(-7), anchor: .topLeading)
                        .offset(x: 6, y: 24)
                }
                if shown.count >= 3 {
                    EventsCeremonyTicketView(ticket: shown[2], appearance: .lit, stampDate: stampDate)
                        .rotationEffect(.degrees(6), anchor: .topLeading)
                        .offset(x: 42, y: 28)
                }
                if let first = shown.first {
                    EventsCeremonyTicketView(ticket: first, appearance: .lit, stampDate: stampDate)
                        .rotationEffect(.degrees(-1), anchor: .topLeading)
                        .offset(x: 24, y: 48)
                }
                if let stickerImage {
                    stickerImage
                        .resizable()
                        .scaledToFit()
                        .frame(width: 82, height: 82)
                        .shadow(color: PublicColor.black.opacity(0.7), radius: 8, y: 8)
                        .offset(x: 244, y: -6)
                }
            }
            .frame(width: 334, height: 224, alignment: .topLeading)

            if !afterglow.bonusItems.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("ALSO IN MAIL")
                        .publicText(EventsStyle.nextUpKicker)
                        .padding(.bottom, 2)
                    ForEach(afterglow.bonusItems) { item in
                        HStack {
                            Text(item.name).publicText(EventsStyle.ceremonyBonusName)
                            Spacer(minLength: 8)
                            if let count = item.count {
                                Text(count.formatted(.number.locale(EventsFormat.locale)))
                                    .publicText(EventsStyle.ceremonyBonusCount)
                            }
                        }
                    }
                }
                .padding(.horizontal, 4)
            }
        }
        .padding(18)
        .frame(width: Self.width)
        .background {
            PublicSurface(shape: .rounded(28), paints: [PublicSurface.sheetGround],
                          shadows: [.inset(0, 1, 0, 0, 0xFFFFFF26), .inset(0, 0, 0, 1, 0xFFFFFF14)])
        }
        .clipShape(.rect(cornerRadius: 28))
    }
}
