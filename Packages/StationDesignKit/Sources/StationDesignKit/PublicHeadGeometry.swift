import SwiftUI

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
    /// How far an instrument rises off its rest before its frost is full.
    static let frostRamp: CGFloat = 28
    private static let frostDeadband: CGFloat = 0.5
    /// How deep under the bar an instrument that has left its rest blurs and fades on its way up.
    static var band: CGFloat { HeadTune.live.band }
    static var threshold: CGFloat { HeadTune.live.threshold }
    static var flick: CGFloat { HeadTune.live.flick }
    static let deepestShare: CGFloat = 0.92
    /// How much of the foot's travel the medium instrument makes. Its header starts close enough to its rest to show by
    /// mid-open, and its lower rows never pass under the compact readout.
    static let ride: CGFloat = 0.35
    static var stretchLimit: CGFloat { HeadTune.live.stretch }
    static var dim: Double { HeadTune.live.dim }
    static var expandedDim: Double { HeadTune.live.expandedDim }
    static var blur: CGFloat { HeadTune.live.blur }
    static var expandedBlur: CGFloat { HeadTune.live.expandedBlur }
    static var swapShare: CGFloat { HeadTune.live.swapShare }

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
        return caught(raw)
    }

    /// A detent holds the drawer back as it nears, then lets it go: inside `catchRadius` the drawer lags the finger,
    /// most at the stop itself, and catches up by the edge.
    func caught(_ raw: CGFloat) -> CGFloat {
        let tune = HeadTune.live
        guard tune.catchStrength > 0, tune.catchRadius > 0,
              let offset = detents.map({ raw - depth($0) }).min(by: { abs($0) < abs($1) }),
              abs(offset) < tune.catchRadius else { return raw }
        return raw - tune.catchStrength * offset * (1 - abs(offset) / tune.catchRadius)
    }

    func crosses(from old: CGFloat, to new: CGFloat) -> Bool {
        detents.contains { (old - depth($0)) * (new - depth($0)) < 0 }
    }

    func settle(depth: CGFloat, velocity: CGFloat) -> HeadDetent {
        let stops = detents.map { ($0, self.depth($0)) }
        if abs(velocity) > Self.flick {
            let ahead = stops.filter { velocity > 0 ? $0.1 > depth + 1 : $0.1 < depth - 1 }
            let thrown = depth + velocity * HeadTune.live.throwing
            if let stop = ahead.min(by: { abs($0.1 - thrown) < abs($1.1 - thrown) }) { return stop.0 }
        }
        return stops.min { abs($0.1 - depth) < abs($1.1 - depth) }?.0 ?? .compact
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

    /// A small radius barely softens the page, so a linear fall reads as sharp while the drawer still hangs open.
    /// Easing it out keeps the page soft until the foot is nearly home.
    func veilBlur(_ depth: CGFloat) -> CGFloat {
        let open = progress(depth)
        return Self.blur * open * (2 - open) + (Self.expandedBlur - Self.blur) * expandProgress(depth)
    }

    func recedeScale(at depth: CGFloat, amount: CGFloat) -> CGFloat {
        1 - amount * (progress(depth) + 0.5 * expandProgress(depth))
    }

    func lampSpill(_ depth: CGFloat) -> PublicLampSpill {
        let p = progress(depth)
        return PublicLampSpill(
            width: PublicLampSpill.compact.width + (PublicLampSpill.open.width - PublicLampSpill.compact.width) * p,
            height: PublicLampSpill.compact.height + (PublicLampSpill.open.height - PublicLampSpill.compact.height) * p,
            opacity: PublicLampSpill.compact.opacity + (PublicLampSpill.open.opacity - PublicLampSpill.compact.opacity) * p
        )
    }

    func window(_ depth: CGFloat) -> CGFloat { min(tallest, max(0, depth - Self.lipRow)) }

    func slide(_ depth: CGFloat) -> CGFloat { min(0, window(depth) - mediumShown) * Self.ride }

    static func frostScrollRise(offset: CGFloat, topInset: CGFloat) -> CGFloat {
        let rise = offset + topInset
        return rise > frostDeadband ? min(frostRamp, rise) : 0
    }

    func frost(at depth: CGFloat, scrollRise: CGFloat = 0, band: CGFloat = Self.band) -> PublicHeadFrostBand {
        let visible = window(depth)
        let rise = scrollRise - slide(depth)
        guard visible > 0, band > 0, rise > Self.frostDeadband else { return PublicHeadFrostBand(depth: 0, strength: 0) }
        return PublicHeadFrostBand(depth: min(visible, band), strength: min(1, rise / Self.frostRamp))
    }

    /// UIKit's rubber band for an overshoot of `x`, limited to `stretchLimit`.
    static func rubber(_ x: CGFloat) -> CGFloat {
        guard x.isFinite, x > 0, stretchLimit.isFinite, stretchLimit > 0 else { return 0 }
        let denom = x * HeadTune.live.rubber / stretchLimit + 1
        guard denom.isFinite, denom > 0 else { return 0 }
        return (1 - 1 / denom) * stretchLimit
    }
}

nonisolated struct PublicHeadFrostBand: Equatable, Sendable {
    let depth: CGFloat
    let strength: CGFloat

    private static let fractions = (0...24).map { CGFloat($0) / 24 }

    func maskStops(open: CGFloat, foot: CGFloat) -> [Gradient.Stop] {
        guard open.isFinite, open > 0 else {
            return [.init(color: PublicColor.black, location: 0),
                    .init(color: PublicColor.black, location: 1)]
        }
        let safeFoot = foot.isFinite ? min(max(0, foot), open) : 0
        let footStart = open - safeFoot
        guard strength.isFinite, strength > 0, depth.isFinite, depth > 0 else {
            return [.init(color: PublicColor.black, location: 0),
                    .init(color: PublicColor.black, location: footStart / open),
                    .init(color: PublicColor.black.opacity(safeFoot > 0 ? 0 : 1), location: 1)]
        }

        let effectiveStrength = min(1, strength)
        // Include the foot's breakpoint so the gradient also matches when the two fades overlap.
        var positions = Self.fractions.map { min(open, $0 * depth) }
        positions.append(contentsOf: [footStart, open])
        return positions.sorted().map { y in
            let t = min(1, max(0, y / depth))
            let topAlpha = 1 - effectiveStrength * (1 - t * t * (3 - 2 * t))
            let footAlpha = safeFoot > 0 ? min(1, max(0, (open - y) / safeFoot)) : 1
            return Gradient.Stop(color: PublicColor.black.opacity(topAlpha * footAlpha),
                                 location: min(1, max(0, y / open)))
        }
    }
}
