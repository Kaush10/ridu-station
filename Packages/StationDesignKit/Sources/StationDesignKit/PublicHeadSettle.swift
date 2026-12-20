import SwiftUI

nonisolated enum PublicHeadSettle: Hashable, Sendable {
    case spring(Spring, unitVelocity: Double)
    case reducedMotion

    init(from: CGFloat, to: CGFloat, velocity: CGFloat, endStop: Bool, reduceMotion: Bool) {
        if reduceMotion {
            self = .reducedMotion
            return
        }
        let distance = to - from
        let rawToward = distance.isFinite && abs(distance) > 1 && velocity.isFinite
            ? max(0, Double(velocity / distance)) : 0
        let towardTarget = rawToward.isFinite ? rawToward : 0
        if endStop {
            let spring = PublicMotion.headStop
            let naturalFrequency = spring.response > 0 && spring.response.isFinite ? 2 * .pi / spring.response : 0
            self = .spring(spring, unitVelocity: min(towardTarget, naturalFrequency))
        } else {
            self = .spring(PublicMotion.headSpring, unitVelocity: towardTarget)
        }
    }

    var animation: Animation {
        switch self {
        case .spring(let spring, let unitVelocity):
            HeadTune.timed(.interpolatingSpring(spring, initialVelocity: unitVelocity))
        case .reducedMotion: HeadTune.timed(PublicMotion.headFade)
        }
    }

    func depth(from: CGFloat, to: CGFloat, after elapsed: TimeInterval) -> CGFloat {
        guard case .spring(let spring, let unitVelocity) = self, elapsed < spring.settlingDuration else { return to }
        return from + (to - from) * CGFloat(spring.value(target: 1.0, initialVelocity: unitVelocity, time: elapsed))
    }

    static let minSteps = 60
    static let maxSteps = 4_800
    static let minSpeed = 0.01

    static func clampedSpeed(_ raw: Double) -> Double {
        guard raw.isFinite else { return 1.0 }
        return max(minSpeed, raw)
    }

    static func stepCount(forHorizon horizon: TimeInterval) -> Int {
        guard horizon.isFinite, horizon > 0 else {
            return horizon == .infinity ? maxSteps : minSteps
        }
        let scaled = (horizon * 240).rounded(.up)
        guard scaled.isFinite else { return maxSteps }
        if scaled <= Double(minSteps) { return minSteps }
        if scaled >= Double(maxSteps) { return maxSteps }
        return Int(scaled)
    }

    func landingDelay(from: CGFloat, to: CGFloat) -> TimeInterval {
        landingDelay(from: from, to: to, speed: HeadTune.speed)
    }

    func landingDelay(from: CGFloat, to: CGFloat, speed: Double) -> TimeInterval {
        springLanding(from: from, to: to) / Self.clampedSpeed(speed)
    }

    private func springLanding(from: CGFloat, to: CGFloat) -> TimeInterval {
        guard case .spring(let spring, let unitVelocity) = self else { return 0 }
        let distance = abs(to - from)
        guard distance.isFinite, distance > 1 else { return 0 }
        let horizon = max(spring.settlingDuration, spring.response * 4)
        guard horizon.isFinite, horizon > 0 else {
            return spring.settlingDuration.isFinite ? max(0, spring.settlingDuration) : 0
        }
        let threshold = spring.dampingRatio < 1 ? 1.0 : max(0, 1.0 - 1.0 / Double(distance))
        let steps = Self.stepCount(forHorizon: horizon)
        let dt = horizon / Double(steps)
        var previous: TimeInterval = 0
        for step in 1...steps {
            let time = Double(step) * dt
            let value = spring.value(target: 1.0, initialVelocity: unitVelocity, time: time)
            if value >= threshold {
                var low = previous
                var high = time
                for _ in 0..<12 {
                    let mid = (low + high) / 2
                    if spring.value(target: 1.0, initialVelocity: unitVelocity, time: mid) >= threshold {
                        high = mid
                    } else {
                        low = mid
                    }
                }
                return high
            }
            previous = time
        }
        return spring.settlingDuration.isFinite ? max(0, spring.settlingDuration) : 0
    }

    static func earnsDetentHaptic(from: HeadDetent, to: HeadDetent, touched: Bool) -> Bool {
        touched && from != to
    }
}

public extension PublicMotion {
    /// Seconds until a head told to close, with no finger on it, lands on compact: a Top Drawer jump presents its
    /// sheet then (Paper 08.14). The end spring lands on its first arrival, which doesn't depend on how far the head
    /// travels, so a typical open head stands in for the trip. Reduce Motion fades the head, so nothing waits.
    nonisolated static func headLanding(reduceMotion: Bool) -> TimeInterval {
        let open: CGFloat = 428, compact: CGFloat = 28
        return PublicHeadSettle(from: open, to: compact, velocity: 0, endStop: true, reduceMotion: reduceMotion)
            .landingDelay(from: open, to: compact)
    }
}

nonisolated struct PublicHeadFlight: Sendable {
    let settle: PublicHeadSettle
    let from: CGFloat
    let to: CGFloat
    let start: ContinuousClock.Instant

    func depth(at now: ContinuousClock.Instant) -> CGFloat {
        settle.depth(from: from, to: to, after: elapsed(at: now))
    }

    func isSettled(at now: ContinuousClock.Instant) -> Bool {
        guard case .spring(let spring, _) = settle else { return true }
        return elapsed(at: now) >= spring.settlingDuration
    }

    private func elapsed(at now: ContinuousClock.Instant) -> TimeInterval {
        let elapsed = (now - start).components
        return (Double(elapsed.seconds) + Double(elapsed.attoseconds) * 1e-18)
            * PublicHeadSettle.clampedSpeed(HeadTune.speed)
    }
}
