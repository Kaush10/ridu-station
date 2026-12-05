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
        let towardTarget = abs(distance) > 1 ? max(0, Double(velocity / distance)) : 0
        if endStop {
            let spring = PublicMotion.headStop
            let naturalFrequency = 2 * .pi / spring.response
            self = .spring(spring, unitVelocity: min(towardTarget, naturalFrequency))
        } else {
            self = .spring(PublicMotion.headSpring, unitVelocity: towardTarget)
        }
    }

    var animation: Animation {
        switch self {
        case .spring(let spring, let unitVelocity): .interpolatingSpring(spring, initialVelocity: unitVelocity)
        case .reducedMotion: PublicMotion.headFade
        }
    }

    func depth(from: CGFloat, to: CGFloat, after elapsed: TimeInterval) -> CGFloat {
        guard case .spring(let spring, let unitVelocity) = self, elapsed < spring.settlingDuration else { return to }
        return from + (to - from) * CGFloat(spring.value(target: 1.0, initialVelocity: unitVelocity, time: elapsed))
    }

    static func earnsDetentHaptic(from: HeadDetent, to: HeadDetent, touched: Bool) -> Bool {
        touched && from != to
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
        return Double(elapsed.seconds) + Double(elapsed.attoseconds) * 1e-18
    }
}
