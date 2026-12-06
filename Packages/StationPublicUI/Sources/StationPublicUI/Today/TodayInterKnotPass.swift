import StationCore
import StationDesignKit
import SwiftUI
#if os(iOS)
import UIKit
#endif

nonisolated struct TodayPassSnapGeometry: Sendable {
    static let armDistance: CGFloat = 32
    static let flickVelocity: CGFloat = 300
    static let rubberFactor: CGFloat = 0.55
    static let stretchLimit: CGFloat = 48
    static let travel: CGFloat = 280

    static func acceptsPeekPull(_ translation: CGSize) -> Bool {
        translation.height > abs(translation.width)
    }

    static func rubber(_ overshoot: CGFloat) -> CGFloat {
        guard overshoot > 0 else { return 0 }
        return (1 - 1 / (overshoot * rubberFactor / stretchLimit + 1)) * stretchLimit
    }

    static func pullOffset(_ translation: CGFloat) -> CGFloat {
        guard translation > 0 else { return 0 }
        if translation <= armDistance { return translation }
        return armDistance + rubber(translation - armDistance)
    }

    static func tuckOffset(_ translation: CGFloat) -> CGFloat {
        if translation >= 0 { return rubber(translation) * 0.35 }
        let pushUp = -translation
        if pushUp <= armDistance { return -pushUp }
        return -(armDistance + rubber(pushUp - armDistance))
    }

    static func isArmed(pull: CGFloat) -> Bool {
        pull >= armDistance
    }

    static func shouldOpen(pull: CGFloat, velocity: CGFloat) -> Bool {
        pull >= armDistance || (pull > 0 && velocity > flickVelocity)
    }

    static func shouldTuck(pushUp: CGFloat, velocity: CGFloat) -> Bool {
        pushUp >= armDistance || (pushUp > 0 && velocity > flickVelocity)
    }

    static func settleMidFlight(progress: CGFloat, velocity: CGFloat) -> TodayPassTicket.Presentation {
        if velocity > flickVelocity { return .expanded }
        if velocity < -flickVelocity { return .peek }
        return progress >= 0.5 ? .expanded : .peek
    }

    static func unitVelocity(velocity: CGFloat, from: CGFloat, to: CGFloat) -> Double {
        let distance = (to - from) * travel
        guard abs(distance) > 1 else { return 0 }
        let ratio = Double(velocity / distance)
        return min(max(0, ratio), 20)
    }
}

#if os(iOS)
private struct TodayPassPeekPull: UIGestureRecognizerRepresentable {
    let changed: (CGFloat) -> Void
    let ended: (CGFloat, CGFloat) -> Void
    let cancelled: () -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Relay { Relay() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Relay.act(_:)))
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        updateUIGestureRecognizer(pan, context: context)
        return pan
    }

    func updateUIGestureRecognizer(_ pan: UIPanGestureRecognizer, context: Context) {
        context.coordinator.changed = changed
        context.coordinator.ended = ended
        context.coordinator.cancelled = cancelled
    }

    final class Relay: NSObject, UIGestureRecognizerDelegate {
        var changed: (CGFloat) -> Void = { _ in }
        var ended: (CGFloat, CGFloat) -> Void = { _, _ in }
        var cancelled: () -> Void = {}

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
            let translation = pan.translation(in: nil)
            let direction = translation == .zero ? pan.velocity(in: nil) : translation
            return TodayPassSnapGeometry.acceptsPeekPull(CGSize(width: direction.x, height: direction.y))
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            other === (other.view as? UIScrollView)?.panGestureRecognizer
        }

        @objc func act(_ pan: UIPanGestureRecognizer) {
            let dy = pan.translation(in: nil).y
            switch pan.state {
            case .began, .changed: changed(dy)
            case .ended: ended(dy, pan.velocity(in: nil).y)
            case .cancelled: cancelled()
            default: break
            }
        }
    }
}
#endif

nonisolated struct TodayPassFlight: Sendable {
    let from: CGFloat
    let to: CGFloat
    let unitVelocity: Double
    let start: ContinuousClock.Instant

    func progress(at now: ContinuousClock.Instant) -> CGFloat {
        let spring = PublicMotion.passSnapSpring
        let elapsed = elapsedSeconds(at: now)
        guard elapsed < spring.settlingDuration else { return to }
        let fraction = spring.value(target: 1.0, initialVelocity: unitVelocity, time: elapsed)
        return from + (to - from) * CGFloat(fraction)
    }

    func isSettled(at now: ContinuousClock.Instant) -> Bool {
        elapsedSeconds(at: now) >= PublicMotion.passSnapSpring.settlingDuration
    }

    private func elapsedSeconds(at now: ContinuousClock.Instant) -> TimeInterval {
        let components = (now - start).components
        return Double(components.seconds) + Double(components.attoseconds) * 1e-18
    }
}

struct TodayPassTicket {
    static let rates = PatchIncomeCalculator.Rates()

    nonisolated enum Presentation: Equatable, Sendable {
        case peek
        case expanded

        var toggled: Self { self == .peek ? .expanded : .peek }
        var sealSize: OLEDChromaSeal.PassSize { self == .peek ? .peek : .ticket }
    }

    let daysLeft: Int
    let expiresAt: Date
    let claimedToday: Bool?
    let polychromesRemaining: Int
    let nextResetAt: Date
    let monthNumber: Int
    let monthName: String

    init(snapshot: TodaySnapshot, expiresAt: Date, daysLeft: Int, in inputs: PublicInputs) {
        let card = snapshot.memberCard
        self.daysLeft = daysLeft
        self.expiresAt = expiresAt
        claimedToday = TodayFormat.memberCardClaim(snapshot, in: inputs)
        polychromesRemaining = daysLeft == card.daysRemaining
            ? card.polychromesRemaining : daysLeft * Self.rates.membershipPolychromesPerDay
        nextResetAt = inputs.clock.nextDailyReset(after: inputs.now)
        let gameDay = inputs.clock.day(containing: inputs.now)
        monthNumber = gameDay.month
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_US")
        monthName = calendar.monthSymbols[max(0, min(11, gameDay.month - 1))].uppercased()
    }

    var remainingInBlock: Int { (daysLeft - 1) % Self.rates.membershipDays + 1 }

    var couponCount: Int { min(daysLeft, Self.rates.membershipDays) }

    func seal(for presentation: Presentation) -> OLEDChromaSeal.Variant {
        .dailyPass(presentation.sealSize, claimed: claimedToday == true)
    }
}

struct TodayInterKnotPass: View {
    let ticket: TodayPassTicket
    let tucked: Bool
    @Environment(PublicNavigation.self) private var navigation
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var presentation = TodayPassTicket.Presentation.peek
    @State private var progress: CGFloat = 0
    @State private var heldProgress: CGFloat?
    @State private var dragOffset: CGFloat = 0
    @State private var dragStart: CGFloat?
    @State private var armedThisDrag = false
    @State private var armHapticCount = 0
    @State private var openHapticCount = 0
    @State private var tuckHapticCount = 0
    @State private var flight: TodayPassFlight?
    @State private var appliedRoutePass = false

    private var shownProgress: CGFloat { heldProgress ?? progress }

    var body: some View {
        Group {
            switch presentation {
            case .peek:
                peek
                    .offset(y: reduceMotion ? 0 : dragOffset)
                    .contentShape(.rect(cornerRadius: 16))
                    .onTapGesture {
                        settle(to: .expanded, velocity: 0, emitHaptic: true)
                    }
                    .gesture(peekDrag)
                    .transition(.opacity)
            case .expanded:
                expanded
                    .offset(y: reduceMotion ? 0 : dragOffset)
                    .transition(reduceMotion ? .opacity : .asymmetric(
                        insertion: .move(edge: .top).combined(with: .opacity),
                        removal: .move(edge: .top).combined(with: .opacity)
                    ))
            }
        }
        .sensoryFeedback(PublicHaptics.selection, trigger: armHapticCount)
        .sensoryFeedback(PublicHaptics.passOpen, trigger: openHapticCount)
        .sensoryFeedback(PublicHaptics.passTuck, trigger: tuckHapticCount)
        .onAppear { applyRouteExtraIfNeeded() }
        .onChange(of: navigation.extras(of: .today)) { _, _ in applyRouteExtraIfNeeded() }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("today.interKnotPass")
        .accessibilityLabel("Inter-Knot Pass")
        .accessibilityValue(accessibilityValue)
        .accessibilityHint(presentation == .peek ? "Expands the pass" : "Collapses the pass")
        .accessibilityAction {
            settle(to: presentation.toggled, velocity: 0, emitHaptic: true)
        }
    }

    private func applyRouteExtraIfNeeded() {
        #if DEBUG
        guard !appliedRoutePass else { return }
        if navigation.extras(of: .today)["pass"] == "expanded" {
            appliedRoutePass = true
            presentation = .expanded
            progress = 1
        }
        #endif
    }

    #if os(iOS)
    private var peekDrag: some UIGestureRecognizerRepresentable {
        TodayPassPeekPull(changed: updatePeekPull, ended: finishPeekPull, cancelled: cancelPeekPull)
    }
    #else
    private var peekDrag: some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .local)
            .onChanged { updatePeekPull($0.translation.height) }
            .onEnded { finishPeekPull($0.translation.height, $0.velocity.height) }
    }
    #endif

    private func updatePeekPull(_ dy: CGFloat) {
        let start = beginOrContinueCatch()
        if start <= 0.01 {
            let offset = TodayPassSnapGeometry.pullOffset(dy)
            withAnimation(PublicMotion.takeOver) {
                dragOffset = offset
                heldProgress = offset / TodayPassSnapGeometry.travel
            }
            if !armedThisDrag && TodayPassSnapGeometry.isArmed(pull: dy) {
                armedThisDrag = true
                armHapticCount += 1
            }
        } else {
            let next = min(1.15, max(-0.15, start + dy / TodayPassSnapGeometry.travel))
            withAnimation(PublicMotion.takeOver) {
                heldProgress = next
                dragOffset = next * TodayPassSnapGeometry.travel
            }
        }
    }

    private func finishPeekPull(_ dy: CGFloat, _ vy: CGFloat) {
        let start = dragStart ?? progress
        let current = heldProgress ?? progress
        dragStart = nil
        armedThisDrag = false
        if start <= 0.01 {
            let opens = TodayPassSnapGeometry.shouldOpen(pull: dy, velocity: vy)
            settle(to: opens ? .expanded : .peek, velocity: vy, emitHaptic: opens)
        } else {
            let target = TodayPassSnapGeometry.settleMidFlight(progress: current, velocity: vy)
            settle(to: target, velocity: vy, emitHaptic: target != presentation)
        }
    }

    private func cancelPeekPull() {
        dragStart = nil
        armedThisDrag = false
        settle(to: .peek, velocity: 0, emitHaptic: false)
    }

    private var tuckDrag: some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .local)
            .onChanged { value in
                let start = beginOrContinueCatch()
                let dy = value.translation.height
                if start >= 0.99 {
                    let offset = TodayPassSnapGeometry.tuckOffset(dy)
                    withAnimation(PublicMotion.takeOver) {
                        dragOffset = offset
                        heldProgress = max(0, 1 + offset / TodayPassSnapGeometry.travel)
                    }
                } else {
                    let next = min(1.15, max(-0.15, start + dy / TodayPassSnapGeometry.travel))
                    withAnimation(PublicMotion.takeOver) {
                        heldProgress = next
                        dragOffset = (next - 1) * TodayPassSnapGeometry.travel
                    }
                }
            }
            .onEnded { value in
                let start = dragStart ?? progress
                let current = heldProgress ?? progress
                dragStart = nil
                armedThisDrag = false
                let vy = value.velocity.height
                if start >= 0.99 {
                    let tucks = TodayPassSnapGeometry.shouldTuck(pushUp: -value.translation.height, velocity: -vy)
                    settle(to: tucks ? .peek : .expanded, velocity: vy, emitHaptic: tucks)
                } else {
                    let target = TodayPassSnapGeometry.settleMidFlight(progress: current, velocity: vy)
                    settle(to: target, velocity: vy, emitHaptic: target != presentation)
                }
            }
    }

    private func beginOrContinueCatch() -> CGFloat {
        if let dragStart { return dragStart }
        let caught: CGFloat
        if let active = flight, !active.isSettled(at: .now) {
            caught = active.progress(at: .now)
        } else {
            caught = progress
        }
        flight = nil
        dragStart = caught
        withAnimation(PublicMotion.takeOver) {
            heldProgress = caught
            progress = caught
        }
        return caught
    }

    private func settle(to target: TodayPassTicket.Presentation, velocity: CGFloat, emitHaptic: Bool) {
        let from = heldProgress ?? flight?.progress(at: .now) ?? progress
        let to: CGFloat = target == .expanded ? 1 : 0
        let unitVelocity = TodayPassSnapGeometry.unitVelocity(velocity: velocity, from: from, to: to)
        let animation = PublicMotion.passSnap(initialVelocity: unitVelocity, reduceMotion: reduceMotion)
        flight = reduceMotion ? nil : TodayPassFlight(from: from, to: to, unitVelocity: unitVelocity, start: .now)
        withAnimation(animation) {
            presentation = target
            progress = to
            heldProgress = nil
            dragOffset = 0
        }
        guard emitHaptic else { return }
        switch target {
        case .expanded: openHapticCount += 1
        case .peek: tuckHapticCount += 1
        }
    }

    private var accessibilityValue: String {
        let days = "\(ticket.daysLeft) \(ticket.daysLeft == 1 ? "day" : "days") left"
        let claim = switch ticket.claimedToday {
        case true?: "Claimed today"
        case false?: "Unclaimed today"
        case nil: "Today's claim status unavailable"
        }
        let detail = presentation == .expanded
            ? ", expanded, ends \(TodayFormat().weekdayMonthDay(ticket.expiresAt)), \(ticket.polychromesRemaining) Polychromes to come"
            : ", collapsed"
        return "\(days), \(claim)\(detail)"
    }

    private var peek: some View {
        let overlap: CGFloat = tucked ? 20 : 0
        let topRadius: CGFloat = tucked ? 0 : 16
        let shape = UnevenRoundedRectangle(topLeadingRadius: topRadius, bottomLeadingRadius: 16,
                                           bottomTrailingRadius: 16, topTrailingRadius: topRadius)
        return HStack(spacing: 7) {
            FourPointStar()
                .fill(PublicColor.white)
                .frame(width: 11, height: 11)
            daysLeft
            Spacer(minLength: 4)
            OLEDChromaSeal(ticket.seal(for: .peek))
        }
        .padding(.horizontal, 12)
        .frame(height: 56)
        .overlay(alignment: .bottom) {
            Capsule()
                .fill(PublicColor.white.opacity(0.55))
                .frame(width: 32, height: 4)
                .background { Capsule().fill(PublicColor.passShadowTint.opacity(0.275)).offset(y: 1) }
                .padding(.bottom, 5)
        }
        .overlay(alignment: .top) {
            LinearGradient(colors: [PublicColor.passShadowTint.opacity(0.65), .clear],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: 16)
                .overlay(alignment: .top) {
                    perforation(color: PublicColor.white.opacity(0.42))
                        .padding(.horizontal, 12)
                        .padding(.top, 5)
                }
                .allowsHitTesting(false)
        }
        .padding(.top, overlap)
        .background { Self.printedInk }
        .clipShape(shape)
        .publicCastShadow(PublicColor.black.opacity(0.7), radius: 9, y: 5,
                          shape: tucked ? .corners(0, 0, 16, 16) : .continuous(16))
        .padding(.horizontal, 12)
        .padding(.top, -overlap)
    }

    private var expanded: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack {
                RadialGradient(
                    stops: [
                        .init(color: PublicColor.passHalo.opacity(0.22), location: 0),
                        .init(color: PublicColor.passHalo.opacity(0.08), location: 0.48),
                        .init(color: .clear, location: 0.74),
                    ],
                    center: .center,
                    startRadius: 0,
                    endRadius: 200
                )
                .padding(.horizontal, -16)
                .padding(.vertical, -12)
                .allowsHitTesting(false)

                printedCard
            }
            .contentShape(.rect(cornerRadius: PublicRadius.tile))
            .gesture(tuckDrag)

            tuckLip

            statusRow
                .padding(.horizontal, 4)

            couponsSection
                .padding(.horizontal, 4)
                .padding(.top, 12)
        }
        .padding(.top, tucked ? 12 : 0)
    }

    private var printedCard: some View {
        ZStack(alignment: .bottomTrailing) {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 7) {
                        FourPointStar()
                            .fill(PublicColor.white)
                            .frame(width: 10, height: 10)
                        daysLeft
                    }
                    .padding(.horizontal, 11)
                    .frame(height: 26)
                    .background(PublicColor.ground.opacity(0.78), in: Capsule())

                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(ticket.monthNumber)")
                            .publicText(PublicTextStyle(40, .black, expanded: true, tabular: true,
                                                        italic: true, color: PublicColor.passYellow, maxScale: 1.15))
                            .publicGlow(PublicColor.passShadowTint.opacity(0.8), radius: 0, x: 2, y: 2)
                        Text(ticket.monthName)
                            .publicText(PublicTextStyle(15, .black, expanded: true, tracking: 0.04,
                                                        italic: true, color: PublicColor.passYellow, maxScale: 1.15))
                            .publicGlow(PublicColor.passShadowTint.opacity(0.8), radius: 0, x: 1, y: 1)
                    }
                    .padding(.leading, 4)
                    .padding(.bottom, 6)
                }
                .padding(EdgeInsets(top: 14, leading: 16, bottom: 10, trailing: 16))
                .frame(maxWidth: .infinity, alignment: .leading)
                .background { Self.printedInk }

                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("INTER-KNOT · ENDS")
                            .publicText(PublicTextStyle(10, .bold, tracking: 0.18, color: PublicColor.passStubMuted))
                        Text(TodayFormat().weekdayMonthDay(ticket.expiresAt).uppercased())
                            .publicText(PublicTextStyle(19, .heavy, expanded: true, color: PublicColor.passStubInk, maxScale: 1.2))
                    }
                    HStack {
                        Text("INTER-KNOT · THE PROXY NETWORK")
                            .publicText(PublicTextStyle(9, .bold, tracking: 0.08, color: PublicColor.passStubInk))
                        Spacer(minLength: 4)
                        Text("II.A.S.")
                            .publicText(PublicTextStyle(9, .heavy, expanded: true, color: PublicColor.passStubInk))
                    }
                }
                .padding(EdgeInsets(top: 14, leading: 18, bottom: 12, trailing: 18))
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(PublicColor.passStubPaper)
                .overlay(alignment: .top) {
                    perforation(color: PublicColor.passStubInk.opacity(0.5))
                }
            }
            .clipShape(.rect(cornerRadius: PublicRadius.tile))
            .publicCastShadow(PublicColor.black.opacity(0.9), radius: 14, y: 10, shape: .continuous(PublicRadius.tile))

            OLEDChromaSeal(ticket.seal(for: .expanded))
                .rotationEffect(.degrees(-8))
                .padding(.trailing, 20)
                .padding(.bottom, 34)
        }
    }

    private var tuckLip: some View {
        Button {
            settle(to: .peek, velocity: 0, emitHaptic: true)
        } label: {
            PublicSurface(shape: .rounded(3),
                          paints: [.vertical([(0x2A2C30FF, 0), (0x3A3D42FF, 1)])],
                          shadows: [.inset(0, 1, 1, 0, 0x000000B3), .outer(0, 1, 0, 0, 0xFFFFFF14)])
                .equatable()
                .frame(width: 40, height: 5)
                .padding(.top, 10)
                .padding(.bottom, 16)
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .gesture(tuckDrag)
        .accessibilityLabel("Collapse Inter-Knot Pass")
    }

    private var statusRow: some View {
        let resetTime = TodayFormat().time(ticket.nextResetAt)
        return HStack(spacing: 8) {
            switch ticket.claimedToday {
            case true?:
                HStack(spacing: 8) {
                    OLEDChromaSeal(.claimedCheck)
                    Text("Claimed today")
                        .publicText(PublicTextStyle(16, .semibold, maxScale: 1.2))
                }
                Spacer(minLength: 8)
                Text("Next +90 at \(Text(resetTime).foregroundStyle(PublicColor.text).fontWeight(.semibold))")
                    .publicText(PublicTextStyle(14, tabular: true, color: PublicColor.detail, maxScale: 1.2))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            case false?:
                HStack(spacing: 8) {
                    Circle()
                        .fill(PublicColor.passAmber)
                        .frame(width: 9, height: 9)
                        .publicCastShadow(PublicColor.passAmber.opacity(0.6), radius: 5, shape: .capsule)
                        .frame(width: 20, height: 20)
                    Text("+90 waiting in game")
                        .publicText(PublicTextStyle(16, .semibold, maxScale: 1.2))
                }
                Spacer(minLength: 8)
                Text("Log in before \(Text(resetTime).foregroundStyle(PublicColor.passAmber).fontWeight(.semibold))")
                    .publicText(PublicTextStyle(14, tabular: true, color: PublicColor.detail, maxScale: 1.2))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            case nil:
                HStack(spacing: 8) {
                    Circle()
                        .fill(PublicColor.muted)
                        .frame(width: 8, height: 8)
                        .frame(width: 20, height: 20)
                    Text("Today's claim unverified")
                        .publicText(PublicTextStyle(15, .semibold, color: PublicColor.detail, maxScale: 1.2))
                }
                Spacer(minLength: 8)
                Text("Resets \(resetTime)")
                    .publicText(PublicTextStyle(14, tabular: true, color: PublicColor.muted, maxScale: 1.2))
                    .lineLimit(1)
            }
        }
    }

    private var couponsSection: some View {
        let unclaimed = ticket.claimedToday == false
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 3) {
                ForEach(0..<ticket.couponCount, id: \.self) { index in
                    if unclaimed && index == 0 {
                        PublicSurface(shape: .rounded(3),
                                      paints: [.vertical([(0xFFD27AFF, 0), (0xFFC24AFF, 0.45), (0xD98300FF, 1)])],
                                      shadows: [.inset(0, 1, 0, 0, 0xFFFFFFB3), .outer(0, 0, 0, 1, 0x000000FF),
                                                .outer(0, 0, 10, 0, 0xFFB02E66)])
                            .equatable()
                            .frame(maxWidth: .infinity)
                            .frame(height: 18)
                    } else {
                        PublicSurface(shape: .rounded(3),
                                      paints: [.vertical([(0x474B52FF, 0), (0x33363BFF, 1)])],
                                      shadows: [.inset(0, 1, 0, 0, 0xFFFFFF2E), .outer(0, 0, 0, 1, 0x000000FF)])
                            .equatable()
                            .frame(maxWidth: .infinity)
                            .frame(height: 18)
                    }
                }
            }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    PublicFigure(TodayFormat.number(ticket.polychromesRemaining),
                                 style: PublicTextStyle(15, .bold, expanded: true, tabular: true, maxScale: 1.25))
                    Text("to come")
                        .publicText(PublicTextStyle(14, color: PublicColor.detail, maxScale: 1.2))
                }
                Spacer(minLength: 0)
                Text("\(ticket.daysLeft) × \(TodayPassTicket.rates.membershipPolychromesPerDay)")
                    .publicText(PublicTextStyle(13, tabular: true, color: PublicColor.muted, maxScale: 1.2))
            }
        }
    }

    private var daysLeft: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text("\(ticket.daysLeft)")
                .publicText(PublicTextStyle(15, .heavy, expanded: true, tabular: true,
                                            color: PublicColor.passYellow, maxScale: 1.25))
            Text(ticket.daysLeft == 1 ? "DAY LEFT" : "DAYS LEFT")
                .publicText(PublicTextStyle(13, .heavy, expanded: true, tracking: 0.06, maxScale: 1.25))
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }

    private func perforation(color: Color) -> some View {
        Canvas { context, size in
            let line = Path { path in
                path.move(to: CGPoint(x: 1, y: size.height / 2))
                path.addLine(to: CGPoint(x: size.width - 1, y: size.height / 2))
            }
            context.stroke(line, with: .color(color),
                           style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [0.5, 6]))
        }
        .frame(height: 3)
    }

    private static let printedInk = PublicSurface(shape: .rounded(0), paints: [
        .solid(PublicColor.passPurple),
        .stripes(angle: 60, color: PublicColor.white.opacity(0.09), from: 0, to: 0.34, period: 38),
    ])
}

nonisolated private struct FourPointStar: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height
        let cx = rect.midX, cy = rect.midY
        return Path { path in
            path.move(to: CGPoint(x: cx, y: rect.minY))
            path.addCurve(to: CGPoint(x: rect.maxX, y: cy),
                          control1: CGPoint(x: cx + w * 0.05, y: cy - h * 0.2),
                          control2: CGPoint(x: cx + w * 0.2, y: cy - h * 0.05))
            path.addCurve(to: CGPoint(x: cx, y: rect.maxY),
                          control1: CGPoint(x: cx + w * 0.2, y: cy + h * 0.05),
                          control2: CGPoint(x: cx + w * 0.05, y: cy + h * 0.2))
            path.addCurve(to: CGPoint(x: rect.minX, y: cy),
                          control1: CGPoint(x: cx - w * 0.05, y: cy + h * 0.2),
                          control2: CGPoint(x: cx - w * 0.2, y: cy + h * 0.05))
            path.addCurve(to: CGPoint(x: cx, y: rect.minY),
                          control1: CGPoint(x: cx - w * 0.2, y: cy - h * 0.05),
                          control2: CGPoint(x: cx - w * 0.05, y: cy - h * 0.2))
            path.closeSubpath()
        }
    }
}
