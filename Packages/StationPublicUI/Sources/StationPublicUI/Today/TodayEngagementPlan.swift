import StationDesignKit
import SwiftUI

/// The bar's geometry in points. The chip is fixed at the left end, so only the track stretches with the bar.
struct TodayEngagementGeometry {
    static let trackStart: CGFloat = 113
    static let trackEndInset: CGFloat = 24

    let barWidth: CGFloat
    var trackLength: CGFloat { max(0, barWidth - Self.trackStart - Self.trackEndInset) }

    /// The medallion centre of checkpoint 1…4. The first opens the track and the last closes it.
    func x(ofCheckpoint checkpoint: Int) -> CGFloat {
        Self.trackStart + trackLength * CGFloat(checkpoint - 1) / 3
    }

    /// The fill runs from the first checkpoint to `max`. Before the first checkpoint the track stays empty.
    func fillWidth(_ value: Double, max: Int) -> CGFloat {
        let first = Double(max) / Double(TodayBoard.Engagement.checkpointCount)
        return trackLength * CGFloat(min(1, Swift.max(0, (value - first) / (Double(max) - first))))
    }

    /// The first value that lights checkpoint 1…4.
    static func value(ofCheckpoint checkpoint: Int, max: Int) -> Int {
        let count = TodayBoard.Engagement.checkpointCount
        return (checkpoint * max + count - 1) / count
    }

    /// The end-cap rim shows only while the fill ends between checkpoints; on one, the medallion covers it.
    func showsRim(_ value: Double, max: Int) -> Bool {
        fillWidth(value, max: max) > 4 && !(1...TodayBoard.Engagement.checkpointCount).contains {
            abs(value - Double(Self.value(ofCheckpoint: $0, max: max))) < 0.5
        }
    }
}

/// What the bar shows: at rest on one value, or partway through a rise.
struct TodayEngagementDisplay: Equatable {
    /// Where the fill and the first arc are headed. Each leg retargets it.
    var value: Double
    var count: Int
    /// Checkpoints reached.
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

/// One rise of the Engagement bar: the legs the fill runs, and every cue on the way, timed from the moment the bar is
/// fully on screen.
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

        /// How far along the leg is, `elapsed` seconds after it starts. A spring passes 1 before it settles.
        func progress(after elapsed: TimeInterval) -> Double {
            guard elapsed > 0 else { return 0 }
            guard let spring = curve.spring else {
                return UnitCurve.easeInOut.value(at: min(1, elapsed / TodayEngagementPlan.reducedDuration))
            }
            return Spring(response: spring.response, dampingRatio: spring.damping).value(target: 1.0, time: elapsed)
        }
    }

    enum Cue: Equatable {
        case leg(Leg)
        /// The flame gives way just before the fill reaches its checkpoint.
        case squash(Int)
        case reach(Int)
        case count(Int)
        /// The full bar's flourish.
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
    /// In time order.
    let moments: [Moment]

    /// Nil when there is nothing to rise to.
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
                start = Self.time(reaching: stop, from: from, legs: legs, after: start) + Self.pauseAtCheckpoint
                last = stop
            }
        }
        self.legs = legs

        var moments = legs.map { Moment(time: $0.start, cue: .leg($0)) }
        let crossed = checkpoints.filter { from < $0.value && $0.value <= to }
        for checkpoint in crossed {
            let time = Self.time(reaching: checkpoint.value, from: from, legs: legs, after: 0)
            if !reduceMotion { moments.append(Moment(time: time - Self.squashLead, cue: .squash(checkpoint.number))) }
            moments.append(Moment(time: time, cue: .reach(checkpoint.number)))
            if checkpoint.value == max {
                let delay = reduceMotion ? Self.reducedFinishDelay : Self.finishDelay
                moments.append(Moment(time: time + delay, cue: .finish))
            }
        }

        // The count follows the highest the fill has been, so an overshoot never counts it back down.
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

    /// The fill's value: every leg's spring added to the last, as SwiftUI retargets them.
    private static func value(at time: TimeInterval, from: Int, legs: [Leg]) -> Double {
        legs.reduce(Double(from)) { $0 + Double($1.to - $1.from) * $1.progress(after: time - $1.start) }
    }

    private static func time(reaching target: Int, from: Int, legs: [Leg], after start: TimeInterval) -> TimeInterval {
        var time = start
        while value(at: time, from: from, legs: legs) < Double(target) - 0.05, time < limit {
            time += 0.001
        }
        return time
    }
}

/// One row of the stack beside the bar.
struct TodayEngagementChore: Equatable, Identifiable {
    let name: String
    let spokenName: String
    let state: TodayBoard.Engagement.Chore
    /// The row's top edge in the 43 pt stack.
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
