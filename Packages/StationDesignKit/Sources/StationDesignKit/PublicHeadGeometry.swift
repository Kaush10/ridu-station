import CoreGraphics

nonisolated struct PublicHeadGeometry: Hashable, Sendable {
    static let lipRow: CGFloat = 28
    static let openLipGap: CGFloat = 2
    static let strip: CGFloat = 44
    static let threshold: CGFloat = 56
    static let flick: CGFloat = 500
    static let deepestShare: CGFloat = 0.92
    static let stretchLimit: CGFloat = 64
    static let dim: Double = 0.35
    static let blur: CGFloat = 4
    static let swapShare: CGFloat = 0.6

    var mediumHeight: CGFloat
    var expandedHeight: CGFloat
    var top: CGFloat
    var screen: CGFloat

    var room: CGFloat { max(0, screen * Self.deepestShare - top - Self.lipRow) }
    var mediumShown: CGFloat { min(mediumHeight, room) }
    var expandedShown: CGFloat { min(expandedHeight, room) }
    var tallest: CGFloat { max(mediumShown, expandedShown) }

    var detents: [HeadDetent] {
        if expandedShown > mediumShown + 1 { return [.compact, .medium, .expanded] }
        return mediumShown > 0 ? [.compact, .medium] : [.compact]
    }

    func depth(_ detent: HeadDetent) -> CGFloat {
        switch detent {
        case .compact: Self.lipRow
        case .medium: Self.lipRow + mediumShown
        case .expanded: Self.lipRow + tallest
        }
    }

    var deepest: CGFloat { depth(detents.last ?? .compact) }

    func dragged(from start: CGFloat, by translation: CGFloat) -> CGFloat {
        let raw = start + translation
        let low = depth(.compact), high = deepest
        if raw > high { return high + Self.rubber(raw - high) }
        if raw < low { return low - Self.rubber(low - raw) }
        return raw
    }

    /// A pull on the page's top, read as the content's own (already rubber-banded) overscroll: the foot rides the
    /// content's top edge, up to the deepest detent.
    func pulled(_ pull: CGFloat) -> CGFloat {
        let raw = depth(.compact) + max(0, pull)
        return raw > deepest ? deepest + Self.rubber(raw - deepest) : raw
    }

    func settle(depth: CGFloat, velocity: CGFloat) -> HeadDetent {
        let stops = detents.map { ($0, self.depth($0)) }
        if velocity > Self.flick, let next = stops.first(where: { $0.1 > depth + 1 }) { return next.0 }
        if velocity < -Self.flick, let next = stops.last(where: { $0.1 < depth - 1 }) { return next.0 }
        return stops.min { abs($0.1 - depth) < abs($1.1 - depth) }?.0 ?? .compact
    }

    static func opens(pull: CGFloat, velocity: CGFloat) -> Bool {
        pull > threshold || (pull > 0 && velocity > flick)
    }

    func progress(_ depth: CGFloat) -> Double {
        guard mediumShown > 0 else { return 0 }
        return Double(min(1, max(0, (depth - Self.lipRow) / mediumShown)))
    }

    func swap(_ depth: CGFloat) -> Double {
        let travel = (expandedShown - mediumShown) * Self.swapShare
        guard travel > 0 else { return 0 }
        return Double(min(1, max(0, (depth - Self.lipRow - mediumShown) / travel)))
    }

    func window(_ depth: CGFloat) -> CGFloat { min(tallest, max(0, depth - Self.lipRow)) }

    func slide(_ depth: CGFloat) -> CGFloat { min(0, window(depth) - mediumShown) }

    /// UIKit's rubber band for an overshoot of `x`, limited to `stretchLimit`.
    static func rubber(_ x: CGFloat) -> CGFloat {
        guard x > 0 else { return 0 }
        return (1 - 1 / (x * 0.55 / stretchLimit + 1)) * stretchLimit
    }

    /// A scroll view's velocity (points per millisecond, as `onScrollPhaseChange` reports it) in points per second.
    static func speed(_ scrollVelocity: CGFloat) -> CGFloat { scrollVelocity * 1000 }
}
