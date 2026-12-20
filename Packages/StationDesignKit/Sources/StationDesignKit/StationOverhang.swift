import CoreGraphics

/// Where a two-stop drawer sits, reduced from the frames its sheet reports.
///
/// A drag reports a frame on every step and those frames apply as they come. A settle skips straight to its end
/// frame, so that frame applies on `PublicMotion.land`, the same as a snap back onto a rest frame. The presentation is
/// the first settle. Which stop the drawer has landed on changes only in `completeSettle` or when `halfHeight` moves,
/// never on a reported frame.
nonisolated public struct StationOverhang: Equatable, Sendable {
    public enum Stop: Hashable, Sendable {
        case half, large
    }

    /// Progress where the docked art starts to take over from the overhang.
    public static let dockStart: CGFloat = 0.66
    /// How close a frame must sit to a rest frame, in points, to count as landing on it.
    public static let restTolerance: CGFloat = 0.5

    public private(set) var sheetFrame: CGRect?
    public private(set) var halfRest: CGRect?
    public private(set) var largeRest: CGRect?
    /// The large stop's height until the sheet has settled there once.
    public var largeEstimate: CGFloat?
    /// The half detent's height. Changing it while the drawer is at or bound for its half sends the drawer back to
    /// presenting onto it.
    public var halfHeight: CGFloat? {
        didSet {
            guard halfHeight != oldValue, (settling ?? landed) == .half else { return }
            halfRest = nil
            landed = nil
            settling = .half
        }
    }
    /// The stop the drawer last landed on; nil while it presents.
    public private(set) var landed: Stop?
    public private(set) var settling: Stop?
    /// True once the sheet has dropped wholly below its half on the way out, until it lands on a rest frame again.
    /// Frames reported meanwhile are ignored, so a dismissed sheet's teardown frame never moves the art.
    public private(set) var left = false
    public private(set) var reports = 0
    public private(set) var landAnimations = 0

    /// A drawer presenting onto `stop`.
    public init(presenting stop: Stop = .half, largeEstimate: CGFloat? = nil) {
        settling = stop
        self.largeEstimate = largeEstimate
    }

    /// A fixed state: the sheet at `sheetFrame`, landed, between rest heights `half` and `large` that share its
    /// bottom edge.
    public init(sheetFrame: CGRect, half: CGFloat, large: CGFloat, landed: Stop = .half) {
        self.init(largeEstimate: large)
        self.sheetFrame = sheetFrame
        self.landed = landed
        settling = nil
        halfRest = CGRect(x: sheetFrame.minX, y: sheetFrame.maxY - half, width: sheetFrame.width, height: half)
        largeRest = CGRect(x: sheetFrame.minX, y: sheetFrame.maxY - large, width: sheetFrame.width, height: large)
    }

    public var sheetTop: CGFloat? { sheetFrame?.minY }
    public var landedLarge: Bool { landed == .large }
    /// True once the drawer lands on its large stop, or while it presents straight onto it, until it lands on its half.
    /// A selection changes it only when the sheet already rests on the selected stop.
    public var onLarge: Bool { (landed ?? settling) == .large }
    /// `onLarge` while the sheet stays up on its large stop. A drag or a settle that moves it down turns it false at
    /// once, and a frame back up there turns it true again.
    public var restsOnLarge: Bool {
        guard onLarge else { return false }
        guard landed == .large, let largeRest, let sheetFrame else { return true }
        return sheetFrame.minY <= largeRest.minY + Self.restTolerance
    }

    /// 0 at the half, 1 at the large stop.
    public var progress: CGFloat {
        if let height = sheetFrame?.height,
           let progress = Self.progress(height: height, half: halfRest?.height, large: largeRest?.height ?? largeEstimate) {
            return progress
        }
        return (landed ?? settling) == .large ? 1 : 0
    }

    /// 0 until `progress` reaches `dockStart`, 1 at the large stop.
    public var dock: CGFloat { Self.dock(progress: progress) }

    /// How much of the page art shows: none while the drawer presents, all of it once it has landed, and less as the
    /// sheet drops below its half, down to none one half-height below it.
    public var presence: CGFloat {
        guard landed != nil, let top = sheetFrame?.minY else { return 0 }
        guard let halfRest, halfRest.height > 0 else { return 1 }
        return Self.clamp(1 - (top - halfRest.minY) / halfRest.height)
    }

    public static func progress(height: CGFloat?, half: CGFloat?, large: CGFloat?) -> CGFloat? {
        guard let height, height.isFinite, let half, half.isFinite, let large, large.isFinite,
              large > half + 1, (large - half).isFinite else { return nil }
        return clamp((height - half) / (large - half))
    }

    public static func dock(progress: CGFloat) -> CGFloat {
        guard progress.isFinite else { return clamp(progress) }
        return clamp((progress - dockStart) / (1 - dockStart))
    }

    /// The dock a view shows: under Reduce Motion it is 0 or 1, flipping at the midpoint.
    public static func shown(_ dock: CGFloat, reduceMotion: Bool) -> CGFloat {
        let value = clamp(dock)
        return reduceMotion ? (value >= 0.5 ? 1 : 0) : value
    }

    /// Takes a frame the sheet reported. True when it should apply on `PublicMotion.land`.
    public mutating func report(_ frame: CGRect) -> Bool {
        guard frame.hasFiniteGeometry else { return false }
        reports += 1
        if left {
            guard onRest(frame) else { return false }
            left = false
            sheetFrame = frame
            landAnimations += 1
            return true
        }
        let previous = sheetFrame
        sheetFrame = frame
        // A settle can finish before the sheet finishes rising. Only learn the remaining rise
        // at full size. Presenting a child sheet also lifts the top edge, but shrinks the parent.
        if landed == .large, settling == nil, let rest = largeRest,
           frame.minY <= rest.minY, frame.height >= rest.height, frame.width >= rest.width,
           frame.height <= (largeEstimate ?? frame.height) + Self.restTolerance {
            largeRest = frame
        }
        if let halfRest, frame.minY >= halfRest.maxY { left = true }
        let animates = settling != nil || (onRest(frame) && !(previous.map(onRest) ?? false))
        if animates { landAnimations += 1 }
        return animates
    }

    /// The detent selection changed: the sheet is now settling onto `stop`. A content pan can carry the sheet onto that
    /// stop's rest frame before the selection arrives, and then no frame follows, so a sheet already resting there lands.
    public mutating func select(_ stop: Stop) {
        settling = stop
        if let sheetFrame, !left, rests(sheetFrame, on: stop) { completeSettle() }
    }

    /// The settle's animation finished: the drawer lands and learns that stop's rest frame. A settle onto the half
    /// waits while the sheet stands taller than `halfHeight`.
    public mutating func completeSettle() {
        guard let stop = settling else { return }
        if stop == .half, let halfHeight, let height = sheetFrame?.height, height > halfHeight + Self.restTolerance {
            return
        }
        landed = stop
        if let sheetFrame, !left {
            if stop == .half { halfRest = sheetFrame } else { largeRest = sheetFrame }
        }
        settling = nil
    }

    private func onRest(_ frame: CGRect) -> Bool {
        [halfRest, largeRest].contains { rest in rest.map { matches(frame, $0) } ?? false }
    }

    /// Before its first landing there, the large stop is known only by `largeEstimate`, its height.
    private func rests(_ frame: CGRect, on stop: Stop) -> Bool {
        switch stop {
        case .half: halfRest.map { matches(frame, $0) } ?? false
        case .large: largeRest.map { matches(frame, $0) }
            ?? largeEstimate.map { abs(frame.height - $0) <= Self.restTolerance } ?? false
        }
    }

    private func matches(_ frame: CGRect, _ rest: CGRect) -> Bool {
        abs(frame.minY - rest.minY) <= Self.restTolerance && abs(frame.height - rest.height) <= Self.restTolerance
    }

    private static func clamp(_ value: CGFloat) -> CGFloat {
        guard value.isFinite else { return value == .infinity ? 1 : 0 }
        return min(1, max(0, value))
    }
}
