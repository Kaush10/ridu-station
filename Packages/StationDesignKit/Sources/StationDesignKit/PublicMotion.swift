import SwiftUI

nonisolated public enum PublicMotion {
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
    public static let passSnapSpring = Spring(response: 0.38, dampingRatio: 0.72)
    public static let passSnap = Animation.spring(response: 0.38, dampingFraction: 0.72)
    public static let passLatchSpring = Spring(response: 0.34, dampingRatio: 0.66)
    public static let passLatch = Animation.spring(response: 0.34, dampingFraction: 0.66)
    /// Today mode switch: the pass deck shooting in, and the battery tab snapping to its tuck.
    public static let passShootSpring = Spring(response: 0.30, dampingRatio: 0.80)
    public static let passShoot = Animation.spring(response: 0.30, dampingFraction: 0.80)
    public static let tabSnapSpring = Spring(response: 0.24, dampingRatio: 0.80)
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
    public static let chromeRelease = Animation.spring(response: 0.18, dampingFraction: 0.6)
    public static let chromePressReduced = Animation.easeInOut(duration: 0.08)
    /// Today entries: rail tiles rise 8 pt into place; pass-well tiles and bars rise on a wave; the CRT powers on.
    public static let railRise = Animation.spring(response: 0.36, dampingFraction: 0.62)
    public static let wellRise = Animation.spring(response: 0.38, dampingFraction: 0.72)
    public static let wellReduced = Animation.easeInOut(duration: 0.15)
    public static let railStagger = 0.04
    /// CRT art brightness at power-on, one value per 24 ms step.
    public static let crtPowerOn: [Double] = [0, 0.55, 0.12, 0.85, 0.45, 1]
    public static let crtPowerOnStep = 0.024
    public static let passReduced = Animation.easeInOut(duration: 0.2)
    public static let ceremonySealBreak = Animation.spring(response: 0.42, dampingFraction: 0.86)
    public static let ceremonyStamp = Animation.spring(response: 0.28, dampingFraction: 0.62)
    public static let ceremonySticker = Animation.spring(response: 0.42, dampingFraction: 0.72)
    public static let ceremonySnap = Animation.spring(response: 0.3, dampingFraction: 0.7)
    public static let ceremonyTally = Animation.timingCurve(0.32, 0.72, 0, 1, duration: 0.45)
    public static let ceremonyHoldReset = Animation.easeOut(duration: 0.18)
    public static let ceremonyReducedFade = Animation.easeInOut(duration: 0.15)
    public static let ceremonySealReducedFade = Animation.easeInOut(duration: 0.2)
    public static let checkInBreathe = Animation.easeInOut(duration: 1.6).repeatForever(autoreverses: true)
    public static let afterglowStage = Animation.spring(response: 0.42, dampingFraction: 0.86)
    public static let afterglowStamp = Animation.spring(response: 0.30, dampingFraction: 0.62)
    public static let afterglowSticker = Animation.spring(response: 0.35, dampingFraction: 0.60)
    public static let afterglowRoll = Animation.easeOut(duration: 0.68)
    public static let afterglowReducedFade = Animation.easeInOut(duration: 0.20)
    public static let afterglowStageReducedFade = Animation.easeInOut(duration: 0.25)
    public static let afterglowSealedPulse = Animation.easeInOut(duration: 1.2).repeatForever(autoreverses: true)

    public static func passSnap(initialVelocity: Double, reduceMotion: Bool) -> Animation {
        reduceMotion ? passReduced : .interpolatingSpring(passSnapSpring, initialVelocity: initialVelocity)
    }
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
    public static let litKey = SensoryFeedback.impact(flexibility: .rigid, intensity: 0.9)
    public static let metalKey = SensoryFeedback.impact(weight: .medium, intensity: 0.7)
    public static let glassKey = SensoryFeedback.impact(weight: .light, intensity: 0.6)
    public static let segment = SensoryFeedback.impact(flexibility: .rigid, intensity: 0.5)
    public static var detent: SensoryFeedback { HeadTune.live.landFeedback }
    static var detentCrossed: SensoryFeedback? { HeadTune.live.crossClick ? HeadTune.live.crossFeedback : nil }
    public static let drawerArmed = SensoryFeedback.impact(weight: .medium, intensity: 0.5)
    public static let passOpen = SensoryFeedback.impact(flexibility: .rigid)
    /// Engagement: the fill reaching a checkpoint. The full bar lands on `success`.
    public static let engageCheckpoint = SensoryFeedback.impact(flexibility: .rigid, intensity: 0.6)
    public static let passTuck = SensoryFeedback.impact(flexibility: .soft)
    public static let ceremonySealBreak = SensoryFeedback.impact(weight: .medium)
    public static let ceremonyStamp = SensoryFeedback.impact(flexibility: .rigid)
    public static let ceremonySkipped = SensoryFeedback.impact(flexibility: .soft)
    public static let checkInTap = SensoryFeedback.impact(weight: .light)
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public func body(content: Content) -> some View {
        content
            .brightness(pressed ? -(1 - PublicMotion.pressDim) : 0)
            .scaleEffect(pressed && !reduceMotion ? PublicMotion.pressScale : 1)
            .offset(y: pressed && !reduceMotion ? PublicMotion.pressSink : 0)
            .animation(PublicMotion.press, value: pressed)
    }
}

public extension EnvironmentValues {
    /// Held raised chrome. Chrome text inside reads it and sinks onto its wall.
    @Entry var publicChromePressed = false
}

/// A button whose label is raised chrome: held, the face sinks onto its wall with the metalKey haptic at press-down;
/// released, it springs back and the action fires. Nothing scales.
public struct PublicChromePressStyle: ButtonStyle {
    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .environment(\.publicChromePressed, configuration.isPressed)
            .sensoryFeedback(trigger: configuration.isPressed) { _, pressed in pressed ? PublicHaptics.metalKey : nil }
    }
}

public extension View {
    func publicPressed(_ pressed: Bool) -> some View {
        modifier(PublicPressEffect(pressed: pressed))
    }

    func publicRoll<Value: Equatable>(_ value: Value, countsDown: Bool = false) -> some View {
        modifier(PublicRoll(value: value, roll: .numericText(countsDown: countsDown)))
    }

    func publicRoll(number: Double) -> some View {
        modifier(PublicRoll(value: number, roll: .numericText(value: number)))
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

    public init(response: Double, dampingRatio: Double, peak: Double) {
        spring = Spring(response: response, dampingRatio: dampingRatio)
        self.peak = peak
    }

    public static let medalPop = PublicImpulse(response: 0.32, dampingRatio: 0.42, peak: 0.12)
    public static let labelHop = PublicImpulse(response: 0.30, dampingRatio: 0.50, peak: 1.6)
    public static let chipPop = PublicImpulse(response: 0.36, dampingRatio: 0.45, peak: 0.05)

    /// The launch velocity whose first excursion tops out at `peak`.
    public var startVelocity: Double {
        let natural = 2 * Double.pi / spring.response
        let decay = spring.dampingRatio * natural
        let damped = natural * (1 - spring.dampingRatio * spring.dampingRatio).squareRoot()
        let crest = atan(damped / decay) / damped
        return peak * damped / (exp(-decay * crest) * sin(damped * crest))
    }
}

public extension View {
    /// Scales up by `impulse` and springs back each time `trigger` changes. Still under Reduce Motion.
    func publicPop(_ impulse: PublicImpulse, trigger: some Equatable & Sendable) -> some View {
        modifier(PublicImpulseEffect(impulse: impulse, trigger: trigger, hop: false))
    }

    /// Hops up by `impulse` points and springs back each time `trigger` changes. Still under Reduce Motion.
    func publicHop(_ impulse: PublicImpulse, trigger: some Equatable & Sendable) -> some View {
        modifier(PublicImpulseEffect(impulse: impulse, trigger: trigger, hop: true))
    }
}

private struct PublicImpulseEffect<Trigger: Equatable & Sendable>: ViewModifier {
    let impulse: PublicImpulse
    let trigger: Trigger
    let hop: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let velocity = reduceMotion ? 0 : impulse.startVelocity
        content.keyframeAnimator(initialValue: 0.0, trigger: trigger) { view, kick in
            view
                .scaleEffect(hop ? 1 : 1 + kick)
                .offset(y: hop ? -kick : 0)
        } keyframes: { _ in
            SpringKeyframe(0, spring: impulse.spring, startVelocity: velocity)
        }
    }
}
