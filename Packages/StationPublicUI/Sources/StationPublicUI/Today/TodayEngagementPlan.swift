import StationDesignKit
import SwiftUI

struct TodayEngagementGeometry {
    static let trackStart: CGFloat = 113
    static let trackEndInset: CGFloat = 24

    let barWidth: CGFloat
    var trackLength: CGFloat { max(0, barWidth - Self.trackStart - Self.trackEndInset) }

    func x(ofCheckpoint checkpoint: Int) -> CGFloat {
        Self.trackStart + trackLength * CGFloat(checkpoint - 1) / 3
    }

    func fillWidth(_ value: Double, max: Int) -> CGFloat {
        let first = Double(max) / Double(TodayBoard.Engagement.checkpointCount)
        return trackLength * CGFloat(min(1, Swift.max(0, (value - first) / (Double(max) - first))))
    }

    /// The first value that lights checkpoint 1…4.
    static func value(ofCheckpoint checkpoint: Int, max: Int) -> Int {
        let count = TodayBoard.Engagement.checkpointCount
        return (checkpoint * max + count - 1) / count
    }

    func showsRim(_ value: Double, max: Int) -> Bool {
        fillWidth(value, max: max) > 4 && !(1...TodayBoard.Engagement.checkpointCount).contains {
            abs(value - Double(Self.value(ofCheckpoint: $0, max: max))) < 0.5
        }
    }
}

/// The chip alone reads the 30 Hz count. The fill and medals observe their own cues.
@MainActor @Observable final class TodayEngagementDisplay {
    /// Where the fill and the first arc are headed. Each leg retargets it.
    var value: Double
    var count: Int
    var lit: Int
    /// The checkpoint the fill is about to reach.
    var squashed: Int?
    var isFull: Bool

    init(rest value: Int, of engagement: TodayBoard.Engagement) {
        self.value = Double(value)
        count = value
        lit = engagement.checkpointsLit(at: value)
        isFull = value >= engagement.max
    }
}

struct TodayEngagementPlan {
    enum Curve: Equatable {
        case arc, step, land, reduced

        var animation: Animation {
            switch self {
            case .arc: PublicMotion.engageArc
            case .step: PublicMotion.engageStep
            case .land: PublicMotion.engageLand
            case .reduced: PublicMotion.engageReduced
            }
        }

        /// The springs behind the three leg tokens, which SwiftUI cannot sample. A test holds each pair equal.
        var spring: (response: Double, damping: Double)? {
            switch self {
            case .arc: (0.45, 0.72)
            case .step: (0.40, 0.68)
            case .land: (0.52, 0.60)
            case .reduced: nil
            }
        }
    }

    struct Leg: Equatable {
        let curve: Curve
        let from: Int
        let to: Int
        let start: TimeInterval
        private let spring: Spring?

        init(curve: Curve, from: Int, to: Int, start: TimeInterval) {
            self.curve = curve
            self.from = from
            self.to = to
            self.start = start
            // A leg has hundreds of millisecond samples, all on the same spring.
            spring = curve.spring.map { Spring(response: $0.response, dampingRatio: $0.damping) }
        }

        /// How far along the leg is, `elapsed` seconds after it starts. A spring passes 1 before it settles.
        func progress(after elapsed: TimeInterval) -> Double {
            guard elapsed > 0 else { return 0 }
            guard let spring else {
                return UnitCurve.easeInOut.value(at: min(1, elapsed / TodayEngagementPlan.reducedDuration))
            }
            return spring.value(target: 1.0, time: elapsed)
        }
    }

    enum Cue: Equatable {
        case leg(Leg)
        case squash(Int)
        case reach(Int)
        case count(Int)
        case finish
    }

    struct Moment: Equatable {
        let time: TimeInterval
        let cue: Cue
    }

    static let delay: TimeInterval = 0.18
    static let reducedDelay: TimeInterval = 0.05
    static let reducedDuration: TimeInterval = 0.3
    static let pauseAtCheckpoint: TimeInterval = 0.12
    static let squashLead: TimeInterval = 0.07
    static let finishDelay: TimeInterval = 0.22
    static let reducedFinishDelay: TimeInterval = 0.05
    private static let countInterval: TimeInterval = 1.0 / 30
    private static let limit: TimeInterval = 12

    let legs: [Leg]
    let moments: [Moment]

    init?(from: Int, to: Int, max: Int, reduceMotion: Bool) {
        guard to > from else { return nil }
        let checkpoints = (1...TodayBoard.Engagement.checkpointCount).map {
            (number: $0, value: TodayEngagementGeometry.value(ofCheckpoint: $0, max: max))
        }

        var legs: [Leg] = []
        if reduceMotion {
            legs = [Leg(curve: .reduced, from: from, to: to, start: Self.reducedDelay)]
        } else {
            let stops = checkpoints.dropLast().map(\.value).filter { from < $0 && $0 < to } + [to]
            var start = Self.delay
            var last = from
            for stop in stops {
                let curve: Curve = stop == to ? .land : stop <= checkpoints[0].value ? .arc : .step
                legs.append(Leg(curve: curve, from: last, to: stop, start: start))
                if stop != to {
                    start = Self.time(reaching: stop, after: start) { Self.value(at: $0, from: from, legs: legs) }
                        + Self.pauseAtCheckpoint
                }
                last = stop
            }
        }
        self.legs = legs

        var moments = legs.map { Moment(time: $0.start, cue: .leg($0)) }
        let crossed = checkpoints.filter { from < $0.value && $0.value <= to }
        Self.forEachCrossing(crossed, value: { Self.value(at: $0, from: from, legs: legs) }) { checkpoint, time in
            if !reduceMotion { moments.append(Moment(time: time - Self.squashLead, cue: .squash(checkpoint.number))) }
            moments.append(Moment(time: time, cue: .reach(checkpoint.number)))
            if checkpoint.value == max {
                let delay = reduceMotion ? Self.reducedFinishDelay : Self.finishDelay
                moments.append(Moment(time: time + delay, cue: .finish))
            }
        }

        var time = legs[0].start
        var peak = Double(from)
        var count = from
        while count < to, time < Self.limit {
            time += Self.countInterval
            peak = Swift.max(peak, Self.value(at: time, from: from, legs: legs))
            let next = min(to, Int(peak.rounded()))
            if next > count {
                count = next
                moments.append(Moment(time: time, cue: .count(count)))
            }
        }
        self.moments = moments.sorted { $0.time < $1.time }
    }

    /// Where the next rise starts. A bar that has not risen yet starts where the store left it. A reading under the
    /// last target is a new game day. Otherwise the rise starts from what is on screen, unless the store is lower,
    /// which also means a new day.
    static func start(onScreen: Int, target: Int?, engagement: TodayBoard.Engagement) -> Int {
        guard let target, engagement.current >= target else { return engagement.lastSeen }
        return min(onScreen, engagement.lastSeen)
    }

    private static func value(at time: TimeInterval, from: Int, legs: [Leg]) -> Double {
        legs.reduce(Double(from)) { $0 + Double($1.to - $1.from) * $1.progress(after: time - $1.start) }
    }

    typealias Checkpoint = (number: Int, value: Int)

    /// A higher checkpoint can't have been reached before the first sample at the lower one.
    /// Resume on that exact millisecond, including ties and spring overshoot.
    static func forEachCrossing(_ checkpoints: [Checkpoint], value: (TimeInterval) -> Double,
                                visit: (Checkpoint, TimeInterval) -> Void) {
        var cursor: TimeInterval = 0
        for checkpoint in checkpoints {
            cursor = time(reaching: checkpoint.value, after: cursor, value: value)
            visit(checkpoint, cursor)
        }
    }

    private static func time(reaching target: Int, after start: TimeInterval,
                             value: (TimeInterval) -> Double) -> TimeInterval {
        var time = start
        while value(time) < Double(target) - 0.05, time < limit {
            time += 0.001
        }
        return time
    }
}

struct TodayEngagementChore: Equatable, Identifiable {
    let name: String
    let spokenName: String
    let state: TodayBoard.Engagement.Chore
    let top: CGFloat

    var id: String { name }

    var spoken: String {
        switch state {
        case .todo: "\(spokenName) to do."
        case .done: "\(spokenName) done."
        case .collect: "\(spokenName) revenue ready."
        }
    }

    /// Scratch over Video Store. With no Video Store, Scratch sits alone in the middle.
    static func rows(of engagement: TodayBoard.Engagement) -> [TodayEngagementChore] {
        let scratch = TodayEngagementChore(name: "Scratch", spokenName: "Scratch", state: engagement.scratch,
                                           top: engagement.video == nil ? 13 : 5)
        guard let video = engagement.video else { return [scratch] }
        return [scratch, TodayEngagementChore(name: "Video", spokenName: "Video Store", state: video, top: 22)]
    }

    static func label(of engagement: TodayBoard.Engagement) -> String {
        let progress = "Engagement \(engagement.current) of \(engagement.max), "
            + "\(engagement.checkpointsLit(at: engagement.current)) of \(TodayBoard.Engagement.checkpointCount) checkpoints."
        return ([progress] + rows(of: engagement).map(\.spoken)).joined(separator: " ")
    }
}
