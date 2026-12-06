import CoreGraphics

nonisolated struct PublicLampSpill: Equatable, Sendable {
    var width: CGFloat
    var height: CGFloat
    var opacity: Double

    static let compact = PublicLampSpill(width: 220, height: 30, opacity: 0.14)
    static let open = PublicLampSpill(width: 260, height: 40, opacity: 0.20)
    static let armed = PublicLampSpill(width: 260, height: 40, opacity: 0.24)
    static let glint = PublicLampSpill(width: 300, height: 48, opacity: 0.30)
}

nonisolated struct PublicHeadGeometry: Hashable, Sendable {
    static let lipRow: CGFloat = 28
    static let openLipGap: CGFloat = 2
    static let strip: CGFloat = 44
    static let threshold: CGFloat = 56
    static let flick: CGFloat = 500
    static let deepestShare: CGFloat = 0.92
    static let stretchLimit: CGFloat = 64
    static let dim: Double = 0.35
    static let expandedDim: Double = 0.45
    static let blur: CGFloat = 4
    static let expandedBlur: CGFloat = 6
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

    func expandProgress(_ depth: CGFloat) -> Double {
        let travel = expandedShown - mediumShown
        guard travel > 0 else { return 0 }
        return Double(min(1, max(0, (depth - Self.lipRow - mediumShown) / travel)))
    }

    func scrimOpacity(_ depth: CGFloat) -> Double {
        Self.dim * progress(depth) + (Self.expandedDim - Self.dim) * expandProgress(depth)
    }

    func veilBlur(_ depth: CGFloat) -> CGFloat {
        Self.blur * progress(depth) + (Self.expandedBlur - Self.blur) * expandProgress(depth)
    }

    func lampSpill(_ depth: CGFloat, armed: Bool = false, glinting: Bool = false, reduceMotion: Bool = false) -> PublicLampSpill {
        if glinting && !reduceMotion { return .glint }
        if armed && !reduceMotion { return .armed }
        let p = progress(depth)
        return PublicLampSpill(
            width: PublicLampSpill.compact.width + (PublicLampSpill.open.width - PublicLampSpill.compact.width) * p,
            height: PublicLampSpill.compact.height + (PublicLampSpill.open.height - PublicLampSpill.compact.height) * p,
            opacity: PublicLampSpill.compact.opacity + (PublicLampSpill.open.opacity - PublicLampSpill.compact.opacity) * p
        )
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
