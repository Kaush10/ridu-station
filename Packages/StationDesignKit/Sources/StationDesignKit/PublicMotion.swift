import Foundation
import SwiftUI

nonisolated public enum PublicMotion {
    static let shutterDown = Animation.timingCurve(0.2, 0.76, 0.32, 1, duration: 0.075)
    static let shutterUp = Animation.spring(duration: 0.21, bounce: 0)
    static let shutterContrast = Animation.easeOut(duration: 0.08)
    static let shutterResult = Animation.easeOut(duration: 0.14)
    static let shutterIdleLight = Animation.timingCurve(0.28, 0.02, 0.50, 1, duration: 0.94)
    public static let press = Animation.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.12)
    public static let pressSink: CGFloat = 1
    public static let pressScale: CGFloat = 0.98
    public static let pressDim: Double = 0.9
    public static let light = Animation.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.12)
    /// A number changing in place, with `.contentTransition(.numericText())`.
    public static let number = Animation.timingCurve(0.32, 0.72, 0, 1, duration: 0.3)
    public static let fill = Animation.timingCurve(0.32, 0.72, 0, 1, duration: 0.7)
    public static let chamberFill = Animation.spring(response: 0.34, dampingFraction: 0.86)
    public static let unfold = Animation.easeOut(duration: 0.12)
    public static let drawerSettle = Animation.smooth(duration: 0.23)
    public static let land = Animation.spring(duration: 0.3, bounce: 0.15)
    public static let reveal = Animation.easeOut(duration: 0.3)
    public static let sidebarSpring = Spring(response: 0.34, dampingRatio: 0.88)
    public static let sidebarSnap = Animation.spring(sidebarSpring)
    public static let sidebarReduced = Animation.easeOut(duration: 0.1)
    public static var headSpring: Spring { HeadTune.live.spring }
    public static var headStop: Spring { HeadTune.live.endSpring }
    public static let headFade = Animation.easeInOut(duration: 0.2)
    public static let headDrum = Animation.spring(response: 0.42, dampingFraction: 0.72)
    public static let headDrumFade = Animation.easeOut(duration: 0.15)
    public static let lipGlintFade = Animation.easeOut(duration: 0.24)
    /// The Today deck's boxes trading height: stiff, with under a 1% overshoot, so the well's top edge firms into place
    /// rather than wobbling. The slab's total height never moves, because every box rides the same spring.
    public static let deckMorph = Animation.spring(response: 0.28, dampingFraction: 0.84)
    public static let passLatchSpring = Spring(response: 0.34, dampingRatio: 0.66)
    public static let hatchSwingSpring = Spring(response: 0.34, dampingRatio: 0.55)
    public static let hatchPushSpring = Spring(response: 0.69, dampingRatio: 0.75)
    public static let passLatch = Animation.spring(passLatchSpring)
    /// Today mode switch: the pass deck shooting in, and the battery tab snapping to its tuck.
    public static let passShoot = Animation.spring(response: 0.30, dampingFraction: 0.80)
    public static let tabSnap = Animation.spring(response: 0.24, dampingFraction: 0.80)
    /// The ticket's exit: a 4 pt lift, then the drop out of the deck.
    public static let ticketLift = Animation.easeInOut(duration: 0.06)
    public static let ticketDrop = Animation.timingCurve(0.5, 0, 0.75, 0.55, duration: 0.11)
    /// Engagement first fill: arc to the first checkpoint, step between checkpoints, land on the last.
    public static let engageArc = Animation.spring(response: 0.45, dampingFraction: 0.72)
    public static let engageStep = Animation.spring(response: 0.40, dampingFraction: 0.68)
    public static let engageLand = Animation.spring(response: 0.52, dampingFraction: 0.60)
    public static let checkMorph = Animation.spring(response: 0.34, dampingFraction: 0.55)
    public static let medalBloom = Animation.spring(response: 0.30, dampingFraction: 0.50)
    public static let flameSquash = Animation.spring(response: 0.22, dampingFraction: 0.50)
    public static let ringSpread = Animation.easeOut(duration: 0.38)
    public static let glossSweep = Animation.easeInOut(duration: 0.55)
    /// Reduce Motion: the fill eases in place and the flame and check crossfade. Haptics stay.
    public static let engageReduced = Animation.easeInOut(duration: 0.3)
    public static let engageReducedCrossfade = Animation.easeInOut(duration: 0.15)
    public static let channelSwitch = Animation.spring(response: 0.36, dampingFraction: 0.90)
    /// Raised chrome under a finger: the face drops onto its wall in 50 ms and springs back on release, peaking about
    /// 0.19 pt over at 113 ms and settled by 180 ms. Reduce Motion: no travel, a 0.08 s fade of the rim.
    public static let chromePress = Animation.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.05)
    public static let chromeReleaseSpring = Spring(response: 0.18, dampingRatio: 0.6)
    public static let chromeRelease = Animation.spring(chromeReleaseSpring)
    public static let chromePressReduced = Animation.easeInOut(duration: 0.08)
    /// Today entries: rail tiles rise 8 pt into place; pass-well tiles and bars rise on a wave; the CRT powers on.
    public static let railRise = Animation.spring(response: 0.36, dampingFraction: 0.62)
    public static let wellRise = Animation.spring(response: 0.38, dampingFraction: 0.72)
    public static let wellReduced = Animation.easeInOut(duration: 0.15)
    public static let railStagger = 0.04
    /// CRT art brightness as the channel changes, one value per 24 ms step.
    public static let crtFlicker: [Double] = [0, 0.55, 0.12, 0.85, 0.45, 1]
    public static let crtFlickerStep = 0.024
    public static let passReduced = Animation.easeInOut(duration: 0.2)
    /// Today deck choreography. A part leaving eases in and is gone in 140 ms, before the card's edge reaches it. The
    /// CRT powers off into its beam in 150 ms; powering on, the beam draws its line in about 40 ms and the picture
    /// opens out of it, decelerating, by 360 ms. The heading's lines then sink in over 500 ms, each easing on its own
    /// clock inside that span. The bay lights on a firm spring.
    public static let todayPartOut = Animation.easeIn(duration: 0.14)
    public static let todayScreenIn = Animation.easeOut(duration: 0.16)
    public static let todayScreenOut = Animation.easeIn(duration: 0.18)
    public static let crtOff = Animation.timingCurve(0.55, 0, 0.85, 0.4, duration: 0.15)
    public static let crtOn = Animation.timingCurve(crtOnCurve, duration: crtOnDuration)
    /// `crtOn`'s curve and length, for keyframes that finish a power-on on it.
    public static let crtOnCurve = UnitCurve.bezier(startControlPoint: UnitPoint(x: 0.12, y: 0.75),
                                                    endControlPoint: UnitPoint(x: 0.3, y: 1))
    public static let crtOnDuration = 0.36
    public static let crtHeadingSink = Animation.linear(duration: 0.5)
    public static let crtTextOut = Animation.easeIn(duration: 0.08)
    public static let bayIgnite = Animation.spring(response: 0.36, dampingFraction: 0.84)
    /// The bay's charge sweeping all four chambers as one bar.
    public static let chamberSweep = Animation.timingCurve(0.4, 0, 0.2, 1, duration: 0.55)
    /// Pass well: the outgoing page blinks out; the Calendar's numerals ink in grey, then take their colour.
    public static let wellPageOut = Animation.easeIn(duration: 0.09)
    public static let wellInkBeat = Animation.easeOut(duration: 0.12)
    public static let wellInk = Animation.easeOut(duration: 0.1)
    /// Daily pass claim, ported from the in-game Inter-Knot ticket at 60 fps. Drawn: the ticket slides out from under
    /// the deck and springs up to the spotlight. From nowhere: it zooms down from 122% to rest in about 200 ms. Waiting,
    /// it floats in depth on 2.4 s drifts and glints once over half a second; a tap calms the float in 120 ms. The open
    /// itself is a keyframe timeline beside the ceremony; the torn stub drops on a loose spring that overshoots to
    /// about 6.5° and hangs at 4.5°. Landed, the ticket drifts linearly for 330 ms, dips 140 ms, and 70 ms into the dip
    /// the accelerating 300 ms pull takes it into the deck's slot, the stub sealing in its first 200 ms. In
    /// depth its top tips toward you on the dip, leans furthest in over the pull's first 160 ms, and squares up over
    /// the last 120 ms.
    public static let claimDraw = Animation.timingCurve(0.2, 0.7, 0.3, 1, duration: 0.26)
    public static let claimRise = Animation.spring(response: 0.5, dampingFraction: 0.74)
    public static let claimDim = Animation.easeOut(duration: 0.32)
    public static let claimAppear = Animation.easeOut(duration: 0.06)
    public static let claimZoom = Animation.timingCurve(0.16, 0.9, 0.3, 1, duration: 0.2)
    public static let claimFloat = Animation.easeInOut(duration: 2.4)
    public static let claimGlint = Animation.linear(duration: 0.5)
    public static let claimCalm = Animation.easeOut(duration: 0.12)
    public static let claimTear = Animation.spring(response: 0.2, dampingFraction: 0.28)
    public static let claimSeal = Animation.easeInOut(duration: 0.2)
    public static let claimDrift = Animation.linear(duration: 0.33)
    public static let claimDip = Animation.timingCurve(0.2, 0.8, 0.4, 1, duration: 0.14)
    public static let claimLean = Animation.timingCurve(0.3, 0, 0.4, 1, duration: 0.16)
    public static let claimSquare = Animation.easeIn(duration: 0.12)
    public static let claimLift = Animation.easeOut(duration: 0.1)
    public static let claimFly = Animation.timingCurve(0.6, 0, 0.9, 0.55, duration: 0.3)
    public static let claimUndim = Animation.easeInOut(duration: 0.3)
    public static let claimReduced = Animation.easeInOut(duration: 0.2)
    public static let ceremonySealBreak = Animation.spring(response: 0.42, dampingFraction: 0.86)
    public static let ceremonyStamp = Animation.spring(response: 0.28, dampingFraction: 0.62)
    public static let ceremonySticker = Animation.spring(response: 0.42, dampingFraction: 0.72)
    public static let ceremonySnap = Animation.spring(response: 0.3, dampingFraction: 0.7)
    public static let ceremonyTally = Animation.timingCurve(0.32, 0.72, 0, 1, duration: 0.45)
    public static let ceremonyHoldReset = Animation.easeOut(duration: 0.18)
    public static let ceremonyReducedFade = Animation.easeInOut(duration: 0.15)
    public static let ceremonySealReducedFade = Animation.easeInOut(duration: 0.2)
    public static let afterglowStage = Animation.spring(response: 0.42, dampingFraction: 0.86)
    public static let afterglowStamp = Animation.spring(response: 0.30, dampingFraction: 0.62)
    public static let afterglowSticker = Animation.spring(response: 0.35, dampingFraction: 0.60)
    public static let afterglowRoll = Animation.easeOut(duration: 0.68)
    public static let afterglowReducedFade = Animation.easeInOut(duration: 0.20)
    public static let afterglowStageReducedFade = Animation.easeInOut(duration: 0.25)
    public static let afterglowSealedPulse = Animation.easeInOut(duration: 1.2)

    /// Takes over whatever is in flight and lands at once, so a finger that catches a moving drawer holds it where it
    /// is drawn instead of having the rest of the settle added on top.
    public static let takeOver = Animation(PublicTakeOver())

    public static func unlessReduced(_ animation: Animation, _ reduce: Bool) -> Animation? {
        reduce ? nil : animation
    }

    public static func reducedToFade(_ animation: Animation, _ reduce: Bool) -> Animation {
        reduce ? headFade : animation
    }
}

nonisolated struct PublicTakeOver: CustomAnimation {
    func animate<V: VectorArithmetic>(value: V, time: TimeInterval, context: inout AnimationContext<V>) -> V? { nil }

    func shouldMerge<V: VectorArithmetic>(previous: Animation, value: V, time: TimeInterval,
                                          context: inout AnimationContext<V>) -> Bool { true }
}

nonisolated public enum PublicHaptics {
    static let shutter = SensoryFeedback.impact(weight: .medium, intensity: 0.65)
    public static let metalKey = SensoryFeedback.impact(weight: .medium, intensity: 0.7)
    public static let glassKey = SensoryFeedback.impact(weight: .light, intensity: 0.6)
    public static let segment = SensoryFeedback.impact(flexibility: .rigid, intensity: 0.5)
    public static let detent = SensoryFeedback.impact(flexibility: .soft, intensity: 0.7)
    static let detentCrossed = SensoryFeedback.impact(flexibility: .soft, intensity: 0.5)
    public static let drawerArmed = SensoryFeedback.impact(weight: .medium, intensity: 0.5)
    public static let passOpen = SensoryFeedback.impact(flexibility: .rigid)
    /// Engagement: the fill reaching a checkpoint. The full bar lands on `success`.
    public static let engageCheckpoint = SensoryFeedback.impact(flexibility: .rigid, intensity: 0.6)
    public static let passTuck = SensoryFeedback.impact(flexibility: .soft)
    /// The battery tab's pull arming: a notch duller than the pass stub's `selection` tick, still crisper than passTuck.
    public static let batteryArm = SensoryFeedback.impact(flexibility: .solid, intensity: 0.6)
    /// Daily pass claim: drawn out, landing in the spotlight, the pop, the split, the halves magging shut, the slot.
    public static let claimDraw = SensoryFeedback.impact(flexibility: .soft, intensity: 0.6)
    public static let claimFocus = SensoryFeedback.impact(weight: .medium, intensity: 0.7)
    public static let claimPop = SensoryFeedback.impact(flexibility: .rigid, intensity: 0.8)
    public static let claimSplit = SensoryFeedback.impact(weight: .heavy, intensity: 0.9)
    public static let claimMag = SensoryFeedback.impact(flexibility: .rigid, intensity: 0.6)
    public static let claimLand = SensoryFeedback.impact(weight: .heavy, intensity: 1)
    public static let ceremonySealBreak = SensoryFeedback.impact(weight: .medium)
    public static let ceremonyStamp = SensoryFeedback.impact(flexibility: .rigid)
    public static let ceremonySkipped = SensoryFeedback.impact(flexibility: .soft)
    public static let afterglowTap = SensoryFeedback.impact(weight: .light)
    public static let afterglowLift = SensoryFeedback.impact(flexibility: .soft)
    public static let afterglowStar = SensoryFeedback.impact(flexibility: .rigid)
    public static let afterglowTrophy = SensoryFeedback.impact(flexibility: .soft)
    public static let selection = SensoryFeedback.selection
    public static let success = SensoryFeedback.success
    public static let warning = SensoryFeedback.warning
    public static let failure = SensoryFeedback.error
}

public struct PublicPressEffect: ViewModifier {
    var pressed: Bool
    var release: Animation
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public func body(content: Content) -> some View {
        content
            .brightness(pressed ? -(1 - PublicMotion.pressDim) : 0)
            .scaleEffect(pressed && !reduceMotion ? PublicMotion.pressScale : 1)
            .offset(y: pressed && !reduceMotion ? PublicMotion.pressSink : 0)
            .animation(pressed || reduceMotion ? PublicMotion.press : release, value: pressed)
    }
}

public extension EnvironmentValues {
    /// Held raised chrome. Chrome text inside reads it and sinks onto its wall.
    @Entry var publicChromePressed = false
    /// Chrome that has not risen yet: it waits flat on its wall, and springs up on chromeRelease when this goes false.
    @Entry var publicChromeSunk = false
}

/// A button whose label is raised chrome: held, the face sinks onto its wall with its haptic at press-down; released,
/// it springs back and the action fires. Nothing scales.
public struct PublicChromePressStyle: ButtonStyle {
    private let haptic: SensoryFeedback

    public init(haptic: SensoryFeedback = PublicHaptics.metalKey) {
        self.haptic = haptic
    }

    public func makeBody(configuration: Configuration) -> some View {
        PublicChromePressBody(label: configuration.label, isPressed: configuration.isPressed, haptic: haptic)
    }
}

/// A scroll view hands a quick tap's press and release over in the same moment, which would skip the sink. The face
/// stays down for at least the press's own 50 ms plus a beat, so every tap shows it land on the wall.
struct PublicChromePressBody<Label: View>: View {
    let label: Label
    let isPressed: Bool
    let haptic: SensoryFeedback
    @State private var held = false
    @State private var downAt = Date.distantPast

    static var minimumHold: Double { 0.09 }

    var body: some View {
        label
            .environment(\.publicChromePressed, held)
            .sensoryFeedback(trigger: held) { _, held in held ? haptic : nil }
            .onChange(of: isPressed, initial: true) { _, pressed in
                guard pressed else { return }
                downAt = .now
                held = true
            }
            .task(id: isPressed) {
                guard !isPressed, held else { return }
                let wait = Self.minimumHold - Date.now.timeIntervalSince(downAt)
                if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
                guard !Task.isCancelled, !isPressed else { return }
                held = false
            }
    }
}

public extension View {
    func publicPressed(_ pressed: Bool, release: Animation = PublicMotion.press) -> some View {
        modifier(PublicPressEffect(pressed: pressed, release: release))
    }

    /// The face of raised chrome under `PublicChromePressStyle`: it sinks onto its wall on chromePress and springs
    /// back on chromeRelease. Reduce Motion: no travel, a chromePressReduced dim.
    func publicChromeSink() -> some View {
        modifier(PublicChromeSink())
    }

    func publicRoll<Value: Equatable>(_ value: Value, countsDown: Bool = false) -> some View {
        modifier(PublicRoll(value: value, roll: .numericText(countsDown: countsDown)))
    }

    func publicRoll(number: Double) -> some View {
        modifier(PublicRoll(value: number, roll: .numericText(value: number)))
    }
}

private struct PublicChromeSink: ViewModifier {
    @Environment(\.publicChromePressed) private var pressed
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .offset(y: pressed && !reduceMotion ? PublicMotion.pressSink : 0)
            .opacity(pressed && reduceMotion ? PublicMotion.pressDim : 1)
            .animation(reduceMotion ? PublicMotion.chromePressReduced
                       : pressed ? PublicMotion.chromePress : PublicMotion.chromeRelease, value: pressed)
    }
}

private struct PublicRoll<Value: Equatable>: ViewModifier {
    let value: Value
    let roll: ContentTransition
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .environment(\.publicFigureRoll, roll)
            .contentTransition(reduceMotion ? .opacity : roll)
            .animation(PublicMotion.reducedToFade(PublicMotion.number, reduceMotion), value: value)
    }
}

extension EnvironmentValues {
    @Entry var publicFigureRoll: ContentTransition = .numericText()
}

/// A one-shot kick that springs back to rest: a single `SpringKeyframe` to 0 launched with the velocity that peaks at
/// `peak`. Scales take `peak` as a fraction (0.12 is 112%), offsets as points.
nonisolated public struct PublicImpulse: Hashable, Sendable {
    public let spring: Spring
    public let peak: Double
    private let isValidSpring: Bool

    public init(response: Double, dampingRatio: Double, peak: Double) {
        let validSpring = response.isFinite && response > 0 && dampingRatio.isFinite && dampingRatio >= 0
        isValidSpring = validSpring
        spring = validSpring
            ? Spring(response: response, dampingRatio: dampingRatio)
            : Spring(response: 0, dampingRatio: 1)
        self.peak = peak
    }

    public static let medalPop = PublicImpulse(response: 0.32, dampingRatio: 0.42, peak: 0.12)
    public static let labelHop = PublicImpulse(response: 0.30, dampingRatio: 0.50, peak: 1.6)
    public static let chipPop = PublicImpulse(response: 0.36, dampingRatio: 0.45, peak: 0.05)

    /// The launch velocity whose first excursion tops out at `peak`.
    public var startVelocity: Double {
        guard isValidSpring else { return 0 }
        return Self.startVelocity(response: spring.response, dampingRatio: spring.dampingRatio, peak: peak)
    }

    static func startVelocity(response: Double, dampingRatio: Double, peak: Double) -> Double {
        guard response.isFinite, response > 0, dampingRatio.isFinite, dampingRatio >= 0, peak.isFinite else { return 0 }
        guard peak != 0 else { return 0 }
        let natural = 2 * Double.pi / response
        guard natural.isFinite, natural > 0 else { return 0 }
        let velocity: Double
        if dampingRatio == 0 {
            velocity = peak * natural
        } else if abs(1 - dampingRatio) <= 1e-9 {
            velocity = peak * natural * exp(1.0)
        } else if dampingRatio < 1 {
            let decay = dampingRatio * natural
            let damped = natural * (1 - dampingRatio * dampingRatio).squareRoot()
            let crest = atan(damped / decay) / damped
            let denominator = exp(-decay * crest) * sin(damped * crest)
            guard denominator.isFinite, denominator != 0 else { return 0 }
            velocity = peak * damped / denominator
        } else {
            let spread = dampingRatio > 1e150 ? dampingRatio : ((dampingRatio - 1) * (dampingRatio + 1)).squareRoot()
            let exponent = (dampingRatio / spread) * acosh(dampingRatio)
            velocity = peak * natural * exp(exponent)
        }
        return velocity.isFinite ? velocity : 0
    }
}

public extension View {
    /// Scales up by `impulse` and springs back each time `trigger` changes. Still under Reduce Motion.
    func publicPop(_ impulse: PublicImpulse, trigger: some Equatable & Sendable) -> some View {
        modifier(PublicImpulseEffect(impulse: impulse, trigger: trigger))
    }
}

private struct PublicImpulseEffect<Trigger: Equatable & Sendable>: ViewModifier {
    let impulse: PublicImpulse
    let trigger: Trigger
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let velocity = reduceMotion ? 0 : impulse.startVelocity
        content.keyframeAnimator(initialValue: 0.0, trigger: trigger) { view, kick in
            view.scaleEffect(1 + kick)
        } keyframes: { _ in
            SpringKeyframe(0, spring: impulse.spring, startVelocity: velocity)
        }
    }
}
